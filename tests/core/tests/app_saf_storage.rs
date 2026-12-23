//! End-to-end tests for SAF ("selected folders only"):
//! attaching SAF tree URIs, browsing, creating folders, writing/reading, journaled copy,
//! duplicate cleanup scan, volume space reporting, persistence across restart, and detachment.

use std::collections::BTreeMap;
use std::sync::{Arc, Mutex};

use paranoic_app::{App, Conflict, PlatformKeys, Spot, StartConfig, TransferMode};
use paranoic_bridge::{
    saf::SafStorage, PlatformSaf, SafChild, SafListPage, SafMeta, SafReadSession, SafSpace,
    SAF_ALREADY_EXISTS, SAF_INVALID, SAF_IO, SAF_NOT_FOUND,
};
use paranoic_core::{ErrorCode, JobId, ResourcePath, Storage, StorageId};
use paranoic_tests::TestSealer;
use std::io::Write as _;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};

#[derive(Clone)]
enum Node {
    Dir,
    File(Vec<u8>),
}

struct TempWrite {
    tree_uri: String,
    parent_rel: String,
    temp_rel: String,
    buf: Vec<u8>,
}

struct ReadSessionState {
    data: Vec<u8>,
}

/// Deterministic in-memory `PlatformSaf` simulating Android's `DocumentsContract`.
#[derive(Default)]
struct MockSaf {
    trees: Mutex<BTreeMap<String, BTreeMap<String, Node>>>,
    spaces: Mutex<BTreeMap<String, SafSpace>>,
    temp_writes: Mutex<BTreeMap<u64, TempWrite>>,
    read_sessions: Mutex<BTreeMap<u64, ReadSessionState>>,
    doc_uris: Mutex<BTreeMap<String, (String, String)>>,
    next_handle: AtomicU64,
    write_chunk_calls: AtomicU64,
    open_read_calls: AtomicU64,
    read_session_calls: AtomicU64,
    delete_calls: AtomicU64,
    fail_list_io: AtomicBool,
    fail_on_chunk_number: AtomicU64,
    /// Test hook: replaces the published document's bytes immediately after
    /// `commit_write_temp` succeeds, simulating an external writer replacing the file before readback.
    replace_after_commit: Mutex<Option<Vec<u8>>>,
}

impl MockSaf {
    fn add_tree(&self, uri: &str, total: u64, free: u64) {
        let mut t = BTreeMap::new();
        t.insert(String::new(), Node::Dir);
        self.trees.lock().unwrap().insert(uri.to_owned(), t);
        self.spaces.lock().unwrap().insert(uri.to_owned(), SafSpace { total, free });
    }

    fn seed_file(&self, uri: &str, rel: &str, bytes: &[u8]) {
        let mut trees = self.trees.lock().unwrap();
        let tree = trees.get_mut(uri).unwrap();
        tree.insert(rel.to_owned(), Node::File(bytes.to_vec()));
    }

    fn all_paths(&self, uri: &str) -> Vec<String> {
        let trees = self.trees.lock().unwrap();
        trees.get(uri).map(|t| t.keys().cloned().collect()).unwrap_or_default()
    }

    fn open_read_data(&self, data: Vec<u8>) -> SafReadSession {
        let size = data.len() as u64;
        let handle = self.next_handle.fetch_add(1, Ordering::AcqRel) + 1;
        self.open_read_calls.fetch_add(1, Ordering::AcqRel);
        self.read_sessions.lock().unwrap().insert(handle, ReadSessionState { data });
        SafReadSession { handle, size, seekable: true }
    }
}

impl PlatformSaf for MockSaf {
    fn stat(&self, tree_uri: &str, rel_path: &str) -> Result<SafMeta, u8> {
        let trees = self.trees.lock().unwrap();
        let tree = trees.get(tree_uri).ok_or(SAF_NOT_FOUND)?;
        match tree.get(rel_path) {
            Some(Node::Dir) => Ok(SafMeta { kind: 1, bytes: 0, modified_ms: Some(1_700_000_000_000) }),
            Some(Node::File(data)) => Ok(SafMeta { kind: 0, bytes: data.len() as u64, modified_ms: Some(1_700_000_000_000) }),
            None => Err(SAF_NOT_FOUND),
        }
    }

