<div align="center">

<img src="docs/assets/banner.png" alt="Paranoic File Manager — Your files. Your keys. Your decisions." width="100%" />

<br />

[![Download](https://img.shields.io/badge/Download-APK%20for%20Android%2014%2B-d6a866?style=for-the-badge&logo=android&logoColor=141210)](https://github.com/Stratayun/Paranoic/releases/latest)
[![License](https://img.shields.io/badge/License-AGPL--3.0--or--later-6366f1?style=for-the-badge)](LICENSE)
[![MIT](https://img.shields.io/badge/Encryption%20format-MIT-10b981?style=for-the-badge)](LICENSE-MIT)

**[Русский](README.ru.md)** · [What it is](#what-it-is) · [Features](#features) · [How it works](#how-it-works) · [Download](#download) · [Tests](#tests) · [Report a bug](#found-a-bug) · [Donate](#donate)

</div>

## What it is

**Paranoic** is a file manager for Android that encrypts your files on the phone itself. It does the everyday work — files, photos, documents, archives — and keeps what is private behind your own password.

It is for people who:

- keep documents, photos or notes on the phone that nobody else should open;
- put files on a USB drive or their own server and do not want to trust the place where they are stored;
- are tired of file managers with ads, accounts and trackers.

**What it promises**

- **Everything happens on the device.** Passwords and keys never leave it.
- **No accounts, ads, analytics or developer servers.** The network is used only on your command: to transfer files by QR code or to open your own server.
- **It says what will happen to a file.** If the Trash is unavailable, the app tells you instead of silently deleting for good.

## Screenshots

<table>
<tr>
<td align="center" width="33%"><img src="docs/media/en/phone-home.webp" alt="Home" /><br /><sub>Home</sub></td>
<td align="center" width="33%"><img src="docs/media/en/phone-files.webp" alt="Files" /><br /><sub>Files</sub></td>
<td align="center" width="33%"><img src="docs/media/en/phone-media.webp" alt="Media" /><br /><sub>Media</sub></td>
</tr>
<tr>
<td align="center" width="33%"><img src="docs/media/en/phone-security.webp" alt="Security" /><br /><sub>Security</sub></td>
<td align="center" width="33%"><img src="docs/media/phone-document.webp" alt="Word document" /><br /><sub>Word document</sub></td>
<td align="center" width="33%"><img src="docs/media/en/phone-theme.webp" alt="Themes" /><br /><sub>Themes</sub></td>
</tr>
</table>

<details>
<summary><b>On a PC</b> (Linux build; releases are for Android so far)</summary>
<br />
<img src="docs/media/en/pc-home.webp" alt="Home" width="100%" />
<table>
<tr>
<td align="center" width="50%"><img src="docs/media/en/pc-files.webp" alt="Files" /><br /><sub>Files</sub></td>
<td align="center" width="50%"><img src="docs/media/en/pc-media.webp" alt="Media" /><br /><sub>Media</sub></td>
</tr>
</table>
</details>

<sub>Screens of the real app, captured from the Linux build. All files on them are samples.</sub>

## Features

**Encryption**
- Encrypted folders on the phone, in the app's private storage, on a USB drive or on your own server
- Single files encrypted into `.paranoic`, with the real name hidden if you wish
- Password, or password with a key: a `.key` file or a printed QR card
- Recovery key, password change, and a full change of keys with re-encryption
- Optional binding to the phone's security chip (StrongBox / TEE) and fingerprint unlock for a chosen folder
- Generator of passwords and memorable word phrases
- Cryptomator vaults: opens formats 7 and 8, creates format 8
- Inside an open folder: search, moving, renaming, text editing, viewing archives, taking a photo straight into it past the gallery

**Files**
- Phone storage, USB drives and the app's private storage; tabs and two panes on a wide screen
- Works without access to all files, if you choose only the folders it may see
- Copying and moving survive a sudden stop: an operation is either finished or safely undone
- Search, favourites, numbering of several files at once, checksums
- ZIP and 7z: open, create, extract
- Trash on the same drive, kept for 7, 14 or 30 days; search for duplicates and large files
- Long work goes on in the background, with progress and a stop button
- Can be the default app for the formats you choose

**Documents**
- Reads PDF, DOCX, ODT, XLSX, ODS, EPUB, FB2, Markdown and text, and remembers where you stopped
- Creates DOCX, ODT and XLSX and edits the ones it created; notes in Markdown
- Scans paper to PDF and recognises text offline in English and Russian, so scans can be searched

**Media**
- Gallery, video and audio player
- Photo editing: crop, rotate, mirror, brightness, smaller size; video trimming without re-encoding
- Encrypted photos, video and audio open without a decrypted copy on the disk

**Hidden data in files**
- Removes location, camera data, author and other metadata from photos, video, PDF and Office files, or writes your own values into photos, PDF and Office files
- The result is a new file; the original is not touched

**Sharing, transfer, server**
- Direct transfer between two devices by QR code on a local network, with post-quantum protection
- Sharing to other apps through a temporary read-only link that expires in 15 minutes
- Files received from other apps or by QR are checked before saving: disguised types, dangerous names, archive bombs
- Your own WebDAV, Nextcloud, ownCloud or NAS over HTTPS, including a self-signed certificate that you confirm

**Protection of the app**
- App lock with a password and a fingerprint; growing pauses after wrong attempts
- One tap locks everything: from the app, the notification or the icon's menu; auto-lock by time or on leaving the app
- Screenshots are blocked by default, other apps' overlays are hidden, suspicious accessibility services are pointed out

**Backup and appearance**
- One encrypted file with the app's private storage, saved to the phone, a USB drive or your server
- Six themes, glass or solid surfaces, an animated storage gauge that can be made still
- English and Russian; layouts for phones, foldables and tablets

## How it works

1. **You create an encrypted folder** — on the phone, a USB drive or your server. The password goes through Argon2id, a function made slow and memory-hungry on purpose, so guessing passwords is expensive.
2. **Each file is encrypted separately** with XChaCha20-Poly1305 and its own key. Names and dates are hidden as well. A changed, cut or swapped file is detected and not opened.
3. **You open the folder, and the app decrypts on the fly.** Viewers get data from memory. Closing the folder or locking the app wipes the keys.
4. **Untrusted files are opened in isolation.** PDF, Office documents and archives are parsed in a separate Android process that has no permissions.

The core is written in Rust with `unsafe` code forbidden in its cryptography and formats, the interface in Flutter. The file format and the algorithms are described openly: [folder format](core/docs/format/paranoic-v1.md) · [cryptography overview](docs/CRYPTOGRAPHY.md).

### What it does not protect from

- **A forgotten password.** Without the password and the recovery key nobody can open the folder, including the developer.
- **An infected or rooted phone** while a folder is open: a system under someone else's control sees what you see.
- **Copies you made outside** — exported, shared or opened in another app.

## Download

**[Latest release](https://github.com/Stratayun/Paranoic/releases/latest)** — Android 14 or newer, `arm64-v8a`.

A SHA-256 checksum is attached to each release. The APK is signed with one permanent key; its certificate fingerprint (SHA-256):

```
b80cb732d9f92d0f7471fa0f84fc51e7809f844decc6bb60dc90e810905f4a87
```

Uninstalling the app erases its private storage. Make a backup first; encrypted folders outside the app stay where they are.

<details>
<summary><b>Build from source</b></summary>
<br />

Needs Flutter, Rust, the Android SDK and NDK, and `cargo-ndk`; the exact versions and steps are in the [build workflow](.github/workflows/app-android.yml).

```bash
cd app && flutter build apk --release --target-platform android-arm64
```
</details>

## Tests

The tests live in [`tests/`](tests/), apart from the app code: about 280 for the Rust core and 190 for the interface. They check, among other things:

- damaged, cut, swapped and rolled-back encrypted files are refused;
- no decrypted data is left on the disk;
- files survive a sudden stop of the app and a full disk;
- hostile archives and documents (bombs, false sizes, paths outside the folder) do no harm;
- file parsers get randomly damaged input (fuzzing).

## Found a bug?

- **An ordinary bug or an idea** — [open an issue](https://github.com/Stratayun/Paranoic/issues/new/choose). The report from Settings → Diagnostics helps; it contains no file names, passwords or keys.
- **A vulnerability** — please report it [privately](https://github.com/Stratayun/Paranoic/security/advisories/new), not in a public issue. Details: [SECURITY.md](SECURITY.md).

## Contact

Collaboration, development and general questions: [stratayun.dev@gmail.com](mailto:stratayun.dev@gmail.com)

Please never send passwords, recovery keys or private files.

## Donate

Paranoic is free and has no ads. If it is useful to you, you can support its development:

| Network | Address |
|---|---|
| **Ethereum (ERC-20)** | `0x669dd60c8D6E45515600e5638563A2b6bBC7F998` |
| **BNB Smart Chain (BEP-20)** | `0x669dd60c8D6E45515600e5638563A2b6bBC7F998` |
| **TRON (TRC-20)** | `THXA8gRMFzzfosxnnbLtvGJC6FFX75XJpU` |

Check the network before sending. Trust only the addresses published in this repository.

## License

© 2026 Stratayun

- **The app** — [GNU AGPL v3.0 or later](LICENSE).
- **The Paranoic encryption format** — [MIT](LICENSE-MIT), so that any program, open or closed, may read and write it. This covers the [specification](core/docs/format/paranoic-v1.md) with its test vectors, the [overview](docs/CRYPTOGRAPHY.md), and the code that implements the format; the exact list is in [LICENSING.md](LICENSING.md).

[Third-party licenses](app/assets/THIRD_PARTY_LICENSES.txt) · [Privacy policy](PRIVACY.md)
