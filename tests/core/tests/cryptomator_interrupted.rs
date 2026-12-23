//! A Cryptomator rename stopped half-way: the entry is under neither name, and the owner
//! must be able to finish the rename or get the old name back from the app.
#![cfg(target_os = "linux")]
#![allow(clippy::unwrap_used, clippy::expect_used)]
use paranoic_app::{App, Spot, StartConfig, VaultFormat};
use paranoic_core::{JobRecord, JobState, Operation, ResourcePath, StorageId};
use paranoic_formats::{CryptomatorPlan, CryptomatorReader};
use paranoic_local::{Access, LocalStorage};
use std::{fs, os::unix::fs::PermissionsExt, path::{Path, PathBuf}, sync::Arc, time::Duration};
use uuid::Uuid;

const PASSWORD: &str = "Zq7-vault+Mirage-91!xkT";

struct Bench { root: PathBuf }
impl Drop for Bench { fn drop(&mut self) { let _ = fs::remove_dir_all(&self.root); } }
impl Bench {
    fn new() -> Self {
        let root = std::env::temp_dir().join(format!("paranoic-cm-interrupted-{}", Uuid::new_v4()));
        for dir in ["state", "workspace", "drive"] { fs::create_dir_all(root.join(dir)).unwrap(); }
        Self { root }
    }
    fn drive(&self) -> PathBuf { self.root.join("drive") }
    fn start(&self) -> Arc<App> {
        App::start(StartConfig {
            state_root: self.root.join("state").to_string_lossy().into_owned(),
            workspace_root: self.root.join("workspace").to_string_lossy().into_owned(),
            pdfium_library: String::new(), pdf_worker: String::new(),
        }).unwrap()
    }
}
fn open(app: &App, place: &str) -> String {
    app.vault_open_at(Spot { place_id: place.into(), path: "vault".into() }, VaultFormat::Cryptomator, PASSWORD.into()).unwrap()
}
fn names(app: &App, vault: &str) -> Vec<String> {
    app.vault_list(vault.into(), vec![]).unwrap().entries.into_iter().map(|e| e.name).collect()
}
fn content(reader: &CryptomatorReader, name: &str) -> Vec<u8> {
    use std::{cell::RefCell, io::Write, rc::Rc};
    struct Sink(Rc<RefCell<Vec<u8>>>);
    impl Write for Sink {
        fn write(&mut self, data: &[u8]) -> std::io::Result<usize> { self.0.borrow_mut().extend_from_slice(data); Ok(data.len()) }
        fn flush(&mut self) -> std::io::Result<()> { Ok(()) }
    }
    impl paranoic_crypto::StreamSink for Sink {
        fn commit(self: Box<Self>) -> paranoic_crypto::Result<()> { Ok(()) }
        fn abort(self: Box<Self>) -> paranoic_crypto::Result<()> { Ok(()) }
    }
    let out = Rc::new(RefCell::new(Vec::new()));
    reader.decrypt_file(&[name.into()], Box::new(Sink(out.clone())), Default::default(),
        paranoic_formats::CryptomatorLengthPolicy::RequireTrusted(7), |_| Ok(())).unwrap();
    let bytes = out.borrow().clone();
    bytes
}
fn reader(bench: &Bench, place: &str) -> CryptomatorReader {
    let storage = LocalStorage::open(StorageId(place.parse().unwrap()), bench.drive(), Access::ReadWrite).unwrap();
    CryptomatorReader::open(Arc::new(storage), ResourcePath::parse("vault").unwrap(),
        zeroize::Zeroizing::new(PASSWORD.into()), Duration::from_secs(600), || Ok(())).unwrap()
}
fn create(app: &App, place: &str) -> String {
    app.vault_create_at(Spot { place_id: place.into(), path: String::new() }, "vault".into(), VaultFormat::Cryptomator, PASSWORD.into()).unwrap()
}

/// Puts the last finished rename back into the state a power cut leaves: the entry sits in the
/// private staging folder and the journal does not know how the job ended.
fn interrupt(bench: &Bench) -> bool {
    let db = rusqlite::Connection::open(bench.root.join("state/operations.sqlite3")).unwrap();
    let (id, text): (String, String) = db.query_row("SELECT id, record FROM jobs ORDER BY sequence DESC LIMIT 1", [], |r| Ok((r.get(0)?, r.get(1)?))).unwrap();
    let mut record: JobRecord = serde_json::from_str(&text).unwrap();
    let (source, target, mapped) = match &record.operation {
        Operation::RenameMapped { source, target, .. } => (source, target, true),
        Operation::ReshapeDirectory { source, target, .. } => (source, target, false),
        other => panic!("not a wrapper rename: {other:?}"),
    };
    let staging = bench.drive().join(source.path.as_str()).with_file_name(format!(".paranoic-{id}"));
    let _ = fs::remove_dir_all(&staging);
    fs::create_dir(&staging).unwrap();
    fs::set_permissions(&staging, fs::Permissions::from_mode(0o700)).unwrap();
    fs::rename(bench.drive().join(target.path.as_str()), staging.join("entry")).unwrap();
    record.state = JobState::Running;
    record.result = None;
    db.execute("UPDATE jobs SET state='running', record=?1 WHERE id=?2", rusqlite::params![serde_json::to_string(&record).unwrap(), id]).unwrap();
    mapped
}

