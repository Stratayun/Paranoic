//! Android SAF bridge (`SafBridge.kt`), reached directly from Rust through JNI.
//! Allows `paranoic_core::Storage` to read, list, create, rename and delete inside user-picked
//! `ACTION_OPEN_DOCUMENT_TREE` folders without requiring `MANAGE_EXTERNAL_STORAGE`.

use crate::jni_keys::HOST;
use jni::objects::{JByteArray, JClass, JValue};
use jni::JNIEnv;
use paranoic_bridge::{
    PlatformSaf, SafChild, SafListPage, SafMeta, SafReadSession, SafSpace, SAF_IO, SAF_OK,
};
use std::sync::Arc;

fn with_saf<T>(call: impl FnOnce(&mut JNIEnv, &JClass) -> Option<T>) -> Option<T> {
    let host = HOST.get()?;
    let class = host.saf.as_ref()?;
    let mut env = host.vm.attach_current_thread_permanently().ok()?;
    let class: &JClass = class.as_obj().into();
    env.with_local_frame::<_, Option<T>, jni::errors::Error>(24, |env| {
        let result = call(env, class);
        if env.exception_check().unwrap_or(false) {
            let _ = env.exception_clear();
            return Ok(None);
        }
        Ok(result)
    })
    .ok()
    .flatten()
}

struct Cursor<'a> {
    buf: &'a [u8],
    pos: usize,
}

impl<'a> Cursor<'a> {
    fn new(buf: &'a [u8]) -> Self { Self { buf, pos: 0 } }
    fn take(&mut self, n: usize) -> Option<&'a [u8]> {
        let end = self.pos.checked_add(n)?;
        let slice = self.buf.get(self.pos..end)?;
        self.pos = end;
        Some(slice)
    }
    fn u8(&mut self) -> Option<u8> { Some(self.take(1)?[0]) }
    fn u16(&mut self) -> Option<u16> {
        let b = self.take(2)?;
        Some(u16::from_le_bytes([b[0], b[1]]))
    }
    fn u32(&mut self) -> Option<u32> {
        let b = self.take(4)?;
        Some(u32::from_le_bytes([b[0], b[1], b[2], b[3]]))
    }
    fn u64(&mut self) -> Option<u64> {
        let b = self.take(8)?;
        Some(u64::from_le_bytes([b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7]]))
    }
    fn string(&mut self) -> Option<String> {
        let len = usize::from(self.u16()?);
        let bytes = self.take(len)?;
        std::str::from_utf8(bytes).ok().map(str::to_owned)
    }
}

fn decode_read_session(raw: &[u8]) -> Result<SafReadSession, u8> {
    let mut c = Cursor::new(raw);
    let status = c.u8().ok_or(SAF_IO)?;
    if status != SAF_OK { return Err(status); }
    let handle = c.u64().ok_or(SAF_IO)?;
    let size = c.u64().ok_or(SAF_IO)?;
    let seekable = c.u8().ok_or(SAF_IO)? != 0;
    Ok(SafReadSession { handle, size, seekable })
}

struct AndroidSaf;

impl PlatformSaf for AndroidSaf {
    fn stat(&self, tree_uri: &str, rel_path: &str) -> Result<SafMeta, u8> {
        let raw = with_saf(|env, class| {
            let u = env.new_string(tree_uri).ok()?;
            let p = env.new_string(rel_path).ok()?;
            let val = env.call_static_method(
                class,
                "statPacked",
                "(Ljava/lang/String;Ljava/lang/String;)[B",
                &[JValue::Object(&u), JValue::Object(&p)],
            ).ok()?;
            let obj = val.l().ok()?;
            if obj.is_null() { return None; }
            env.convert_byte_array(JByteArray::from(obj)).ok()
        }).ok_or(SAF_IO)?;
        let mut c = Cursor::new(&raw);
        let status = c.u8().ok_or(SAF_IO)?;
        if status != SAF_OK { return Err(status); }
        let kind = c.u8().ok_or(SAF_IO)?;
        let bytes = c.u64().ok_or(SAF_IO)?;
        let modified = c.u64().ok_or(SAF_IO)?;
        Ok(SafMeta { kind, bytes, modified_ms: (modified > 0).then_some(modified) })
    }