    fn list(&self, tree_uri: &str, rel_path: &str, limit: u32) -> Result<SafListPage, u8> {
        if self.fail_list_io.load(Ordering::Acquire) {
            return Err(SAF_IO);
        }
        let trees = self.trees.lock().unwrap();
        let tree = trees.get(tree_uri).ok_or(SAF_NOT_FOUND)?;
        if !matches!(tree.get(rel_path), Some(Node::Dir)) {
            return Err(SAF_NOT_FOUND);
        }
        let prefix = if rel_path.is_empty() { String::new() } else { format!("{rel_path}/") };
        let mut out = Vec::new();
        let mut has_more = false;
        for (path, node) in tree {
            if path.is_empty() || path == rel_path { continue; }
            let Some(rest) = path.strip_prefix(&prefix) else { continue };
            if rest.contains('/') { continue; }
            if out.len() >= limit as usize {
                has_more = true;
                break;
            }
            let (kind, bytes) = match node {
                Node::Dir => (1, 0),
                Node::File(b) => (0, b.len() as u64),
            };
            out.push(SafChild { name: rest.to_owned(), kind, bytes, modified_ms: Some(1_700_000_000_000) });
        }
        Ok(SafListPage { children: out, has_more })
    }

    fn open_read_session(&self, tree_uri: &str, rel_path: &str) -> Result<SafReadSession, u8> {
        let trees = self.trees.lock().unwrap();
        let tree = trees.get(tree_uri).ok_or(SAF_NOT_FOUND)?;
        let Some(Node::File(data)) = tree.get(rel_path) else { return Err(SAF_NOT_FOUND); };
        Ok(self.open_read_data(data.clone()))
    }

    fn open_read_session_uri(&self, doc_uri: &str) -> Result<SafReadSession, u8> {
        let (tree_uri, rel_path) = self
            .doc_uris
            .lock()
            .unwrap()
            .get(doc_uri)
            .cloned()
            .ok_or(SAF_NOT_FOUND)?;
        self.open_read_session(&tree_uri, &rel_path)
    }

    fn read_session_at(&self, handle: u64, offset: u64, len: u32) -> Result<Vec<u8>, u8> {
        self.read_session_calls.fetch_add(1, Ordering::AcqRel);
        let sessions = self.read_sessions.lock().unwrap();
        let state = sessions.get(&handle).ok_or(SAF_IO)?;
        let start = (offset as usize).min(state.data.len());
        let end = start.saturating_add(len as usize).min(state.data.len());
        Ok(state.data[start..end].to_vec())
    }

    fn close_read_session(&self, handle: u64) {
        self.read_sessions.lock().unwrap().remove(&handle);
    }

    fn open_write_temp(&self, tree_uri: &str, parent_rel: &str, temp_name: &str) -> Result<u64, u8> {
        let mut trees = self.trees.lock().unwrap();
        let tree = trees.get_mut(tree_uri).ok_or(SAF_NOT_FOUND)?;
        if !matches!(tree.get(parent_rel), Some(Node::Dir)) {
            return Err(SAF_NOT_FOUND);
        }
        let temp_rel = if parent_rel.is_empty() {
            temp_name.to_owned()
        } else {
            format!("{parent_rel}/{temp_name}")
        };
        if tree.contains_key(&temp_rel) {
            return Err(SAF_ALREADY_EXISTS);
        }
        tree.insert(temp_rel.clone(), Node::File(Vec::new()));
        let handle = self.next_handle.fetch_add(1, Ordering::AcqRel) + 1;
        self.temp_writes.lock().unwrap().insert(
            handle,
            TempWrite {
                tree_uri: tree_uri.to_owned(),
                parent_rel: parent_rel.to_owned(),
                temp_rel,
                buf: Vec::new(),
            },
        );
        Ok(handle)
    }

    fn write_temp_chunk(&self, handle: u64, data: &[u8]) -> Result<(), u8> {
        let call = self.write_chunk_calls.fetch_add(1, Ordering::AcqRel) + 1;
        let fail_at = self.fail_on_chunk_number.load(Ordering::Acquire);
        if fail_at > 0 && call == fail_at {
            return Err(SAF_IO);
        }
        let mut temps = self.temp_writes.lock().unwrap();
        let tw = temps.get_mut(&handle).ok_or(SAF_IO)?;
        tw.buf.extend_from_slice(data);
        let mut trees = self.trees.lock().unwrap();
        if let Some(tree) = trees.get_mut(&tw.tree_uri) {
            tree.insert(tw.temp_rel.clone(), Node::File(tw.buf.clone()));
        }
        Ok(())
    }

