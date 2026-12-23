//! Own server: custom self-signed TLS certificate TOFU probing, strict SHA-256 pinning,
//! hard MitM block on certificate rotation, password persistence choice ("remember" vs "ask every time"),
//! no automatic network connections at startup, and Quick Lock disconnect of ephemeral sessions.

use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::time::{Duration, Instant};

use paranoic_app::{App, AppError, Conflict, JobPhase, PlatformKeys, Spot, StartConfig, TransferMode};
use paranoic_tests::{core_binary, leaks, Temp, TestApp, SERVER_TOKEN};

struct TlsServer {
    child: Child,
    port: u16,
    root: PathBuf,
    _temp: Temp,
}

impl TlsServer {
    fn start(port: Option<u16>, cert_pem: &Path, key_pem: &Path) -> Self {
        let temp = Temp::new("tls-server");
        let root = temp.0.join("served");
        std::fs::create_dir_all(&root).unwrap();
        let port = port.unwrap_or_else(|| {
            std::net::TcpListener::bind("127.0.0.1:0").unwrap().local_addr().unwrap().port()
        });
        let config = temp.0.join("config.json");
        std::fs::write(
            &config,
            serde_json::json!({
                "root": root,
                "listen": format!("127.0.0.1:{port}"),
                "username": "me",
                "secure_root": true,
                "token_blake3": blake3::hash(SERVER_TOKEN.as_bytes()).to_hex().to_string(),
                "read_only": false,
                "tls_cert": cert_pem,
                "tls_key": key_pem,
            })
            .to_string(),
        )
        .unwrap();
        let child = Command::new(core_binary("PARANOIC_SERVER", "paranoic-server"))
            .arg("run")
            .arg(&config)
            .stderr(Stdio::null())
            .spawn()
            .expect("paranoic-server not built (cargo build -p paranoic-server in core/)");
        let until = Instant::now() + Duration::from_secs(10);
        while std::net::TcpStream::connect(("127.0.0.1", port)).is_err() {
            assert!(Instant::now() < until, "TLS server did not start on port {port}");
            std::thread::sleep(Duration::from_millis(50));
        }
        Self { child, port, root, _temp: temp }
    }

    fn url(&self) -> String {
        format!("https://127.0.0.1:{}/", self.port)
    }

