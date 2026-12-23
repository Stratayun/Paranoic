# native

Flutter plugin that builds the Rust core (`core/crates/paranoic-ffi`) into the app on Android, Windows and Linux,
using [cargokit](cargokit/README). Nothing here is app code.

Local change to cargokit: library file names use underscores (`paranoic_ffi`) where the package name has hyphens
(`artifacts_provider.dart`).