    fn commit_write_temp(&self, handle: u64, final_name: &str, expected_bytes: u64) -> Result<String, u8> {
        let tw = self.temp_writes.lock().unwrap().remove(&handle).ok_or(SAF_IO)?;
        let mut trees = self.trees.lock().unwrap();
        let tree = trees.get_mut(&tw.tree_uri).ok_or(SAF_NOT_FOUND)?;
        if tw.buf.len() as u64 != expected_bytes {
            tree.remove(&tw.temp_rel);
            return Err(SAF_IO);
        }
        let dst = if tw.parent_rel.is_empty() {
            final_name.to_owned()
        } else {
            format!("{}/{final_name}", tw.parent_rel)
        };
        if tree.contains_key(&dst) {
            tree.remove(&tw.temp_rel);
            return Err(SAF_ALREADY_EXISTS);
        }
        tree.remove(&tw.temp_rel);
        let final_bytes = self
            .replace_after_commit
            .lock()
            .unwrap()
            .take()
            .unwrap_or(tw.buf);
        tree.insert(dst.clone(), Node::File(final_bytes));
        let doc_uri = format!("{}#doc/{handle}/{dst}", tw.tree_uri);
        self.doc_uris.lock().unwrap().insert(doc_uri.clone(), (tw.tree_uri, dst));
        Ok(doc_uri)
    }

    fn abort_write_temp(&self, handle: u64) {
        if let Some(tw) = self.temp_writes.lock().unwrap().remove(&handle) {
            let mut trees = self.trees.lock().unwrap();
            if let Some(tree) = trees.get_mut(&tw.tree_uri) {
                tree.remove(&tw.temp_rel);
            }
        }
    }

    fn create_dir(&self, tree_uri: &str, rel_path: &str) -> Result<(), u8> {
        let mut trees = self.trees.lock().unwrap();
        let tree = trees.get_mut(tree_uri).ok_or(SAF_NOT_FOUND)?;
        if tree.contains_key(rel_path) { return Err(SAF_ALREADY_EXISTS); }
        tree.insert(rel_path.to_owned(), Node::Dir);
        Ok(())
    }

    fn delete_entry(&self, tree_uri: &str, rel_path: &str) -> Result<(), u8> {
        self.delete_calls.fetch_add(1, Ordering::AcqRel);
        let mut trees = self.trees.lock().unwrap();
        let tree = trees.get_mut(tree_uri).ok_or(SAF_NOT_FOUND)?;
        if tree.remove(rel_path).is_none() { return Err(SAF_NOT_FOUND); }
        Ok(())
    }

    fn rename_entry(&self, tree_uri: &str, rel_path: &str, new_name: &str) -> Result<(), u8> {
        if new_name.is_empty() || new_name.contains('/') { return Err(SAF_INVALID); }
        let mut trees = self.trees.lock().unwrap();
        let tree = trees.get_mut(tree_uri).ok_or(SAF_NOT_FOUND)?;
        let dst = match rel_path.rsplit_once('/') {
            Some((parent, _)) => format!("{parent}/{new_name}"),
            None => new_name.to_owned(),
        };
        if tree.contains_key(&dst) { return Err(SAF_ALREADY_EXISTS); }
        let node = tree.remove(rel_path).ok_or(SAF_NOT_FOUND)?;
        tree.insert(dst, node);
        Ok(())
    }

    fn space(&self, tree_uri: &str) -> Option<SafSpace> {
        self.spaces.lock().unwrap().get(tree_uri).copied()
    }
}

fn wait(app: &App, id: &str) {
    for _ in 0..500 {
        if let Some(j) = app.job(id.to_owned()).unwrap() {
            if !matches!(j.phase, paranoic_app::JobPhase::Queued | paranoic_app::JobPhase::Running) {
                assert_eq!(j.phase, paranoic_app::JobPhase::Done, "job failed: {j:?}");
                return;
            }
        }
        std::thread::sleep(std::time::Duration::from_millis(10));
    }
    panic!("job {id} timed out");
}

