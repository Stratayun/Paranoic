# Security Policy / Политика безопасности

[English](#english) · [Русский](#русский)

---

## English

### Supported Versions
Security fixes are applied to the `main` branch and published in the latest Android release builds (`Android 14+ / API 34+, arm64-v8a`).

### Reporting a Vulnerability
Please **do not** open a public GitHub issue for security vulnerabilities.

1. Use GitHub's **Private Vulnerability Reporting**:  
   https://github.com/Stratayun/Paranoic/security/advisories/new  
   No GitHub account? Write to [stratayun.dev@gmail.com](mailto:stratayun.dev@gmail.com) that you have found a vulnerability, without details; we will agree on a safe way to send them.
2. Include:
   - Affected component (`core/` Rust crate, Android/Kotlin layer, or Flutter UI) and the app version.
   - Minimal reproduction steps using **synthetic test data only**.
   - Expected vs. actual security property violated.
3. **Never include** real passwords, recovery keys, private files, or real personal paths.

### Cryptographic & Threat Model Scope
In scope:
- Confidentiality, integrity, or rollback bypass in Paranoic v1/v2 (`PRNVLT01` / `PRNFIL01`) or Cryptomator 7/8 handling.
- Plaintext leakage to disk, logs, system backups, or unauthenticated loopback endpoints.
- Bypass of Android Keystore / StrongBox / TEE binding, biometric handoff, App Lock, or `isolatedProcess` document sandboxing.
- Data loss, corruption, or silent fallback to permanent deletion in Trash v2, Backup, SAF, or Cleanup.
- Protocol / MITM flaws in `PNXF2` QR transfer or WebDAV TOFU TLS pinning.

---

## Русский

### Поддерживаемые версии
Исправления безопасности вносятся в ветку `main` и выходят в актуальных сборках для Android (`Android 14+ / API 34+, arm64-v8a`).

### Как сообщить об уязвимости
Пожалуйста, **не публикуйте** детали уязвимостей в открытых Issues.

1. Используйте приватную форму **GitHub Security Advisories**:  
   https://github.com/Stratayun/Paranoic/security/advisories/new  
   Нет аккаунта GitHub? Напишите на [stratayun.dev@gmail.com](mailto:stratayun.dev@gmail.com), что нашли уязвимость, без подробностей: договоримся, как передать их безопасно.
2. Укажите:
   - Компонент (`core/` Rust, слой Android/Kotlin или Flutter UI) и версию приложения.
   - Минимальные шаги воспроизведения на **тестовых (синтетических) файлах**.
   - Какая гарантия безопасности нарушена.
3. **Никогда не прикрепляйте** реальные пароли, ключи восстановления, личные файлы или приватные пути.
