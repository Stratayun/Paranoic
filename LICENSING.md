# Licensing

© 2026 Stratayun

**The app** is under the [GNU AGPL v3.0 or later](LICENSE).

**The Paranoic encryption format** is under the [MIT license](LICENSE-MIT), so any program may read and write it:

| Path | What it is |
|---|---|
| [`core/docs/format/`](core/docs/format/) | Format specification and test vectors |
| [`docs/CRYPTOGRAPHY.md`](docs/CRYPTOGRAPHY.md) | Cryptography overview |
| [`core/crates/paranoic-crypto/`](core/crates/paranoic-crypto/) | Primitives, streaming, password rules |
| [`paranoic_v1.rs`](core/crates/paranoic-formats/src/paranoic_v1.rs) | Encrypted folders |
| [`paranoic_manifest.rs`](core/crates/paranoic-formats/src/paranoic_manifest.rs) | Version manifest |
| [`paranoic_file.rs`](core/crates/paranoic-formats/src/paranoic_file.rs) | Single encrypted files |
| [`paranoic_key.rs`](core/crates/paranoic-formats/src/paranoic_key.rs) | Key files and cards |

These source files are marked `SPDX-License-Identifier: MIT`. Everything else is AGPL, including `paranoic-windows`, a
small helper that `paranoic-crypto` uses on Windows only.

Bundled third-party components keep their own licenses: [list](app/assets/THIRD_PARTY_LICENSES.txt).
