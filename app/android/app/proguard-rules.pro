# Called only from the Rust core through JNI: R8 must keep the names and signatures.
-keep class io.github.stratayun.paranoic.platform.RustKeys { *; }
-keep class io.github.stratayun.paranoic.platform.DocumentWorkers { *; }
-keep class io.github.stratayun.paranoic.platform.AndroidMediaBridge { *; }
-keep class io.github.stratayun.paranoic.platform.SafBridge { *; }
-keep class com.googlecode.tesseract.android.** { *; }
