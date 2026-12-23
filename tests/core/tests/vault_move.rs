//! Moving entries between folders of one open encrypted folder, in both formats.
#![cfg(target_os = "linux")]
#![allow(clippy::unwrap_used, clippy::expect_used)]
use paranoic_app::{App, Spot, StartConfig, VaultFormat};
use std::fs;
use uuid::Uuid;

const PASSWORD: &str = "Zq7-vault+Mirage-91!xkT";

fn names(app: &App, vault: &str, path: &[&str]) -> Vec<String> {
    let mut names: Vec<String> = app.vault_list(vault.into(), own(path)).unwrap().entries.into_iter().map(|e| e.name).collect();
    names.sort();
    names
}
fn own(path: &[&str]) -> Vec<String> { path.iter().map(|p| (*p).to_owned()).collect() }

fn moves(format: VaultFormat) {
    let root = std::env::temp_dir().join(format!("paranoic-vault-move-{}", Uuid::new_v4()));
    for dir in ["state", "workspace", "drive"] { fs::create_dir_all(root.join(dir)).unwrap(); }
    let app = App::start(StartConfig {
        state_root: root.join("state").to_string_lossy().into_owned(),
        workspace_root: root.join("workspace").to_string_lossy().into_owned(),
        pdfium_library: String::new(), pdf_worker: String::new(),
    }).unwrap();
    let place = app.attach_folder(root.join("drive").to_string_lossy().into_owned()).unwrap().id;
    let at = Spot { place_id: place.clone(), path: "vault".into() };
    let create = |f| app.vault_create_at(Spot { place_id: place.clone(), path: String::new() }, "vault".into(), f, PASSWORD.into()).unwrap();
    let reopen = |f| app.vault_open_at(at.clone(), f, PASSWORD.into()).unwrap();
    let cryptomator = matches!(format, VaultFormat::Cryptomator);
    let format = || if cryptomator { VaultFormat::Cryptomator } else { VaultFormat::Paranoic };

    let v = create(format());
    // A name long enough to change Cryptomator's shortening class is not needed for a move: both classes are covered.
    let long = format!("{}.txt", "д".repeat(90));
    for (name, data) in [("a.txt", "one"), (long.as_str(), "two")] {
        app.vault_add_bytes(v.clone(), vec![], name.into(), data.into()).unwrap();
    }
    app.vault_mkdir(v.clone(), vec![], "docs".into()).unwrap();
    app.vault_mkdir(v.clone(), own(&["docs"]), "deep".into()).unwrap();
    app.vault_mkdir(v.clone(), vec![], "other".into()).unwrap();

    app.vault_move(v.clone(), vec![], "a.txt".into(), own(&["docs", "deep"]), false).unwrap();
    app.vault_move(v.clone(), vec![], long.clone(), own(&["docs"]), false).unwrap();
    app.vault_move(v.clone(), own(&["docs"]), "deep".into(), own(&["other"]), true).unwrap();
    // Never over an existing name, never a folder into itself, never "nowhere".
    app.vault_add_bytes(v.clone(), vec![], "a.txt".into(), "new".into()).unwrap();
    assert!(app.vault_move(v.clone(), vec![], "a.txt".into(), own(&["other", "deep"]), false).is_err());
    assert!(app.vault_move(v.clone(), vec![], "other".into(), own(&["other", "deep"]), true).is_err());
    assert!(app.vault_move(v.clone(), vec![], "a.txt".into(), vec![], false).is_err());
    assert!(app.vault_move(v.clone(), vec![], "a.txt".into(), own(&["missing"]), false).is_err());
    app.vault_lock(v).unwrap();

    let v = reopen(format());
    assert_eq!(names(&app, &v, &[]), ["a.txt", "docs", "other"]);
    assert_eq!(names(&app, &v, &["docs"]), [long.clone()]);
    assert_eq!(names(&app, &v, &["other", "deep"]), ["a.txt"]);
    assert_eq!(app.vault_read(v.clone(), own(&["other", "deep"]), "a.txt".into()).unwrap(), b"one");
    assert_eq!(app.vault_read(v.clone(), own(&["docs"]), long).unwrap(), b"two");
    assert_eq!(app.vault_read(v.clone(), vec![], "a.txt".into()).unwrap(), b"new");
    app.vault_lock(v).unwrap();
    let _ = fs::remove_dir_all(root);
}

#[test]
fn paranoic_entries_move_between_folders() { moves(VaultFormat::Paranoic); }

#[test]
fn cryptomator_entries_move_between_folders() { moves(VaultFormat::Cryptomator); }
