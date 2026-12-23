//! How errors of the crypto layer reach the interface.
use crate::BridgeError;
use paranoic_crypto::CryptoError;

/// Errors of reading an already unlocked vault: a failed authentication there means damaged or
/// tampered data, not a wrong password. Everything else as [crypto_error].
pub(crate) fn content_error(error: CryptoError) -> BridgeError {
    match error {
        CryptoError::Authentication => { crate::diagnostics::note("Crypto", "content authentication failed"); BridgeError::Damaged }
        other => crypto_error(other),
    }
}

pub(crate) fn crypto_error(error: CryptoError) -> BridgeError {
    crate::diagnostics::note("Crypto", &format!("{error:?}"));
    match error {
        CryptoError::Authentication => BridgeError::WrongPassword,
        CryptoError::LimitExceeded => BridgeError::Limit,
        CryptoError::InvalidInput => BridgeError::Invalid,
        CryptoError::AlreadyExists => BridgeError::Conflict,
        CryptoError::Unsupported => BridgeError::Unsupported,
        CryptoError::Busy => BridgeError::Busy,
        CryptoError::RateLimited { retry_after_ms } => BridgeError::RateLimited { retry_after_ms },
        CryptoError::Locked => BridgeError::Locked,
        CryptoError::Cancelled => BridgeError::Cancelled,
        CryptoError::PublicationUncertain | CryptoError::CleanupFailed => BridgeError::Attention,
        _ => BridgeError::Unavailable,
    }
}
