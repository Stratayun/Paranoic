plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "io.github.stratayun.paranoic"
    compileSdk = flutter.compileSdkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // The same ID and signing key as v3: Keystore keys and data carry over on update.
        applicationId = "io.github.stratayun.paranoic"
        // Android 14 and newer only.
        minSdk = 34
        targetSdk = flutter.targetSdkVersion
        // Above every earlier build (minutes since 2026-01-01), rising with each build.
        versionCode = providers.environmentVariable("PARANOIC_VERSION_CODE").orNull?.toIntOrNull()
            ?: (((System.currentTimeMillis() / 60_000) - 29_453_760L).toInt())
        versionName = flutter.versionName
    }

    // One project key for every APK, so each build installs over the last and Keystore data survives.
    // The key never enters the repository: CI decodes it from GitHub secrets; local builds point
    // PARANOIC_KEYSTORE at the owner's copy. Without it: Flutter's one-off debug key.
    val keystore = providers.environmentVariable("PARANOIC_KEYSTORE").orNull?.takeIf { it.isNotBlank() && file(it).isFile }
    if (keystore != null) {
        val password = providers.environmentVariable("PARANOIC_KEYSTORE_PASSWORD").get()
        val project = signingConfigs.create("paranoic") {
            storeFile = file(keystore); storeType = "PKCS12"; storePassword = password
            keyAlias = providers.environmentVariable("PARANOIC_KEY_ALIAS").getOrElse("paranoic"); keyPassword = password
        }
        buildTypes.getByName("debug").signingConfig = project
        buildTypes.getByName("release").signingConfig = project
        // Builds handed to people are not debuggable (no `adb run-as` into private data).
        buildTypes.getByName("debug").isDebuggable = false
    }

    // Kotlin classes the Rust core calls through JNI survive shrinking.
    buildTypes.getByName("release").proguardFiles("proguard-rules.pro")

    // The Rust core and the document worker are installed to nativeLibraryDir (the worker must be executable there).
    packaging { jniLibs { useLegacyPackaging = true } }
}

// The app is released for arm64 only. Libraries that come with dependencies bring other processors along: 18 MB that
// no phone could use. Debug builds keep them for the emulator.
androidComponents {
    onVariants(selector().withBuildType("release")) { variant ->
        variant.packaging.jniLibs.excludes.addAll("lib/armeabi-v7a/**", "lib/x86/**", "lib/x86_64/**")
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    // Offline OCR (Apache-2.0, Tesseract 5.5.1, 16 KB page-size support, zero telemetry).
    // Pinned by immutable Git commit hash of tag 4.9.0 (15c534717b1cb58261b58d4e4c1200c7f81f668c).
    implementation("cz.adaptech.tesseract4android:tesseract4android:15c534717b")
}

