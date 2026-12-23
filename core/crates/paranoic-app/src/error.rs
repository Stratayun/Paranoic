use paranoic_bridge::BridgeError;

/// Stable error codes for the interface: no paths, no OS text.
#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
pub enum AppError {
    #[error("denied")] Denied,
    #[error("unsupported")] Unsupported,
    #[error("invalid")] Invalid,
    #[error("conflict")] Conflict,
    #[error("limit")] Limit,
    #[error("not enough storage space")] NoSpace,
    #[error("changed")] Changed,
    #[error("attention")] Attention,
    #[error("busy")] Busy,
    #[error("cancelled")] Cancelled,
    #[error("unavailable")] Unavailable,
    #[error("not started")] NotStarted,
    #[error("wrong password")] WrongPassword,
    #[error("password too weak")] WeakPassword,
    /// Too many wrong passwords: wait, see `retry_after_ms` in the status.
    #[error("rate limited")] RateLimited,
    #[error("erased after too many wrong passwords")] Wiped,
    #[error("not set up")] NotSetUp,
    #[error("locked")] Locked,
    #[error("device key unavailable")] DeviceKey,
    #[error("damaged")] Damaged,
    #[error("password required")] PasswordRequired,
    #[error("password opens the source vault")] ReusedPassword,
    #[error("server certificate changed")] CertMismatch,
}

pub type Result<T> = std::result::Result<T, AppError>;

impl From<BridgeError> for AppError {
    fn from(error: BridgeError) -> Self {
        match error {
            BridgeError::Denied => Self::Denied,
            BridgeError::Unsupported => Self::Unsupported,
            BridgeError::Invalid => Self::Invalid,
            BridgeError::Conflict => Self::Conflict,
            BridgeError::Limit => Self::Limit,
            BridgeError::NoSpace => Self::NoSpace,
            BridgeError::Changed => Self::Changed,
            BridgeError::Attention => Self::Attention,
            BridgeError::Busy => Self::Busy,
            BridgeError::Cancelled => Self::Cancelled,
            BridgeError::WrongPassword => Self::WrongPassword,
            BridgeError::WeakPassword | BridgeError::WeakPasswordKdf => Self::WeakPassword,
            BridgeError::RateLimited { .. } => Self::RateLimited,
            BridgeError::Wiped => Self::Wiped,
            BridgeError::NotSetUp => Self::NotSetUp,
            BridgeError::Locked => Self::Locked,
            BridgeError::DeviceKey => Self::DeviceKey,
            BridgeError::Damaged => Self::Damaged,
            BridgeError::PasswordRequired => Self::PasswordRequired,
            BridgeError::ReusedPassword => Self::ReusedPassword,
            BridgeError::CertMismatch => Self::CertMismatch,
            _ => Self::Unavailable,
        }
    }
}
