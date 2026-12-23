# Archive, Document & Media Dependencies

7z: `sevenz-rust2` 0.7.0, Apache-2.0; upstream
https://github.com/hasenbanck/sevenz-rust2/tree/v0.7.0 . Compatible with this
workspace's Rust 1.89 baseline. Preserve its Apache-2.0 license and transitive
notices in distributed packages.

RAR: not supported (removed 2026-11-12); no UnRAR code is linked or distributed.

Office viewers (DOCX/XLSX/ODS): `quick-xml` 0.41.0 (MIT); custom streaming
parsers, no `calamine` (whose `Range` allocation follows sheet dimensions and is
unsuitable for hostile input). ZIP containers are read via `zip` 9.0.5 (MIT).

Media: `image` 0.25.9 (`MIT OR Apache-2.0`) with `png`, `jpeg` (`zune-jpeg`,
`MIT OR Apache-2.0 OR Zlib`), `gif`, `webp` (`image-webp`), and `bmp` only;
no C/C++ image decoders in the Rust core.

PDF & OCR (Android APK):
- PDFium (`libpdfium.so`, BSD-3-Clause) via `pdfium-binaries`, executed only
  inside Android `isolatedProcess`.
- Tesseract4Android (`cz.adaptech.tesseract4android:tesseract4android:15c534717b`,
  Apache-2.0), wrapping Tesseract OCR 5.5.1 (Apache-2.0), Leptonica (BSD-2-Clause),
  and `tessdata_fast` (`rus.traineddata`, `eng.traineddata`, Apache-2.0).

Full in-app third-party notices for all bundled native libraries, fonts (Inter,
SIL OFL 1.1), and all 388 Rust crates are shipped in
[`app/assets/THIRD_PARTY_LICENSES.txt`](../../../app/assets/THIRD_PARTY_LICENSES.txt)
and displayed in Settings → About → Third-party licenses.
