package io.github.stratayun.paranoic.platform

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.DocumentsContract
import android.system.Os
import android.system.OsConstants
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong

/**
 * Storage Access Framework (SAF) bridge called directly from Rust (`paranoic-host-android/src/jni_saf.rs`)
 * via JNI. Exposes user-selected `ACTION_OPEN_DOCUMENT_TREE` folders without requiring `MANAGE_EXTERNAL_STORAGE`.
 */
object SafBridge {
    private const val OK = 0
    private const val NOT_FOUND = 1
    private const val ALREADY_EXISTS = 2
    private const val PERMISSION_DENIED = 3
    private const val INVALID = 4
    private const val IO = 5
    private const val NEEDS_ATTENTION = 7
    private const val TEMP_REGISTRY_FILE = "saf_temp_ops.json"
    private const val TEMP_PREFIX = ".paranoic_tmp_"

    @Volatile
    private var appContext: Context? = null

    private val nextHandle = AtomicLong(1L)
    private val activeWrites = ConcurrentHashMap<Long, WriteSession>()
    private val activeReads = ConcurrentHashMap<Long, ReadSession>()
    private val registryLock = Any()
    private val recoveryPool = Executors.newSingleThreadExecutor { r ->
        Thread(r, "paranoic-saf-recovery").apply { isDaemon = true }
    }

    private class WriteSession(
        val id: Long,
        val treeUri: Uri,
        val parentDocId: String,
        val docUri: Uri,
        val tempName: String,
        val pfd: ParcelFileDescriptor,
        val out: FileOutputStream,
    )

    private class ReadSession(
        val id: Long,
        val treeUriStr: String?,
        val docUri: Uri,
        val size: Long,
        val seekable: Boolean,
        var pfd: ParcelFileDescriptor,
        var input: FileInputStream?,
        var cursor: Long = 0L,
        val lock: Any = Any(),
    )

    fun init(context: Context) {
        appContext = context.applicationContext
    }

    private val recoveryRan = AtomicBoolean(false)

    /** Removes any interrupted `.paranoic_tmp_*` SAF documents registered before an unexpected exit. */
    fun recoverInterruptedWrites(context: Context) {
        if (!recoveryRan.compareAndSet(false, true)) return
        val ctx = context.applicationContext
        recoveryPool.execute {
            val staleUris = synchronized(registryLock) {
                val reg = File(ctx.filesDir, TEMP_REGISTRY_FILE)
                val entries = readRegistryLocked(reg)
                if (entries.isEmpty()) return@execute
                val kept = ArrayList<JSONObject>()
                val list = ArrayList<String>()
                for (obj in entries) {
                    val id = obj.optLong("id", -1L)
                    if (id > 0L && activeWrites.containsKey(id)) {
                        kept.add(obj)
                        continue
                    }
                    val uri = obj.optString("docUri").takeIf { it.isNotEmpty() } ?: continue
                    val name = obj.optString("tempName")
                    if (name.startsWith(TEMP_PREFIX)) list.add(uri)
                }
                writeRegistryLocked(reg, kept)
                list
            }
            for (uriStr in staleUris) {
                try {
                    DocumentsContract.deleteDocument(ctx.contentResolver, Uri.parse(uriStr))
                } catch (_: Throwable) {
                }
            }
        }
    }