    fn stop(mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

impl Drop for TlsServer {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

fn generate_self_signed_cert(dir: &Path, name: &str) -> (PathBuf, PathBuf) {
    let cert = dir.join(format!("{name}.crt"));
    let key = dir.join(format!("{name}.key"));
    let status = Command::new("openssl")
        .args([
            "req", "-x509", "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:prime256v1",
            "-nodes", "-days", "2",
            "-subj", &format!("/CN={name}.paranoic.local"),
            "-addext", "subjectAltName=IP:127.0.0.1",
            "-keyout", key.to_str().unwrap(),
            "-out", cert.to_str().unwrap(),
        ])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .expect("openssl required for TLS certificate test");
    assert!(status.success(), "openssl failed to generate self-signed cert");
    (cert, key)
}

#[test]
fn self_signed_cert_tofu_pinning_and_mitm_block_on_rotation() {
    let cert_dir = Temp::new("certs");
    let (cert_a, key_a) = generate_self_signed_cert(&cert_dir.0, "home-a");
    let (cert_b, key_b) = generate_self_signed_cert(&cert_dir.0, "home-b");

    let server_a = TlsServer::start(None, &cert_a, &key_a);
    let port = server_a.port;
    let url = server_a.url();

    let t = TestApp::new();

    // 1. Standard CA verification MUST refuse the untrusted self-signed certificate.
    let unpinned = t.app.attach_webdav(url.clone(), "me".into(), SERVER_TOKEN.as_bytes().to_vec());
    assert!(unpinned.is_err(), "untrusted self-signed certificate was accepted without pinning");

    // 2. TLS-only probe reports untrusted_by_ca=false and returns a valid 64-hex + colon SHA-256 fingerprint.
    let probe_a = t.app.probe_server_cert(url.clone()).unwrap();
    assert!(!probe_a.trusted_by_ca);
    assert_eq!(probe_a.host, "127.0.0.1");
    assert_eq!(probe_a.port, port);
    assert_eq!(probe_a.sha256_hex.len(), 64);
    assert_eq!(probe_a.sha256_colon.split(':').count(), 32);

    // 3. Pinning the probed fingerprint allows connecting, uploading, listing, and deleting.
    let place = t.app.attach_webdav_with_options(
        url.clone(),
        "me".into(),
        SERVER_TOKEN.as_bytes().to_vec(),
        true,
        Some(probe_a.sha256_hex.clone()),
    ).unwrap();
    let saved = t.app.saved_servers().unwrap();
    assert_eq!(saved.len(), 1);
    assert!(saved[0].connected);
    assert!(saved[0].remember_password);
    assert_eq!(saved[0].pinned_cert.as_deref(), Some(probe_a.sha256_colon.as_str()));

    t.put("hello.txt", b"hello over pinned TLS");
    let remote = |p: &str| Spot { place_id: place.id.clone(), path: p.into() };
    let job = t.finish(
        t.app.transfer(t.at("hello.txt"), remote(""), "hello.txt".into(), TransferMode::Copy, Conflict::Refuse, App::new_request_id()).unwrap(),
    );
    assert_eq!(job.phase, JobPhase::Done);
    assert_eq!(std::fs::read(server_a.root.join("hello.txt")).unwrap(), b"hello over pinned TLS");

    // Delete on server succeeds (paranoic-server advertises X-Paranoic-Trash: 1).
    let del = t.finish(t.app.delete(remote("hello.txt"), false, App::new_request_id()).unwrap());
    assert_eq!(del.phase, JobPhase::Done);
    assert!(!server_a.root.join("hello.txt").exists());

    // 4. Disconnect server, swap certificate on the same port (simulating MitM / unannounced rotation).
    t.app.disconnect_server(place.id.clone()).unwrap();
    assert!(!t.app.saved_servers().unwrap()[0].connected);
    server_a.stop();

    let _server_b = TlsServer::start(Some(port), &cert_b, &key_b);
    let probe_b = t.app.probe_server_cert(url).unwrap();
    assert_ne!(probe_a.sha256_hex, probe_b.sha256_hex);

    // 5. Reconnecting with the old pin MUST hard-block with AppError::CertMismatch!
    let err = t.app.connect_server(place.id.clone(), None).unwrap_err();
    assert_eq!(err, AppError::CertMismatch, "changed server certificate was not blocked as CertMismatch");
    assert!(!t.app.saved_servers().unwrap()[0].connected);
}

#[test]
fn ask_every_time_password_never_persists_disconnects_on_quick_lock_and_no_auto_connect_on_start() {
    let cert_dir = Temp::new("certs-ephemeral");
    let (cert, key) = generate_self_signed_cert(&cert_dir.0, "home-ephemeral");
    let server = TlsServer::start(None, &cert, &key);
    let url = server.url();

    let t = TestApp::new();
    let probe = t.app.probe_server_cert(url.clone()).unwrap();

    // 1. Connect with remember_password = false ("ask every time").
    let ephemeral = t.app.attach_webdav_with_options(
        url.clone(),
        "me".into(),
        SERVER_TOKEN.as_bytes().to_vec(),
        false,
        Some(probe.sha256_hex.clone()),
    ).unwrap();

    // Token MUST NOT appear anywhere in state_dir on disk, and saved_servers reports remember_password = false.
    assert_eq!(leaks(&t.state_dir, SERVER_TOKEN.as_bytes()), None, "ask-every-time password leaked to disk");
    let places_json = std::fs::read_to_string(t.state_dir.join("places.json")).unwrap();
    assert!(!places_json.contains("\"token\""), "places.json stored a token field for ask-every-time server: {places_json}");
    let list = t.app.saved_servers().unwrap();
    assert_eq!(list.len(), 1);
    assert!(list[0].connected);
    assert!(!list[0].remember_password);

    // 2. Quick Lock disconnects the ask-every-time server and drops its RAM session.
    t.app.lock_all();
    let list_after_lock = t.app.saved_servers().unwrap();
    assert!(!list_after_lock[0].connected, "ask-every-time server stayed connected after Quick Lock");
    assert!(!t.app.places().unwrap().iter().any(|p| p.id == ephemeral.id));

    // 3. Connecting without a password returns PasswordRequired; supplying the password connects again.
    let need_pw = t.app.connect_server(ephemeral.id.clone(), None).unwrap_err();
    assert_eq!(need_pw, AppError::PasswordRequired);
    let reconnected = t.app.connect_server(ephemeral.id.clone(), Some(SERVER_TOKEN.as_bytes().to_vec())).unwrap();
    assert_eq!(reconnected.id, ephemeral.id);
    assert!(t.app.saved_servers().unwrap()[0].connected);

    // Also save a second server with remember_password = true.
    let remembered = t.app.attach_webdav_with_options(
        url,
        "me".into(),
        SERVER_TOKEN.as_bytes().to_vec(),
        true,
        Some(probe.sha256_hex),
    ).unwrap();
    assert_eq!(t.app.saved_servers().unwrap().len(), 2);

    // 4. Restart a fresh App on the same state_dir: NOTHING connects automatically at startup!
    let state_root = t.state_dir.to_string_lossy().into_owned();
    let workspace_root = t.workspace_dir.to_string_lossy().into_owned();
    drop(t.app);

    let restarted = App::start_with(
        StartConfig { state_root, workspace_root, pdfium_library: String::new(), pdf_worker: String::new() },
        PlatformKeys { sealer: Some(paranoic_tests::TestSealer::new(0x42)), ..Default::default() },
    ).unwrap();
    std::thread::sleep(Duration::from_millis(250));

    let after_start = restarted.saved_servers().unwrap();
    assert_eq!(after_start.len(), 2);
    assert!(after_start.iter().all(|s| !s.connected), "saved server connected automatically at startup: {after_start:?}");

    // 5. Explicit user action connects the remembered server without re-asking for the password.
    let on_demand = restarted.connect_server(remembered.id.clone(), None).unwrap();
    assert_eq!(on_demand.id, remembered.id);
    assert!(restarted.saved_servers().unwrap().iter().find(|s| s.id == remembered.id).unwrap().connected);
    assert!(!restarted.saved_servers().unwrap().iter().find(|s| s.id == ephemeral.id).unwrap().connected);
}

#[test]
fn ephemeral_webdav_revokes_automatically_after_active_job_without_second_quick_lock() {
    let cert_dir = Temp::new("certs-revoke-active");
    let (cert, key) = generate_self_signed_cert(&cert_dir.0, "home-revoke");
    let server = TlsServer::start(None, &cert, &key);
    let url = server.url();

    let t = TestApp::new();
    let probe = t.app.probe_server_cert(url.clone()).unwrap();
    let ephemeral = t.app.attach_webdav_with_options(
        url,
        "me".into(),
        SERVER_TOKEN.as_bytes().to_vec(),
        false,
        Some(probe.sha256_hex),
    ).unwrap();

    // Create a 16 MiB file so the upload job is genuinely in-flight when Quick Lock fires.
    let payload = vec![0x5Au8; 16 << 20];
    t.put("large.bin", &payload);
    let remote = |p: &str| Spot { place_id: ephemeral.id.clone(), path: p.into() };

    let sub = t.app.subscribe();
    let upload = t.app.transfer(
        t.at("large.bin"),
        remote(""),
        "large.bin".into(),
        TransferMode::Copy,
        Conflict::Refuse,
        App::new_request_id(),
    ).unwrap();

    // Fire Quick Lock ONCE while the job is queued/running!
    t.app.lock_all();

    // Immediately after Quick Lock, new operations on the ephemeral server MUST be refused.
    assert!(t.app.list(remote("")).is_err(), "revoking ephemeral server still allowed list()");
    assert!(
        t.app.transfer(
            t.at("large.bin"),
            remote(""),
            "second.bin".into(),
            TransferMode::Copy,
            Conflict::Refuse,
            App::new_request_id(),
        ).is_err(),
        "revoking ephemeral server still accepted new jobs"
    );

    // Wait for the in-flight job to terminate — WITHOUT calling lock_all() a second time!
    let _ = t.finish(upload);

    // The ephemeral session MUST automatically finish Revoking -> Closed and disappear from places().
    let deadline = Instant::now() + Duration::from_secs(5);
    loop {
        let connected = t.app.saved_servers().unwrap()[0].connected;
        let in_places = t.app.places().unwrap().iter().any(|p| p.id == ephemeral.id);
        if !connected && !in_places {
            break;
        }
        assert!(Instant::now() < deadline, "ephemeral server stayed connected after active job ended");
        std::thread::sleep(Duration::from_millis(25));
    }

    // Also verify PlacesChanged was emitted so UI refreshes automatically.
    let mut saw_places_changed = false;
    while let Some(ev) = sub.next_timeout(Duration::from_millis(50)) {
        if matches!(ev, paranoic_app::AppEvent::PlacesChanged) {
            saw_places_changed = true;
            break;
        }
    }
    assert!(saw_places_changed, "PlacesChanged event was not emitted on ephemeral revocation");
}

#[test]
fn concurrent_tls_pin_mismatch_classification_has_no_shared_state_race() {
    let cert_dir = Temp::new("certs-concurrent-pin");
    let (cert_a, key_a) = generate_self_signed_cert(&cert_dir.0, "pin-a");
    let (cert_b, key_b) = generate_self_signed_cert(&cert_dir.0, "pin-b");

    let server_a = TlsServer::start(None, &cert_a, &key_a);
    let port = server_a.port;
    let url = server_a.url();

    let t = TestApp::new();
    let probe_a = t.app.probe_server_cert(url.clone()).unwrap();
    let place = t.app.attach_webdav_with_options(
        url,
        "me".into(),
        SERVER_TOKEN.as_bytes().to_vec(),
        true,
        Some(probe_a.sha256_hex),
    ).unwrap();
    t.app.disconnect_server(place.id.clone()).unwrap();
    server_a.stop();

    let _server_b = TlsServer::start(Some(port), &cert_b, &key_b);
    let app = std::sync::Arc::clone(&t.app);
    let results: Vec<Result<_, AppError>> = std::thread::scope(|s| {
        let handles: Vec<_> = (0..6)
            .map(|_| {
                let app = std::sync::Arc::clone(&app);
                let id = place.id.clone();
                s.spawn(move || app.connect_server(id, None))
            })
            .collect();
        handles.into_iter().map(|h| h.join().unwrap()).collect()
    });
    for res in results {
        assert_eq!(res.unwrap_err(), AppError::CertMismatch);
    }
}
