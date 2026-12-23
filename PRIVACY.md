# Privacy Policy / Политика конфиденциальности

**Paranoic File Manager** (`io.github.stratayun.paranoic`)  
Effective date / Дата вступления в силу: 2026-12-20

[English](#english) · [Русский](#русский)

---

## English

### 1. Summary
Paranoic File Manager is an open-source, offline-first encrypted file manager for Android.

- **We do not collect, transmit, sell, or share any personal data.**
- **No accounts, no ads, no analytics, no crash reporters, no third-party tracking SDKs.**
- **No developer servers.** Every encryption key, password, recovery key, and decrypted file stays strictly on your device.

### 2. Local-Only Processing
All core features run locally on your Android device:
- **Encryption & Vaults:** XChaCha20-Poly1305, AES-GCM, Argon2id, optional Android Keystore (StrongBox/TEE) binding, and biometric unlock (`CryptoObject`) are executed locally. Plaintext passwords and keys never leave the device.
- **Document & Media Viewers:** PDF rendering (`PDFium`), Office/archive parsing, image decoding, metadata stripping, and offline OCR (`Tesseract`) run strictly offline inside isolated local components.
- **Diagnostics:** Diagnostic reports are generated on-device only when you explicitly request them, omit file names, paths, keys, and passwords, and are never uploaded automatically.
- **History:** recent files and the place where you stopped in a book or a video are kept only on the device; you can turn them off and clear them in Settings. They are not remembered for files from encrypted folders.
- **System Backups Disabled:** Android cloud backup and device-to-device transfer are disabled (`allowBackup="false"`, `dataExtractionRules`) so private app data is never silently uploaded.

### 3. Permissions & Why They Are Requested
- **All Files Access (`MANAGE_EXTERNAL_STORAGE`) — Optional:** Used to browse, organize, copy, move, archive, clean duplicates, and encrypt/decrypt files across device storage and USB drives. You may decline this permission and use Android's **Selected Folders (SAF)** mode instead.
- **Camera (`CAMERA`) — Optional:** Used only when you open the document scanner, scan a QR code, or take a photo straight into an encrypted folder. The shot never reaches the gallery: the camera's temporary file stays in the app's private storage and is deleted right after it is read.
- **Default apps:** the “Open in Paranoic” screen asks Android which app opens each file format. The answer is only shown to you and is not stored or sent.
- **Biometrics (`USE_BIOMETRIC`) — Optional:** Used solely for local Android Keystore authentication to unlock the app or an encrypted folder. Biometric templates never leave Android's secure hardware.
- **Notifications (`POST_NOTIFICATIONS`) — Optional:** Used to show an ongoing indicator while an encrypted folder is open and provide a one-tap Quick Lock action.
- **Network (`INTERNET`):** Used **only** upon your explicit action:
  1. **Local loopback (`127.0.0.1`)** with a random per-session token for streaming decrypted media to the built-in player without writing plaintext to disk.
  2. **QR Transfer (`PNXF2`)** over your local Wi-Fi network directly between two devices you control.
  3. **Your own WebDAV / Nextcloud / NAS server** that you manually configure.

### 4. Children's Privacy
Paranoic does not collect data from anyone, including children under 13 (or the applicable age of digital consent in your region).

### 5. Open Source & Contact
The complete source code is publicly auditable at:  
https://github.com/Stratayun/Paranoic

Privacy questions: [stratayun.dev@gmail.com](mailto:stratayun.dev@gmail.com)  
Bugs and ideas: https://github.com/Stratayun/Paranoic/issues

---

## Русский

### 1. Кратко
Paranoic File Manager — файловый менеджер с открытым исходным кодом и локальным шифрованием для Android.

- **Мы не собираем, не передаём, не продаём и не раскрываем никакие персональные данные.**
- **Нет учётных записей, рекламы, аналитики, трекеров и автоматической отправки отчётов о сбоях.**
- **У приложения нет серверов разработчика.** Все пароли, ключи шифрования, ключи восстановления и расшифрованные файлы остаются исключительно на вашем устройстве.

### 2. Локальная обработка данных
Все основные функции работают полностью на вашем устройстве:
- **Шифрование и хранилища:** XChaCha20-Poly1305, AES-GCM, Argon2id, опциональная аппаратная привязка Android Keystore (StrongBox/TEE) и биометрия (`CryptoObject`) выполняются локально. Ключи и пароли не покидают телефон.
- **Просмотр документов, очистка метаданных и OCR:** рендер PDF (`PDFium`), разбор Office/архивов и офлайн-распознавание текста (`Tesseract`) работают без интернета в изолированных локальных компонентах.
- **Диагностика:** отчёт формируется только по вашему нажатию, не содержит паролей, ключей и имён файлов и никогда не отправляется автоматически.
- **История:** недавние файлы и место, где вы остановились в книге или видео, хранятся только на устройстве, их можно выключить и очистить в настройках. Для файлов из зашифрованных папок они не запоминаются.
- **Системные бэкапы отключены:** облачное резервное копирование Android и перенос между устройствами запрещены (`allowBackup="false"`, `dataExtractionRules`), чтобы приватные данные приложения не покидали устройство незаметно.

### 3. Разрешения и зачем они нужны
- **Доступ ко всем файлам (`MANAGE_EXTERNAL_STORAGE`) — по желанию:** нужен для просмотра, переноса, архивации, поиска дубликатов и шифрования файлов в памяти телефона и на USB-накопителях. Вы можете отказаться от него и работать в режиме **выбранных папок (SAF)**.
- **Камера (`CAMERA`) — по желанию:** используется только когда вы открываете сканер документов, сканируете QR-код или снимаете фото прямо в зашифрованную папку. Снимок не попадает в галерею: временный файл камеры лежит в закрытой памяти приложения и удаляется сразу после чтения.
- **Приложения по умолчанию:** экран «Открывать в Paranoic» спрашивает у Android, какое приложение открывает каждый формат. Ответ только показывается вам, не хранится и не отправляется.
- **Биометрия (`USE_BIOMETRIC`) — по желанию:** используется только для локальной разблокировки через Android Keystore. Биометрические данные никогда не покидают защищённую область Android.
- **Уведомления (`POST_NOTIFICATIONS`) — по желанию:** показывают напоминание об открытой зашифрованной папке и кнопку мгновенной блокировки (Quick Lock).
- **Сеть (`INTERNET`):** используется **только** по вашей прямой команде:
  1. **Локальный loopback (`127.0.0.1`)** со случайным токеном сессии для воспроизведения зашифрованного видео/аудио без сохранения открытых копий на диск.
  2. **QR-передача (`PNXF2`)** напрямую между двумя вашими устройствами в локальной Wi-Fi сети.
  3. **Ваш собственный сервер WebDAV / Nextcloud / NAS**, адрес которого вы указываете вручную.

### 4. Конфиденциальность детей
Paranoic не собирает персональные данные каких-либо пользователей, включая детей.

### 5. Открытый код и обратная связь
Исходный код открыт для независимого аудита:  
https://github.com/Stratayun/Paranoic

Вопросы по конфиденциальности: [stratayun.dev@gmail.com](mailto:stratayun.dev@gmail.com)  
Ошибки и идеи: https://github.com/Stratayun/Paranoic/issues
