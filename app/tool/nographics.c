/* Stands in for the system's libjnigraphics.so in the process that recognises text.
 *
 * Tesseract's Android build is linked against it to read Java bitmaps. The worker has no Java and gives plain pixels,
 * so these are never called. The system's own library cannot be used there: it brings libhwui, which looks for its
 * libjpeg and finds the one that came with Tesseract, and the loading fails (seen on Android 14 and 16).
 * Built with the soname libjnigraphics.so and loaded first, so the loader does not look for the system's one. */
int AndroidBitmap_getInfo(void *env, void *bitmap, void *info);
int AndroidBitmap_lockPixels(void *env, void *bitmap, void **pixels);
int AndroidBitmap_unlockPixels(void *env, void *bitmap);

enum { FAILED = -1 };
int AndroidBitmap_getInfo(void *env, void *bitmap, void *info) { (void)env; (void)bitmap; (void)info; return FAILED; }
int AndroidBitmap_lockPixels(void *env, void *bitmap, void **pixels) { (void)env; (void)bitmap; (void)pixels; return FAILED; }
int AndroidBitmap_unlockPixels(void *env, void *bitmap) { (void)env; (void)bitmap; return FAILED; }
