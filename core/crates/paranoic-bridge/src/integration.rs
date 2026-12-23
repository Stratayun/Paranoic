//! Bridge calls for the integration seams (batch 1): the Rust cores are
//! done; these expose them to the host. Rules: AGENTS.md.
use crate::*;
use features::vault_error;
use paranoic_formats::paranoic_vault::Spool;
use zeroize::Zeroizing;

/// E6.1: `strength` 0 weak, 1 fair, 2 strong; `hints`: 1 too short, 2 common
/// password, 3 repeats, 4 sequence, 5 one kind of character, 6 add a word.
#[derive(Clone)]
pub struct NativePasswordFeedback { pub strength: u8, pub hints: Vec<u8> }

impl NativeRuntime {
    // ------------------------------------------------------ E5.4 recovery key

    /// Forgotten password (R-8): the vault was opened with the recovery key
    /// (`vault_open_recovery`); the same key sets a new password.
    pub fn vault_reset_password(&self, handle: String, recovery: String, new_password: String) -> Result<()> {
        let (recovery, new) = (Zeroizing::new(recovery), Zeroizing::new(new_password));
        crate::types::require_new_password(&new)?;
        let key = paranoic_formats::paranoic_v1::parse_recovery_text(&recovery).map_err(|_| BridgeError::Invalid)?;
        let vault = self.vault(&handle)?;
        let spool = Self::spool_path()?;
        let result = vault.plan_reset_password_with_minimum(&self.core, &key, new.as_bytes(), Some(crate::features::kdf()),
            Spool { storage: self.app.as_ref(), path: &spool }, &mut || Ok(()))
            .map_err(vault_error).and_then(|plan| self.run(&plan));
        self.drop_spool(&spool);
        result
    }

    // ------------------------------------------------------------- E6.1 passwords

    pub fn password_feedback(&self, password: String) -> NativePasswordFeedback {
        use paranoic_crypto::{PasswordHint as H, PasswordStrength as S};
        let password = Zeroizing::new(password);
        let (strength, hints) = paranoic_crypto::password_feedback(&password);
        NativePasswordFeedback { strength: match strength { S::Weak => 0, S::Fair => 1, S::Strong => 2 },
            hints: hints.into_iter().map(|h| match h { H::TooShort => 1, H::Common => 2, H::Repeats => 3, H::Sequence => 4, H::OneKind => 5, H::AddWord => 6 }).collect() }
    }
    /// A random password of `words` × 3 characters (min 12) with all four kinds of characters.
    pub fn generate_passphrase(&self, words: u8) -> Result<String> {
        Ok(paranoic_crypto::generate_passphrase(words as usize, ' ').map_err(|_| BridgeError::Invalid)?.to_string())
    }
    /// Generates a high-entropy secret from OS CSPRNG:
    /// - `passphrase = true`: 7-word Diceware passphrase (1024-word list, 70 bits, `-`-separated)
    /// - `passphrase = false`: 20-character mixed-class password (~120 bits)
    pub fn generate_secret(&self, passphrase: bool) -> Result<String> {
        let secret = if passphrase {
            paranoic_crypto::generate_diceware_passphrase(7, '-')
        } else {
            paranoic_crypto::generate_password(20)
        }
        .map_err(|_| BridgeError::Unavailable)?;
        Ok(secret.to_string())
    }
}