#[test]
fn saf_folder_attach_browse_copy_duplicates_overview_and_restart() {
    let dir = std::env::temp_dir().join(format!("paranoic-saf-test-{}", uuid::Uuid::new_v4()));
    let state = dir.join("state");
    let own_dir = dir.join("own");
    std::fs::create_dir_all(&own_dir).unwrap();

    let saf = Arc::new(MockSaf::default());
    let tree_uri = "content://com.android.externalstorage.documents/tree/primary%3ADocuments";
    saf.add_tree(tree_uri, 64 << 30, 24 << 30);
    // Two identical files for duplicate detection inside the SAF folder.
    let dup_payload = vec![b'P'; 2048];
    saf.seed_file(tree_uri, "copy1.txt", &dup_payload);
    saf.seed_file(tree_uri, "copy2.txt", &dup_payload);

    let cfg = StartConfig {
        state_root: state.display().to_string(),
        workspace_root: own_dir.display().to_string(),
        pdfium_library: String::new(),
        pdf_worker: String::new(),
    };
    let make_keys = || PlatformKeys {
        sealer: Some(TestSealer::new(0x55)),
        saf: Some(Arc::clone(&saf) as Arc<dyn PlatformSaf>),
        ..Default::default()
    };

    let place_id = {
        let app = App::start_with(cfg.clone(), make_keys()).unwrap();
        let saf_place = app.attach_saf_folder(tree_uri.into(), "Документы (SAF)".into()).unwrap();
        assert_eq!(saf_place.name, "Документы (SAF)");
        assert_eq!(app.place_saf_uri(saf_place.id.clone()).unwrap().as_deref(), Some(tree_uri));
        // SAF places have no POSIX path.
        assert!(app.local_path(Spot { place_id: saf_place.id.clone(), path: String::new() }).is_err());

        // List, create folder, and write a text file inside the SAF place.
        let list = app.list(Spot { place_id: saf_place.id.clone(), path: String::new() }).unwrap();
        assert_eq!(list.entries.len(), 2);

        let mk = app.create_folder(Spot { place_id: saf_place.id.clone(), path: String::new() }, "Sub".into(), App::new_request_id()).unwrap();
        wait(&app, &mk.id);
        app.text_save_as(Spot { place_id: saf_place.id.clone(), path: "Sub".into() }, "hello.txt".into(), "Привет SAF".into()).unwrap();
        let opened = app.text_open(Spot { place_id: saf_place.id.clone(), path: "Sub/hello.txt".into() }).unwrap();
        assert_eq!(opened.text, "Привет SAF");

        // Copy from SAF into internal memory through Core's journal.
        let own = app.places().unwrap().into_iter().find(|p| !p.removable).unwrap();
        let cp = app.transfer(
            Spot { place_id: saf_place.id.clone(), path: "Sub/hello.txt".into() },
            Spot { place_id: own.id.clone(), path: String::new() },
            "from_saf.txt".into(),
            TransferMode::Copy,
            Conflict::Refuse,
            App::new_request_id(),
        ).unwrap();
        wait(&app, &cp.id);
        assert_eq!(std::fs::read_to_string(own_dir.join("from_saf.txt")).unwrap(), "Привет SAF");

        // Duplicates scan works on the SAF folder.
        let cleanup = app.cleanup_scan(saf_place.id.clone()).unwrap();
        assert_eq!(cleanup.duplicates.len(), 1, "expected 1 duplicate pair inside SAF folder");
        assert_eq!(cleanup.duplicates[0].len(), 2);

        // Overview reports the SAF volume's total & free capacity.
        let ov = app.overview(saf_place.id.clone()).unwrap();
        assert_eq!(ov.total_bytes, 64 << 30);
        assert_eq!(ov.free_bytes, 24 << 30);

        saf_place.id
    };

    // Restart: saved SAF grant automatically mounts again with its saved label!
    {
        let app = App::start_with(cfg, make_keys()).unwrap();
        let found = app.places().unwrap().into_iter().find(|p| p.id == place_id);
        assert!(found.is_some(), "SAF place must persist across restart");
        assert_eq!(found.unwrap().name, "Документы (SAF)");

        // Detaching removes the SAF place cleanly.
        app.detach(place_id.clone()).unwrap();
        assert!(app.places().unwrap().into_iter().all(|p| p.id != place_id));
    }

    let _ = std::fs::remove_dir_all(&dir);
}