    private fun readRegistryLocked(reg: File): MutableList<JSONObject> {
        if (!reg.isFile) return mutableListOf()
        return try {
            val arr = JSONArray(reg.readText())
            val out = ArrayList<JSONObject>(arr.length())
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i)
                if (obj != null) out.add(obj)
            }
            out
        } catch (_: Throwable) {
            mutableListOf()
        }
    }

    private fun writeRegistryLocked(reg: File, entries: List<JSONObject>) {
        try {
            val arr = JSONArray()
            for (e in entries) arr.put(e)
            val tmp = File(reg.parentFile, "$TEMP_REGISTRY_FILE.tmp")
            tmp.writeText(arr.toString())
            if (!tmp.renameTo(reg)) {
                Files.move(tmp.toPath(), reg.toPath(), StandardCopyOption.REPLACE_EXISTING)
            }
        } catch (_: Throwable) {
        }
    }

    private fun registerTempUri(ctx: Context, id: Long, docUri: Uri, tempName: String) {
        synchronized(registryLock) {
            val reg = File(ctx.filesDir, TEMP_REGISTRY_FILE)
            val entries = readRegistryLocked(reg)
            entries.add(
                JSONObject().apply {
                    put("id", id)
                    put("docUri", docUri.toString())
                    put("tempName", tempName)
                    put("createdMs", System.currentTimeMillis())
                }
            )
            writeRegistryLocked(reg, entries)
        }
    }

    private fun unregisterTempUri(ctx: Context, id: Long) {
        synchronized(registryLock) {
            val reg = File(ctx.filesDir, TEMP_REGISTRY_FILE)
            val entries = readRegistryLocked(reg)
            entries.removeAll { it.optLong("id", -1L) == id }
            writeRegistryLocked(reg, entries)
        }
    }

    /** Human-readable folder label derived from a SAF tree URI. */
    fun displayLabel(context: Context, treeUri: Uri): String {
        try {
            val docId = DocumentsContract.getTreeDocumentId(treeUri)
            val docUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, docId)
            context.contentResolver.query(
                docUri,
                arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME),
                null,
                null,
                null,
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val name = cursor.getString(0)
                    if (!name.isNullOrBlank()) return name
                }
            }
            val cleaned = docId.substringAfter(':', docId).substringAfterLast('/')
            if (cleaned.isNotBlank()) return cleaned
        } catch (_: Throwable) {
        }
        return "Папка"
    }

    fun releasePermission(context: Context, uriStr: String) {
        closeSessionsForTree(context, uriStr)
        try {
            val uri = Uri.parse(uriStr)
            val flags = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
            context.contentResolver.releasePersistableUriPermission(uri, flags)
        } catch (_: Throwable) {
        }
    }

    /** Closes all open SAF streaming read sessions (called on Quick Lock or shutdown). */
    fun closeAllReadSessions() {
        val keys = activeReads.keys().toList()
        for (id in keys) {
            closeReadSession(id)
        }
    }

    /** Returns `(activeReadSessions, activeWriteSessions)` for diagnostics. */
    fun activeSessionCounts(): Pair<Int, Int> = activeReads.size to activeWrites.size

    private fun closeSessionsForTree(context: Context, treeUriStr: String) {
        for ((id, session) in activeReads.entries.toList()) {
            if (session.treeUriStr == treeUriStr) {
                closeReadSession(id)
            }
        }
        val ctx = context.applicationContext
        for ((id, session) in activeWrites.entries.toList()) {
            if (session.treeUri.toString() == treeUriStr) {
                activeWrites.remove(id)?.let { cleanupSession(ctx, it, deleteDoc = true) }
            }
        }
    }

    private data class DocEntry(val docId: String, val name: String, val isDir: Boolean, val bytes: Long, val modifiedMs: Long)

    private fun splitSegments(relPath: String): List<String>? {
        if (relPath.isEmpty()) return emptyList()
        val parts = relPath.split('/')
        for (p in parts) {
            if (p.isEmpty() || p == "." || p == "..") return null
        }
        return parts
    }

    private fun queryEntryByUri(ctx: Context, docUri: Uri): DocEntry? {
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_SIZE,
            DocumentsContract.Document.COLUMN_LAST_MODIFIED,
        )
        val cursor = ctx.contentResolver.query(docUri, projection, null, null, null)
            ?: throw IOException("SAF query returned null")
        return cursor.use { c ->
            if (!c.moveToFirst()) return@use null
            val id = c.getString(0) ?: return@use null
            val name = c.getString(1) ?: ""
            val mime = c.getString(2) ?: ""
            val size = if (c.isNull(3)) 0L else c.getLong(3).coerceAtLeast(0L)
            val mod = if (c.isNull(4)) 0L else c.getLong(4).coerceAtLeast(0L)
            DocEntry(id, name, mime == DocumentsContract.Document.MIME_TYPE_DIR, size, mod)
        }
    }

    private fun queryEntry(ctx: Context, treeUri: Uri, docId: String): DocEntry? {
        val docUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, docId)
        return queryEntryByUri(ctx, docUri)
    }

    private fun findChild(ctx: Context, treeUri: Uri, parentDocId: String, childName: String): DocEntry? {
        val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, parentDocId)
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_SIZE,
            DocumentsContract.Document.COLUMN_LAST_MODIFIED,
        )
        val cursor = ctx.contentResolver.query(childrenUri, projection, null, null, null)
            ?: throw IOException("SAF child query returned null")
        return cursor.use { c ->
            while (c.moveToNext()) {
                val name = c.getString(1) ?: continue
                if (name == childName) {
                    val id = c.getString(0) ?: return@use null
                    val mime = c.getString(2) ?: ""
                    val size = if (c.isNull(3)) 0L else c.getLong(3).coerceAtLeast(0L)
                    val mod = if (c.isNull(4)) 0L else c.getLong(4).coerceAtLeast(0L)
                    return@use DocEntry(id, name, mime == DocumentsContract.Document.MIME_TYPE_DIR, size, mod)
                }
            }
            null
        }
    }

    private fun resolve(ctx: Context, treeUri: Uri, relPath: String): Pair<Int, DocEntry?> {
        val parts = splitSegments(relPath) ?: return Pair(INVALID, null)
        val rootId = try {
            DocumentsContract.getTreeDocumentId(treeUri)
        } catch (_: Throwable) {
            return Pair(INVALID, null)
        }
        var current = try {
            queryEntry(ctx, treeUri, rootId)
        } catch (_: SecurityException) {
            return Pair(PERMISSION_DENIED, null)
        } catch (_: Throwable) {
            return Pair(IO, null)
        } ?: return Pair(NOT_FOUND, null)

        for (seg in parts) {
            if (!current.isDir) return Pair(NOT_FOUND, null)
            current = try {
                findChild(ctx, treeUri, current.docId, seg)
            } catch (_: SecurityException) {
                return Pair(PERMISSION_DENIED, null)
            } catch (_: Throwable) {
                return Pair(IO, null)
            } ?: return Pair(NOT_FOUND, null)
        }
        return Pair(OK, current)
    }

    private fun statusPacket(code: Int): ByteArray = byteArrayOf(code.toByte())

    @JvmStatic
    fun statPacked(treeUriStr: String, relPath: String): ByteArray {
        val ctx = appContext ?: return statusPacket(IO)
        val treeUri = try { Uri.parse(treeUriStr) } catch (_: Throwable) { return statusPacket(INVALID) }
        val (code, entry) = resolve(ctx, treeUri, relPath)
        if (code != OK || entry == null) return statusPacket(code)
        val buf = ByteBuffer.allocate(1 + 1 + 8 + 8).order(ByteOrder.LITTLE_ENDIAN)
        buf.put(OK.toByte())
        buf.put(if (entry.isDir) 1.toByte() else 0.toByte())
        buf.putLong(entry.bytes)
        buf.putLong(entry.modifiedMs)
        return buf.array()
    }

    @JvmStatic
    fun listPacked(treeUriStr: String, relPath: String, limit: Int): ByteArray {
        val ctx = appContext ?: return statusPacket(IO)
        val treeUri = try { Uri.parse(treeUriStr) } catch (_: Throwable) { return statusPacket(INVALID) }
        val (code, dir) = resolve(ctx, treeUri, relPath)
        if (code != OK || dir == null) return statusPacket(code)
        if (!dir.isDir) return statusPacket(INVALID)

        val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, dir.docId)
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_SIZE,
            DocumentsContract.Document.COLUMN_LAST_MODIFIED,
        )
        val items = ArrayList<DocEntry>()
        val maxItems = limit.coerceIn(1, 50_000)
        var hasMore = false
        try {
            // Null cursor is a provider read error, NEVER an empty directory.
            val cursor = ctx.contentResolver.query(childrenUri, projection, null, null, null)
                ?: return statusPacket(IO)
            cursor.use { c ->
                while (c.moveToNext()) {
                    val name = c.getString(0) ?: continue
                    if (items.size >= maxItems) {
                        hasMore = true
                        break
                    }
                    val mime = c.getString(1) ?: ""
                    val size = if (c.isNull(2)) 0L else c.getLong(2).coerceAtLeast(0L)
                    val mod = if (c.isNull(3)) 0L else c.getLong(3).coerceAtLeast(0L)
                    items.add(DocEntry("", name, mime == DocumentsContract.Document.MIME_TYPE_DIR, size, mod))
                }
            }
        } catch (_: SecurityException) {
            return statusPacket(PERMISSION_DENIED)
        } catch (_: Throwable) {
            return statusPacket(IO)
        }

        val encoded = ArrayList<Pair<ByteArray, DocEntry>>(items.size)
        for (it in items) {
            val nameBytes = it.name.toByteArray(Charsets.UTF_8)
            if (nameBytes.size <= 65535) encoded.add(Pair(nameBytes, it))
        }

        val out = ByteArrayOutputStream()
        val hdr = ByteBuffer.allocate(6).order(ByteOrder.LITTLE_ENDIAN)
        hdr.put(OK.toByte())
        hdr.put(if (hasMore) 1.toByte() else 0.toByte())
        hdr.putInt(encoded.size)
        out.write(hdr.array())
        val metaBuf = ByteBuffer.allocate(17).order(ByteOrder.LITTLE_ENDIAN)
        val lenBuf = ByteBuffer.allocate(2).order(ByteOrder.LITTLE_ENDIAN)
        for ((nameBytes, it) in encoded) {
            lenBuf.clear()
            lenBuf.putShort(nameBytes.size.toShort())
            out.write(lenBuf.array())
            out.write(nameBytes)
            metaBuf.clear()
            metaBuf.put(if (it.isDir) 1.toByte() else 0.toByte())
            metaBuf.putLong(it.bytes)
            metaBuf.putLong(it.modifiedMs)
            out.write(metaBuf.array())
        }
        return out.toByteArray()
    }

    private fun openReadSessionForDoc(
        ctx: Context,
        treeUriStr: String?,
        docUri: Uri,
        knownSize: Long?,
    ): ByteArray {
        var pfd: ParcelFileDescriptor? = null
        return try {
            pfd = ctx.contentResolver.openFileDescriptor(docUri, "r") ?: return statusPacket(IO)
            val statSize = pfd.statSize
            val size = when {
                statSize > 0L && (knownSize == null || knownSize <= 0L) -> statSize
                knownSize != null && knownSize > 0L -> knownSize
                statSize >= 0L -> statSize
                knownSize != null && knownSize >= 0L -> knownSize
                else -> try { queryEntryByUri(ctx, docUri)?.bytes ?: 0L } catch (_: Throwable) { 0L }
            }.coerceAtLeast(0L)
            val seekable = try {
                Os.lseek(pfd.fileDescriptor, 0L, OsConstants.SEEK_CUR)
                true
            } catch (_: Throwable) {
                false
            }
            val input = if (seekable) null else FileInputStream(pfd.fileDescriptor)
            val id = nextHandle.getAndIncrement()
            activeReads[id] = ReadSession(id, treeUriStr, docUri, size, seekable, pfd, input)
            val buf = ByteBuffer.allocate(18).order(ByteOrder.LITTLE_ENDIAN)
            buf.put(OK.toByte())
            buf.putLong(id)
            buf.putLong(size)
            buf.put(if (seekable) 1.toByte() else 0.toByte())
            buf.array()
        } catch (_: SecurityException) {
            try { pfd?.close() } catch (_: Throwable) {}
            statusPacket(PERMISSION_DENIED)
        } catch (_: Throwable) {
            try { pfd?.close() } catch (_: Throwable) {}
            statusPacket(IO)
        }
    }

    /** Opens a persistent streaming read descriptor for [relPath] inside [treeUriStr]. */
    @JvmStatic
    fun openReadSessionPacked(treeUriStr: String, relPath: String): ByteArray {
        val ctx = appContext ?: return statusPacket(IO)
        val treeUri = try { Uri.parse(treeUriStr) } catch (_: Throwable) { return statusPacket(INVALID) }
        val (code, entry) = resolve(ctx, treeUri, relPath)
        if (code != OK || entry == null) return statusPacket(code)
        if (entry.isDir) return statusPacket(INVALID)
        val docUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, entry.docId)
        return openReadSessionForDoc(ctx, treeUriStr, docUri, entry.bytes)
    }

    /** Opens a persistent streaming read descriptor directly by provider-assigned document URI. */
    @JvmStatic
    fun openReadSessionUriPacked(docUriStr: String): ByteArray {
        val ctx = appContext ?: return statusPacket(IO)
        val docUri = try { Uri.parse(docUriStr) } catch (_: Throwable) { return statusPacket(INVALID) }
        val meta = try {
            queryEntryByUri(ctx, docUri)
        } catch (_: SecurityException) {
            return statusPacket(PERMISSION_DENIED)
        } catch (_: Throwable) {
            return statusPacket(IO)
        }
        if (meta != null && meta.isDir) return statusPacket(INVALID)
        return openReadSessionForDoc(ctx, null, docUri, meta?.bytes)
    }

    /** Reads up to [len] bytes at [offset] from an already-open SAF read session (zero per-chunk lookup). */
    @JvmStatic
    fun readSessionAtPacked(handle: Long, offset: Long, len: Int): ByteArray {
        val ctx = appContext ?: return statusPacket(IO)
        val session = activeReads[handle] ?: return statusPacket(IO)
        val want = len.coerceIn(1, 1 shl 20)
        val targetOffset = offset.coerceAtLeast(0L)
        return synchronized(session.lock) {
            if (activeReads[handle] == null) return@synchronized statusPacket(IO)
            try {
                val data = ByteArray(want)
                val actual = if (session.seekable) {
                    Os.pread(session.pfd.fileDescriptor, data, 0, want, targetOffset).coerceAtLeast(0)
                } else {
                    readSequentialLocked(ctx, session, targetOffset, data, want)
                }
                val packet = ByteArray(1 + actual)
                packet[0] = OK.toByte()
                if (actual > 0) System.arraycopy(data, 0, packet, 1, actual)
                packet
            } catch (_: SecurityException) {
                statusPacket(PERMISSION_DENIED)
            } catch (_: Throwable) {
                statusPacket(IO)
            }
        }
    }

    private fun readSequentialLocked(
        ctx: Context,
        session: ReadSession,
        targetOffset: Long,
        out: ByteArray,
        want: Int,
    ): Int {
        if (targetOffset < session.cursor) {
            // Non-seekable stream sought backwards: reopen once cleanly from the document URI.
            try { session.input?.close() } catch (_: Throwable) {}
            try { session.pfd.close() } catch (_: Throwable) {}
            val fresh = ctx.contentResolver.openFileDescriptor(session.docUri, "r")
                ?: throw IOException("cannot reopen SAF stream")
            session.pfd = fresh
            session.input = FileInputStream(fresh.fileDescriptor)
            session.cursor = 0L
        }
        val stream = session.input ?: FileInputStream(session.pfd.fileDescriptor).also { session.input = it }
        var toSkip = targetOffset - session.cursor
        if (toSkip > 0L) {
            val scratch = ByteArray(minOf(toSkip, 65536L).toInt())
            while (toSkip > 0L) {
                val n = stream.read(scratch, 0, minOf(toSkip, scratch.size.toLong()).toInt())
                if (n <= 0) return 0
                toSkip -= n.toLong()
                session.cursor += n.toLong()
            }
        }
        var filled = 0
        while (filled < want) {
            val n = stream.read(out, filled, want - filled)
            if (n <= 0) break
            filled += n
            session.cursor += n.toLong()
        }
        return filled
    }

    @JvmStatic
    fun closeReadSession(handle: Long) {
        val session = activeReads.remove(handle) ?: return
        synchronized(session.lock) {
            try { session.input?.close() } catch (_: Throwable) {}
            try { session.pfd.close() } catch (_: Throwable) {}
            session.input = null
        }
    }

    /**
     * Unregistered MIME type with no entry in Android's `MimeTypeMap`.
     * Using `application/octet-stream` causes Android's `ExternalStorageProvider` to append `.bin`
     * to unknown extensions like `.paranoic` / `.key` / `.pfm-tmp-*`; an unregistered MIME keeps
     * exact filenames untouched across `createDocument` and `renameDocument`.
     */
    private const val RAW_NO_EXT_MIME = "application/vnd.paranoic.raw"

    /**
     * Opens a streaming temporary document in [parentRelPath]:
     * returns `[OK, handle: u64 LE]` or `[errorCode]`.
     */
    @JvmStatic
    fun openWriteTempPacked(treeUriStr: String, parentRelPath: String, tempName: String): ByteArray {
        val ctx = appContext ?: return statusPacket(IO)
        if (tempName.isEmpty() || tempName.contains('/') || !tempName.startsWith(TEMP_PREFIX)) {
            return statusPacket(INVALID)
        }
        val treeUri = try { Uri.parse(treeUriStr) } catch (_: Throwable) { return statusPacket(INVALID) }
        val (pCode, parent) = resolve(ctx, treeUri, parentRelPath)
        if (pCode != OK || parent == null) return statusPacket(pCode)
        if (!parent.isDir) return statusPacket(INVALID)

        val parentUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, parent.docId)
        var created: Uri? = null
        var pfd: ParcelFileDescriptor? = null
        return try {
            created = DocumentsContract.createDocument(
                ctx.contentResolver,
                parentUri,
                RAW_NO_EXT_MIME,
                tempName,
            ) ?: return statusPacket(IO)
            val id = nextHandle.getAndIncrement()
            registerTempUri(ctx, id, created, tempName)
            pfd = ctx.contentResolver.openFileDescriptor(created, "wt")
                ?: throw IOException("cannot open SAF write descriptor")
            val out = FileOutputStream(pfd.fileDescriptor)
            activeWrites[id] = WriteSession(id, treeUri, parent.docId, created, tempName, pfd, out)
            val buf = ByteBuffer.allocate(9).order(ByteOrder.LITTLE_ENDIAN)
            buf.put(OK.toByte())
            buf.putLong(id)
            buf.array()
        } catch (_: SecurityException) {
            try { pfd?.close() } catch (_: Throwable) {}
            if (created != null) {
                try { DocumentsContract.deleteDocument(ctx.contentResolver, created) } catch (_: Throwable) {}
            }
            statusPacket(PERMISSION_DENIED)
        } catch (_: Throwable) {
            try { pfd?.close() } catch (_: Throwable) {}
            if (created != null) {
                try { DocumentsContract.deleteDocument(ctx.contentResolver, created) } catch (_: Throwable) {}
            }
            statusPacket(IO)
        }
    }

    @JvmStatic
    fun writeTempChunk(handle: Long, data: ByteArray): Int {
        val session = activeWrites[handle] ?: return IO
        return try {
            if (data.isNotEmpty()) {
                session.out.write(data)
            }
            OK
        } catch (_: SecurityException) {
            PERMISSION_DENIED
        } catch (_: Throwable) {
            IO
        }
    }

    /**
     * Publishes our temporary SAF document by renaming it to [finalName] and returns
     * `[OK, uriLen: u16 LE, uriUtf8]` so Rust verifies the exact provider-assigned URI.
     * Never deletes an already-published document on post-publish uncertainty.
     */
    @JvmStatic
    fun commitWriteTempPacked(handle: Long, finalName: String, expectedBytes: Long): ByteArray {
        val ctx = appContext ?: return statusPacket(IO)
        val session = activeWrites.remove(handle) ?: return statusPacket(IO)
        if (finalName.isEmpty() || finalName == "." || finalName == ".." || finalName.contains('/')) {
            cleanupSession(ctx, session, deleteDoc = true)
            return statusPacket(INVALID)
        }
        var published = false
        try {
            session.out.flush()
            try { session.out.fd.sync() } catch (_: Throwable) {}
            try { session.out.close() } catch (_: Throwable) {}
            try { session.pfd.close() } catch (_: Throwable) {}

            // Verify written size before publishing (still our uncommitted temporary document).
            val writtenMeta = queryEntryByUri(ctx, session.docUri)
            if (writtenMeta == null || writtenMeta.isDir || writtenMeta.bytes != expectedBytes) {
                cleanupDocOnly(ctx, session.id, session.docUri)
                return statusPacket(IO)
            }

            // Refuse to overwrite an existing destination (still our uncommitted temporary document).
            if (findChild(ctx, session.treeUri, session.parentDocId, finalName) != null) {
                cleanupDocOnly(ctx, session.id, session.docUri)
                return statusPacket(ALREADY_EXISTS)
            }

            // Rename temporary document to final name.
            val renamedUri = DocumentsContract.renameDocument(ctx.contentResolver, session.docUri, finalName)
            if (renamedUri == null) {
                cleanupDocOnly(ctx, session.id, session.docUri)
                return statusPacket(IO)
            }
            published = true
            // Once renamed, unregister temp URI immediately so crash recovery never touches a published file.
            unregisterTempUri(ctx, session.id)

            val publishedMeta = try {
                queryEntryByUri(ctx, renamedUri)
            } catch (_: Throwable) {
                // Provider succeeded rename but metadata readback threw: preserve document & report NeedsAttention (H5).
                return statusPacket(NEEDS_ATTENTION)
            }
            if (publishedMeta == null) {
                // Provider succeeded rename but metadata readback failed: preserve document & report NeedsAttention.
                return statusPacket(NEEDS_ATTENTION)
            }
            if (publishedMeta.name != finalName) {
                // Provider resolved a race by renaming our own document to e.g. "doc (1).pdf": delete our own renamedUri only.
                try { DocumentsContract.deleteDocument(ctx.contentResolver, renamedUri) } catch (_: Throwable) {}
                return statusPacket(ALREADY_EXISTS)
            }
            if (publishedMeta.bytes != expectedBytes) {
                // Size differs after publish: preserve document & report NeedsAttention.
                return statusPacket(NEEDS_ATTENTION)
            }
            val uriBytes = renamedUri.toString().toByteArray(Charsets.UTF_8)
            if (uriBytes.size > 65535) return statusPacket(NEEDS_ATTENTION)
            val buf = ByteBuffer.allocate(3 + uriBytes.size).order(ByteOrder.LITTLE_ENDIAN)
            buf.put(OK.toByte())
            buf.putShort(uriBytes.size.toShort())
            buf.put(uriBytes)
            return buf.array()
        } catch (_: SecurityException) {
            if (published) return statusPacket(NEEDS_ATTENTION)
            cleanupSession(ctx, session, deleteDoc = true)
            return statusPacket(PERMISSION_DENIED)
        } catch (_: Throwable) {
            if (published) return statusPacket(NEEDS_ATTENTION)
            cleanupSession(ctx, session, deleteDoc = true)
            return statusPacket(IO)
        }
    }

    @JvmStatic
    fun abortWriteTemp(handle: Long) {
        val ctx = appContext ?: return
        val session = activeWrites.remove(handle) ?: return
        cleanupSession(ctx, session, deleteDoc = true)
    }

    private fun cleanupSession(ctx: Context, session: WriteSession, deleteDoc: Boolean) {
        try { session.out.close() } catch (_: Throwable) {}
        try { session.pfd.close() } catch (_: Throwable) {}
        if (deleteDoc) {
            cleanupDocOnly(ctx, session.id, session.docUri)
        } else {
            unregisterTempUri(ctx, session.id)
        }
    }

    private fun cleanupDocOnly(ctx: Context, id: Long, docUri: Uri) {
        try { DocumentsContract.deleteDocument(ctx.contentResolver, docUri) } catch (_: Throwable) {}
        unregisterTempUri(ctx, id)
    }

    @JvmStatic
    fun createDir(treeUriStr: String, relPath: String): Int {
        val ctx = appContext ?: return IO
        val parts = splitSegments(relPath) ?: return INVALID
        if (parts.isEmpty()) return ALREADY_EXISTS
        val treeUri = try { Uri.parse(treeUriStr) } catch (_: Throwable) { return INVALID }
        val parentPath = parts.dropLast(1).joinToString("/")
        val dirName = parts.last()
        val (pCode, parent) = resolve(ctx, treeUri, parentPath)
        if (pCode != OK || parent == null) return pCode
        if (!parent.isDir) return INVALID
        return try {
            if (findChild(ctx, treeUri, parent.docId, dirName) != null) return ALREADY_EXISTS
            val parentUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, parent.docId)
            val created = DocumentsContract.createDocument(
                ctx.contentResolver,
                parentUri,
                DocumentsContract.Document.MIME_TYPE_DIR,
                dirName,
            )
            if (created != null) OK else IO
        } catch (_: SecurityException) {
            PERMISSION_DENIED
        } catch (_: Throwable) {
            IO
        }
    }

    @JvmStatic
    fun deleteEntry(treeUriStr: String, relPath: String): Int {
        val ctx = appContext ?: return IO
        if (relPath.isEmpty()) return PERMISSION_DENIED
        val treeUri = try { Uri.parse(treeUriStr) } catch (_: Throwable) { return INVALID }
        val (code, entry) = resolve(ctx, treeUri, relPath)
        if (code != OK || entry == null) return code
        val docUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, entry.docId)
        return try {
            if (DocumentsContract.deleteDocument(ctx.contentResolver, docUri)) OK else IO
        } catch (_: SecurityException) {
            PERMISSION_DENIED
        } catch (_: Throwable) {
            IO
        }
    }

    @JvmStatic
    fun renameEntry(treeUriStr: String, relPath: String, newName: String): Int {
        val ctx = appContext ?: return IO
        if (relPath.isEmpty() || newName.isEmpty() || newName == "." || newName == ".." || newName.contains('/')) return INVALID
        val parts = splitSegments(relPath) ?: return INVALID
        if (parts.isEmpty()) return INVALID
        val treeUri = try { Uri.parse(treeUriStr) } catch (_: Throwable) { return INVALID }
        val parentPath = parts.dropLast(1).joinToString("/")
        val (pCode, parent) = resolve(ctx, treeUri, parentPath)
        if (pCode != OK || parent == null) return pCode
        val (code, entry) = resolve(ctx, treeUri, relPath)
        if (code != OK || entry == null) return code
        val docUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, entry.docId)
        return try {
            if (entry.name != newName && findChild(ctx, treeUri, parent.docId, newName) != null) {
                return ALREADY_EXISTS
            }
            val renamed = DocumentsContract.renameDocument(ctx.contentResolver, docUri, newName) ?: return IO
            val post = try { queryEntryByUri(ctx, renamed) } catch (_: Throwable) { null }
            if (post != null && post.name != newName) NEEDS_ATTENTION else OK
        } catch (_: SecurityException) {
            PERMISSION_DENIED
        } catch (_: Throwable) {
            IO
        }
    }

    @JvmStatic
    fun spacePacked(treeUriStr: String): ByteArray? {
        val ctx = appContext ?: return null
        val treeUri = try { Uri.parse(treeUriStr) } catch (_: Throwable) { return null }
        val rootId = try { DocumentsContract.getTreeDocumentId(treeUri) } catch (_: Throwable) { return null }
        val docUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, rootId)
        return try {
            ctx.contentResolver.openFileDescriptor(docUri, "r")?.use { pfd ->
                val stat = Os.fstatvfs(pfd.fileDescriptor)
                val total = stat.f_blocks * stat.f_frsize
                val free = stat.f_bavail * stat.f_frsize
                val buf = ByteBuffer.allocate(16).order(ByteOrder.LITTLE_ENDIAN)
                buf.putLong(total.coerceAtLeast(0L))
                buf.putLong(free.coerceAtLeast(0L))
                buf.array()
            }
        } catch (_: Throwable) {
            null
        }
    }
}
