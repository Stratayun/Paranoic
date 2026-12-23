//! The bridge between the Flutter interface and the Rust core (flutter_rust_bridge v2).
//! Only thin wrappers over `paranoic-app` live here; `frb_generated.rs` is generated, never edited.

pub mod api;
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod frb_generated;