/// Truncated SAF directory listings MUST fail complete `Storage::list`,
/// report `skipped > 0` in `list_for_display`, and provider query errors MUST block directory deletion.
#[test]
fn saf_truncated_listing_and_query_errors_never_masquerade_as_complete_or_empty() {
    let saf = Arc::new(MockSaf::default());
    let tree_uri = "content://com.android.externalstorage.documents/tree/primary%3AAudit4";
    saf.add_tree(tree_uri, 10 << 30, 5 << 30);
    saf.seed_file(tree_uri, "a.txt", b"1");
    saf.seed_file(tree_uri, "b.txt", b"2");
    saf.seed_file(tree_uri, "c.txt", b"3");
    saf.create_dir(tree_uri, "folder").unwrap();
    saf.seed_file(tree_uri, "folder/keep.txt", b"precious");

    let storage = SafStorage::open(
        StorageId(uuid::Uuid::new_v4()),
        tree_uri.to_owned(),
        Arc::clone(&saf) as Arc<dyn PlatformSaf>,
    )
    .unwrap();

    // 4 items in root, limit 2 -> complete list MUST error with LimitExceeded.
    let err = storage.list(&ResourcePath::root(), 2).unwrap_err();
    assert_eq!(err.code, ErrorCode::LimitExceeded);

    // Display listing MUST report skipped > 0 when truncated.
    let partial = storage.list_for_display(&ResourcePath::root(), 2).unwrap();
    assert_eq!(partial.entries.len(), 2);
    assert!(partial.skipped > 0, "truncated display listing must report skipped > 0");

    // Provider cursor error (simulating query() == null) MUST prevent delete_empty_directory.
    saf.fail_list_io.store(true, Ordering::Release);
    let del_err = storage.delete_empty_directory(&ResourcePath::parse("folder").unwrap()).unwrap_err();
    assert_eq!(del_err.code, ErrorCode::Io);
    saf.fail_list_io.store(false, Ordering::Release);
    // Folder and its file must still exist intact.
    assert!(storage.metadata(&ResourcePath::parse("folder/keep.txt").unwrap()).is_ok());
}

/// SAF staged writes stream in 256 KiB chunks into a temp document,
/// verify size + BLAKE3 on publish, clean up temp documents on failure/abort, and never
/// leave a partial file under the final name.
#[test]
fn saf_streaming_temp_write_publishes_verified_and_cleans_up_on_failure_or_conflict() {
    let saf = Arc::new(MockSaf::default());
    let tree_uri = "content://com.android.externalstorage.documents/tree/primary%3AStream";
    saf.add_tree(tree_uri, 10 << 30, 5 << 30);

    let storage = SafStorage::open(
        StorageId(uuid::Uuid::new_v4()),
        tree_uri.to_owned(),
        Arc::clone(&saf) as Arc<dyn PlatformSaf>,
    )
    .unwrap();

    // 1. Stream a 1 MiB file (> 4 chunks of 256 KiB) and verify chunked delivery + readback.
    let big: Vec<u8> = (0..(1024 * 1024)).map(|i| ((i * 31 + 7) % 251) as u8).collect();
    let target = ResourcePath::parse("large.bin").unwrap();
    let mut writer = storage.stage(&target, JobId(uuid::Uuid::new_v4())).unwrap();
    writer.write_all(&big).unwrap();
    // Before publish, final name must NOT exist yet.
    assert!(storage.metadata(&target).is_err());
    writer.publish().unwrap();
    assert!(saf.write_chunk_calls.load(Ordering::Acquire) >= 4, "expected streaming multi-chunk writes");
    let mut read_back = Vec::new();
    storage.open_read(&target).unwrap().read_to_end(&mut read_back).unwrap();
    assert_eq!(read_back, big);
    // No leftover temp documents.
    assert!(saf.all_paths(tree_uri).iter().all(|p| !p.contains(".paranoic_tmp_")));

    // 2. Mid-stream write failure removes temp document and leaves NO partial file at final name.
    let fail_target = ResourcePath::parse("interrupted.bin").unwrap();
    let next_call = saf.write_chunk_calls.load(Ordering::Acquire) + 2;
    saf.fail_on_chunk_number.store(next_call, Ordering::Release);
    let mut writer2 = storage.stage(&fail_target, JobId(uuid::Uuid::new_v4())).unwrap();
    let write_res = writer2.write_all(&big);
    assert!(write_res.is_err());
    drop(writer2);
    saf.fail_on_chunk_number.store(0, Ordering::Release);
    assert!(storage.metadata(&fail_target).is_err(), "partial file must not exist under final name");
    assert!(saf.all_paths(tree_uri).iter().all(|p| !p.contains(".paranoic_tmp_")), "temp doc must be cleaned up");

    // 3. Conflict created concurrently before publish preserves original and deletes temp doc.
    let race_target = ResourcePath::parse("race.txt").unwrap();
    let mut writer3 = storage.stage(&race_target, JobId(uuid::Uuid::new_v4())).unwrap();
    writer3.write_all(b"new payload").unwrap();
    saf.seed_file(tree_uri, "race.txt", b"original owner data");
    let pub_err = writer3.publish().unwrap_err();
    assert_eq!(pub_err.code, ErrorCode::AlreadyExists);
    let mut kept = Vec::new();
    storage.open_read(&race_target).unwrap().read_to_end(&mut kept).unwrap();
    assert_eq!(kept, b"original owner data");
    assert!(saf.all_paths(tree_uri).iter().all(|p| !p.contains(".paranoic_tmp_")));
}