    fn list(&self, tree_uri: &str, rel_path: &str, limit: u32) -> Result<SafListPage, u8> {
        let raw = with_saf(|env, class| {
            let u = env.new_string(tree_uri).ok()?;
            let p = env.new_string(rel_path).ok()?;
            let val = env.call_static_method(
                class,
                "listPacked",
                "(Ljava/lang/String;Ljava/lang/String;I)[B",
                &[JValue::Object(&u), JValue::Object(&p), JValue::Int(limit.min(50_000) as i32)],
            ).ok()?;
            let obj = val.l().ok()?;
            if obj.is_null() { return None; }
            env.convert_byte_array(JByteArray::from(obj)).ok()
        }).ok_or(SAF_IO)?;
        let mut c = Cursor::new(&raw);
        let status = c.u8().ok_or(SAF_IO)?;
        if status != SAF_OK { return Err(status); }
        let has_more = c.u8().ok_or(SAF_IO)? != 0;
        let count = usize::try_from(c.u32().ok_or(SAF_IO)?).map_err(|_| SAF_IO)?.min(50_000);
        let mut out = Vec::with_capacity(count);
        for _ in 0..count {
            let name = c.string().ok_or(SAF_IO)?;
            let kind = c.u8().ok_or(SAF_IO)?;
            let bytes = c.u64().ok_or(SAF_IO)?;
            let modified = c.u64().ok_or(SAF_IO)?;
            out.push(SafChild { name, kind, bytes, modified_ms: (modified > 0).then_some(modified) });
        }
        Ok(SafListPage { children: out, has_more })
    }

    fn open_read_session(&self, tree_uri: &str, rel_path: &str) -> Result<SafReadSession, u8> {
        let raw = with_saf(|env, class| {
            let u = env.new_string(tree_uri).ok()?;
            let p = env.new_string(rel_path).ok()?;
            let val = env.call_static_method(
                class,
                "openReadSessionPacked",
                "(Ljava/lang/String;Ljava/lang/String;)[B",
                &[JValue::Object(&u), JValue::Object(&p)],
            ).ok()?;
            let obj = val.l().ok()?;
            if obj.is_null() { return None; }
            env.convert_byte_array(JByteArray::from(obj)).ok()
        }).ok_or(SAF_IO)?;
        decode_read_session(&raw)
    }

    fn open_read_session_uri(&self, doc_uri: &str) -> Result<SafReadSession, u8> {
        let raw = with_saf(|env, class| {
            let u = env.new_string(doc_uri).ok()?;
            let val = env.call_static_method(
                class,
                "openReadSessionUriPacked",
                "(Ljava/lang/String;)[B",
                &[JValue::Object(&u)],
            ).ok()?;
            let obj = val.l().ok()?;
            if obj.is_null() { return None; }
            env.convert_byte_array(JByteArray::from(obj)).ok()
        }).ok_or(SAF_IO)?;
        decode_read_session(&raw)
    }

    fn read_session_at(&self, handle: u64, offset: u64, len: u32) -> Result<Vec<u8>, u8> {
        let raw = with_saf(|env, class| {
            let val = env.call_static_method(
                class,
                "readSessionAtPacked",
                "(JJI)[B",
                &[JValue::Long(handle as i64), JValue::Long(offset as i64), JValue::Int(len.min(1 << 20) as i32)],
            ).ok()?;
            let obj = val.l().ok()?;
            if obj.is_null() { return None; }
            env.convert_byte_array(JByteArray::from(obj)).ok()
        }).ok_or(SAF_IO)?;
        let (&status, body) = raw.split_first().ok_or(SAF_IO)?;
        if status != SAF_OK { return Err(status); }
        Ok(body.to_vec())
    }

    fn close_read_session(&self, handle: u64) {
        let _ = with_saf(|env, class| {
            let _ = env.call_static_method(
                class,
                "closeReadSession",
                "(J)V",
                &[JValue::Long(handle as i64)],
            );
            Some(())
        });
    }

    fn open_write_temp(&self, tree_uri: &str, parent_rel: &str, temp_name: &str) -> Result<u64, u8> {
        let raw = with_saf(|env, class| {
            let u = env.new_string(tree_uri).ok()?;
            let p = env.new_string(parent_rel).ok()?;
            let t = env.new_string(temp_name).ok()?;
            let val = env.call_static_method(
                class,
                "openWriteTempPacked",
                "(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;)[B",
                &[JValue::Object(&u), JValue::Object(&p), JValue::Object(&t)],
            ).ok()?;
            let obj = val.l().ok()?;
            if obj.is_null() { return None; }
            env.convert_byte_array(JByteArray::from(obj)).ok()
        }).ok_or(SAF_IO)?;
        let mut c = Cursor::new(&raw);
        let status = c.u8().ok_or(SAF_IO)?;
        if status != SAF_OK { return Err(status); }
        c.u64().ok_or(SAF_IO)
    }

