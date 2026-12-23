# App

The Flutter interface and the native layer of each system, on top of the Rust core.

| Path | What is inside |
|---|---|
| `lib/core/` | The core as the screens see it, and the models they show |
| `lib/services/` | Start-up, locking, media streaming, thumbnails |
| `lib/platform/` | What depends on the system, behind one interface |
| `lib/design/` | Themes, glass, typography, controls and icons |
| `lib/features/` | Home, Files, Media, Security, Settings, viewers and tools |
| `lib/shell/` | Navigation and layout |
| `lib/l10n/` | Texts in English and Russian |
| `native/` | Builds the Rust core into the app |
| `android/`, `linux/`, `windows/` | The native projects |

Tests are in [`tests/app`](../tests/app/).