#[test]
fn saf_publish_preserves_replacement_document_on_post_publish_mismatch_p0_1() {
    let saf = Arc::new(MockSaf::default());
    let tree_uri = "content://com.android.externalstorage.documents/tree/primary%3AP01";
    saf.add_tree(tree_uri, 10 << 30, 5 << 30);

    let storage = SafStorage::open(
        StorageId(uuid::Uuid::new_v4()),
        tree_uri.to_owned(),
        Arc::clone(&saf) as Arc<dyn PlatformSaf>,
    )
    .unwrap();

    // Simulate an external replacement overwriting the published document right after rename
    // and before post-publish BLAKE3 verification runs.
    let replacement = b"external replacement payload of exact same length!".to_vec();
    let original = b"our freshly written payload of exact same length!!".to_vec();
    assert_eq!(replacement.len(), original.len());
    *saf.replace_after_commit.lock().unwrap() = Some(replacement.clone());

    let target = ResourcePath::parse("important.doc").unwrap();
    let mut writer = storage.stage(&target, JobId(uuid::Uuid::new_v4())).unwrap();
    writer.write_all(&original).unwrap();
    let err = writer.publish().unwrap_err();

    assert_eq!(
        err.code,
        ErrorCode::NeedsAttention,
        "post-publish verification mismatch must report NeedsAttention"
    );
    assert_eq!(
        saf.delete_calls.load(Ordering::Acquire),
        0,
        "MUST NEVER auto-delete a published SAF document by path after publication"
    );
    let mut surviving = Vec::new();
    storage.open_read(&target).unwrap().read_to_end(&mut surviving).unwrap();
    assert_eq!(surviving, replacement, "replacement document must survive intact");
}

#[test]
fn saf_streaming_read_opens_descriptor_once_for_multichunk_file_p1_1() {
    let saf = Arc::new(MockSaf::default());
    let tree_uri = "content://com.android.externalstorage.documents/tree/primary%3AP11";
    saf.add_tree(tree_uri, 10 << 30, 5 << 30);
    let big: Vec<u8> = (0..(2 * 1024 * 1024)).map(|i| ((i * 17 + 3) % 251) as u8).collect();
    saf.seed_file(tree_uri, "video.bin", &big);

    let storage = SafStorage::open(
        StorageId(uuid::Uuid::new_v4()),
        tree_uri.to_owned(),
        Arc::clone(&saf) as Arc<dyn PlatformSaf>,
    )
    .unwrap();

    let target = ResourcePath::parse("video.bin").unwrap();
    {
        let mut reader = storage.open_read(&target).unwrap();
        let mut buf = Vec::new();
        reader.read_to_end(&mut buf).unwrap();
        assert_eq!(buf, big);
    }

    assert_eq!(
        saf.open_read_calls.load(Ordering::Acquire),
        1,
        "2 MiB SAF read must open OS descriptor ONCE, not once per 256 KiB chunk"
    );
    assert!(
        saf.read_session_calls.load(Ordering::Acquire) >= 4,
        "expected multi-chunk streaming reads over the single open handle"
    );
    assert!(
        saf.read_sessions.lock().unwrap().is_empty(),
        "dropping ReadHandle must close the SAF read session cleanly"
    );
}

