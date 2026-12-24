# Core (Rust)

The engine behind the app, with no interface code. Each crate is one block with one responsibility.

| Crate | Responsibility |
| --- | --- |
| `paranoic-core` | Platform-independent, durable file operations: storage grants, the operation journal and recovery. |
| `paranoic-local` | Capability-confined access to the local file system. |
| `paranoic-windows` | Small, reviewed Win32 calls (ACLs, file ids, process confinement); platform-specific Windows integration. |
| `paranoic-crypto` | Authenticated envelopes, bounded streaming and password-wrapped keys. |
| `paranoic-formats` | Cryptomator vaults (7 and 8) and the native Paranoic vault format. |
| `paranoic-documents` | Bounded document and archive services, with the isolated worker (PDF, Office, pictures, text recognition); ZIP and 7z. |
| `paranoic-tesseract` | Small binding to the Tesseract library; used only by the isolated worker. |
| `paranoic-cloud` | Remote storage over WebDAV. |
| `paranoic-server` | Paranoic's own small WebDAV server for a folder you control. |
| `paranoic-transfer` | Files between your own devices on the local network, paired by a QR code. |
| `paranoic-bridge` | The application facade the interface calls: sessions, files, vaults, documents and transfer. |
| `paranoic-app` | Application services and orchestration. |
| `paranoic-ffi` | Shared Flutter/Rust FFI boundary. |
| `paranoic-host-android` | Android platform keys and worker integration. |
| `paranoic-host-desktop` | Desktop platform keys and worker integration. |

```sh
cargo build --workspace
```

The native vault format: [`docs/format/`](docs/format/) (specification and reference vectors). Tests of the core live in [`/tests/core/`](../tests/core/), never in this folder.
