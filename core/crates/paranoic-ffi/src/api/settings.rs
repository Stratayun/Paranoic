//! Interface preferences stored on the device (no secrets).

use super::app::app;
use super::model::Result;

/// All settings as one JSON object.
pub fn settings() -> Result<String> { Ok(app()?.settings()?) }

pub fn set_setting(key: String, json_value: String) -> Result<()> { Ok(app()?.set_setting(key, json_value)?) }