#[test]
fn an_interrupted_wrapper_rename_is_finished_or_put_back() {
    let bench = Bench::new();
    let mut app = bench.start();
    let place = app.attach_folder(bench.drive().to_string_lossy().into_owned()).unwrap().id;
    let mut vault = create(&app, &place);
    let long = |tag: &str| format!("{tag}-{}", "n".repeat(180));
    app.vault_add_bytes(vault.clone(), vec![], long("file"), b"content".to_vec()).unwrap();
    app.vault_mkdir(vault.clone(), vec![], "folder".into()).unwrap();
    // A file with a long name on both sides, and a folder whose name becomes long.
    for (old, new, folder, mapped) in [(long("file"), long("renamed"), false, true), ("folder".to_string(), long("folder"), true, false)] {
        for finish in [false, true] {
            app.vault_rename(vault.clone(), vec![], old.clone(), new.clone(), folder).unwrap();
            drop(app);
            assert_eq!(interrupt(&bench), mapped);
            app = bench.start();
            vault = open(&app, &place);
            assert!(!names(&app, &vault).contains(&old) && !names(&app, &vault).contains(&new));
            let items = app.attention().unwrap();
            assert_eq!(items.len(), 1);
            let item = &items[0];
            assert_eq!((item.reason, item.can_restore, item.can_finish, item.can_accept), (5, true, true, false));
            if finish { app.attention_finish(item.job.id.clone()).unwrap(); } else { app.attention_restore(item.job.id.clone()).unwrap(); }
            assert!(app.attention().unwrap().is_empty(), "the item closes once the entry is back");
            assert!(names(&app, &vault).contains(if finish { &new } else { &old }));
        }
    }
    assert_eq!(content(&reader(&bench, &place), &long("renamed")), b"content");
}

fn apply(drive: &Path, step: &Operation) {
    let at = |path: &ResourcePath| drive.join(path.as_str());
    match step {
        Operation::PublishTree { target, files } => {
            fs::create_dir(at(&target.path)).unwrap();
            for file in files { fs::write(at(&target.path).join(file.path.as_str()), &file.bytes).unwrap(); }
        }
        Operation::Move { source, target } => fs::rename(at(&source.path), at(&target.path)).unwrap(),
        Operation::DeleteFile { target } => fs::remove_file(at(&target.path)).unwrap(),
        Operation::DeleteEmptyDirectory { target } => fs::remove_dir(at(&target.path)).unwrap(),
        other => panic!("{other:?}"),
    }
}

/// A file whose name crosses the shortening limit is renamed in several steps. Stopped after
/// any of them (crash, automatic lock), it is under one of its names once the vault is opened.
#[test]
fn a_staged_file_rename_is_finished_when_the_vault_is_opened() {
    let bench = Bench::new();
    let app = bench.start();
    let place = app.attach_folder(bench.drive().to_string_lossy().into_owned()).unwrap().id;
    let vault = create(&app, &place);
    app.vault_add_bytes(vault, vec![], "short.txt".into(), b"content".to_vec()).unwrap();
    let raw = reader(&bench, &place);
    let long = "x".repeat(200);
    let pending = bench.root.join("state/cryptomator-pending");
    fs::create_dir_all(&pending).unwrap();
    let run = |old: &str, new: &str, done: usize, taken: bool| {
        let plan: CryptomatorPlan = raw.prepare_file_reshape(&[], old, &[], new, Uuid::new_v4(), || Ok(())).unwrap();
        for step in &plan.steps()[..done] { apply(&bench.drive(), step); }
        if taken {
            let vault = open(&app, &place);
            app.vault_add_bytes(vault, vec![], new.into(), b"another".to_vec()).unwrap();
        }
        let record = pending.join(format!("{}.json", plan.plan_id().simple()));
        fs::write(&record, plan.to_json().unwrap()).unwrap();
        let vault = open(&app, &place);
        assert!(!record.exists(), "the plan is dropped once nothing is left of it");
        assert!(app.attention().unwrap().is_empty());
        let names = names(&app, &vault);
        assert!(!fs::read_dir(bench.drive().join(plan.steps()[0].target().path.parent_and_name().unwrap().0.as_str())).unwrap()
            .any(|e| e.unwrap().file_name().to_string_lossy().starts_with(".pnc-")), "no staging left");
        names
    };
    // How many steps were done, and the name the file must have afterwards.
    let mut name = "short.txt".to_string();
    for (done, renamed) in [(0, false), (1, false), (2, true), (0, false), (1, true), (2, true), (2, true), (3, true), (3, true), (4, true), (4, true)] {
        let other = if name == long { "short.txt".to_string() } else { long.clone() };
        let steps = if name == long { 4 } else { 3 };
        let now = run(&name, &other, done.min(steps), false);
        if renamed { name = other; }
        assert_eq!(now, vec![name.clone()], "after {done} steps");
        assert_eq!(content(&raw, &name), b"content");
    }
    // The new name was taken meanwhile: the file goes back under the old one, nothing is replaced.
    for _ in 0..2 {
        let other = if name == long { "short.txt".to_string() } else { long.clone() };
        let done = if name == long { 1 } else { 2 };
        let mut expected = vec![name.clone(), other.clone()];
        expected.sort();
        assert_eq!(run(&name, &other, done, true), expected);
        assert_eq!((content(&raw, &name), content(&raw, &other)), (b"content".to_vec(), b"another".to_vec()));
        let vault = open(&app, &place);
        app.vault_delete(vault.clone(), vec![], other.clone(), false).unwrap();
        app.vault_rename(vault, vec![], name.clone(), other.clone(), false).unwrap();
        name = other;
    }
}
