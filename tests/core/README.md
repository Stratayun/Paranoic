# Core tests

Rust tests for [`core/`](../../core/): one crate, `paranoic-tests`, outside the core workspace, so building the
core never compiles it. It depends on the core crates by path and pins the same versions (`Cargo.lock` is taken
from the core).

## Run

```bash
# Binaries some tests start (WebDAV server, confined document worker), built by the core workspace:
cd core && cargo build -p paranoic-server && cargo build -p paranoic-documents --features pdf --bin paranoic-pdf-worker
cd ../tests/core && cargo test
```

| Variable | Used by | Default |
|---|---|---|
| `PARANOIC_SERVER` | WebDAV and vault-on-server tests | `core/target/debug/paranoic-server` |
| `PARANOIC_PDF_WORKER` | confined worker tests | `core/target/debug/paranoic-pdf-worker` |
| `PARANOIC_SKIP_INTEROP` | text recognition (needs `apt-get install tesseract-ocr tesseract-ocr-rus`) and tests with other outside programs | runs; fails when they are missing. `1` skips |
| `PARANOIC_PDFIUM` | PDF fixture tests | skipped when unset |
| `PARANOIC_DOCUMENT_FIXTURES`, `PARANOIC_CRYPTOMATOR_FIXTURES`, `PARANOIC_CRYPTOMATOR_V7_FIXTURES` | interop with files made by other programs | skipped when unset |
| `PARANOIC_FUZZ_ITERS`, `PARANOIC_FUZZ_SEED` | `fuzz_*`: mutations per target, and the seed (a failing input is saved to the temp folder) | 2000, fixed seed |

Dependencies are built optimised (Argon2 is slow otherwise); the tests themselves keep debug assertions and
overflow checks.

## What is here

| File prefix | What it checks |
|---|---|
| `formats_*` | Paranoic Vault v1: create, open, recovery key, tamper, swap, truncate and rollback of the manifest; published format vectors; Cryptomator interop |
| `documents_*` | ZIP and 7z (bombs, lying sizes, hostile names, wrong passwords), confined worker containment, text, ebooks |
| `cloud_*` | WebDAV against the real `paranoic-server`: encrypted spool, readback before `MOVE`, conflicts, cancelled uploads |
| `transfer_*` | QR-paired LAN transfer: handshake, roles, integrity |
| `app_*` | The application layer the interface calls: place boundaries, no silent overwrite, trash, text versions, sealed recent files/labels/journal; Paranoic and Cryptomator vaults in a folder; Quick Lock; archives, extraction escapes, QR transfer between two apps |
| `fuzz_*` | Fuzzing on stable Rust with a deterministic mutator: vault header, entry header, manifest, file object, encrypt/damage/rename round trip, ZIP open and extraction, the transfer code and its QR frame. No panic, only genuine input accepted, nothing committed after a failure. A deep run: `PARANOIC_FUZZ_ITERS=40000 cargo test --test fuzz_formats` (about 2 minutes) |
| `trash*` | Trash: restore, crash recovery, removable drives, expiry |
| `regressions_*`, `attacks` | Behaviour that must not come back: leaks, rollback, tampered headers, hostile input |
| `bench` | Speed measurements, run by hand with `--ignored` |
| `*_windows` | Windows only |