    fn write_temp_chunk(&self, handle: u64, data: &[u8]) -> Result<(), u8> {
        let status = with_saf(|env, class| {
            let arr = env.byte_array_from_slice(data).ok()?;
            let val = env.call_static_method(
                class,
                "writeTempChunk",
                "(J[B)I",
                &[JValue::Long(handle as i64), JValue::Object(&arr)],
            ).ok()?;
            val.i().ok().map(|v| v as u8)
        }).ok_or(SAF_IO)?;
        if status == SAF_OK { Ok(()) } else { Err(status) }
    }

    fn commit_write_temp(&self, handle: u64, final_name: &str, expected_bytes: u64) -> Result<String, u8> {
        let raw = with_saf(|env, class| {
            let n = env.new_string(final_name).ok()?;
            let val = env.call_static_method(
                class,
                "commitWriteTempPacked",
                "(JLjava/lang/String;J)[B",
                &[JValue::Long(handle as i64), JValue::Object(&n), JValue::Long(expected_bytes as i64)],
            ).ok()?;
            let obj = val.l().ok()?;
            if obj.is_null() { return None; }
            env.convert_byte_array(JByteArray::from(obj)).ok()
        }).ok_or(SAF_IO)?;
        let mut c = Cursor::new(&raw);
        let status = c.u8().ok_or(SAF_IO)?;
        if status != SAF_OK { return Err(status); }
        c.string().ok_or(SAF_IO)
    }

    fn abort_write_temp(&self, handle: u64) {
        let _ = with_saf(|env, class| {
            let _ = env.call_static_method(
                class,
                "abortWriteTemp",
                "(J)V",
                &[JValue::Long(handle as i64)],
            );
            Some(())
        });
    }

    fn create_dir(&self, tree_uri: &str, rel_path: &str) -> Result<(), u8> {
        let status = with_saf(|env, class| {
            let u = env.new_string(tree_uri).ok()?;
            let p = env.new_string(rel_path).ok()?;
            let val = env.call_static_method(
                class,
                "createDir",
                "(Ljava/lang/String;Ljava/lang/String;)I",
                &[JValue::Object(&u), JValue::Object(&p)],
            ).ok()?;
            val.i().ok().map(|v| v as u8)
        }).ok_or(SAF_IO)?;
        if status == SAF_OK { Ok(()) } else { Err(status) }
    }

    fn delete_entry(&self, tree_uri: &str, rel_path: &str) -> Result<(), u8> {
        let status = with_saf(|env, class| {
            let u = env.new_string(tree_uri).ok()?;
            let p = env.new_string(rel_path).ok()?;
            let val = env.call_static_method(
                class,
                "deleteEntry",
                "(Ljava/lang/String;Ljava/lang/String;)I",
                &[JValue::Object(&u), JValue::Object(&p)],
            ).ok()?;
            val.i().ok().map(|v| v as u8)
        }).ok_or(SAF_IO)?;
        if status == SAF_OK { Ok(()) } else { Err(status) }
    }

    fn rename_entry(&self, tree_uri: &str, rel_path: &str, new_name: &str) -> Result<(), u8> {
        let status = with_saf(|env, class| {
            let u = env.new_string(tree_uri).ok()?;
            let p = env.new_string(rel_path).ok()?;
            let n = env.new_string(new_name).ok()?;
            let val = env.call_static_method(
                class,
                "renameEntry",
                "(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;)I",
                &[JValue::Object(&u), JValue::Object(&p), JValue::Object(&n)],
            ).ok()?;
            val.i().ok().map(|v| v as u8)
        }).ok_or(SAF_IO)?;
        if status == SAF_OK { Ok(()) } else { Err(status) }
    }

    fn space(&self, tree_uri: &str) -> Option<SafSpace> {
        let raw = with_saf(|env, class| {
            let u = env.new_string(tree_uri).ok()?;
            let val = env.call_static_method(
                class,
                "spacePacked",
                "(Ljava/lang/String;)[B",
                &[JValue::Object(&u)],
            ).ok()?;
            let obj = val.l().ok()?;
            if obj.is_null() { return None; }
            env.convert_byte_array(JByteArray::from(obj)).ok()
        })?;
        let mut c = Cursor::new(&raw);
        let total = c.u64()?;
        let free = c.u64()?;
        if total == 0 { None } else { Some(SafSpace { total, free }) }
    }
}

pub(crate) fn saf() -> Option<Arc<dyn PlatformSaf>> {
    HOST.get().and_then(|h| h.saf.as_ref()).map(|_| Arc::new(AndroidSaf) as Arc<dyn PlatformSaf>)
}
