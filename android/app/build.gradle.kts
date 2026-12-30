plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Distribution credentials are supplied only to the release build process.
// A partial configuration must never silently fall back to the debug key.
val signingEnvironment = listOf(
    "DONTFORGET_ANDROID_KEYSTORE_PATH",
    "DONTFORGET_ANDROID_STORE_PASSWORD",
    "DONTFORGET_ANDROID_KEY_ALIAS",
    "DONTFORGET_ANDROID_KEY_PASSWORD",
).associateWith { System.getenv(it).orEmpty() }
val hasDistributionSigning = signingEnvironment.values.all { it.isNotBlank() }
if ((signingEnvironment.values.any { it.isNotEmpty() } ||
        System.getenv("DONTFORGET_REQUIRE_RELEASE_SIGNING") == "1") &&
    !hasDistributionSigning) {
    throw GradleException("Complete Android distribution signing configuration is required")
}

// The opt-in standalone APK must filter dependency AARs as well as Flutter's engine.
// Keep this per invocation so the universal APK and AAB retain all supported ABIs.
val distributionAbi = providers.gradleProperty("dontforget.androidAbi").orNull
if (distributionAbi != null && distributionAbi != "arm64-v8a") {
    throw GradleException("Unsupported standalone distribution ABI")
}

android {
    namespace = "com.yarnway.dontforget"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.yarnway.dontforget"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // Keep only Android resources matching the app's supported locales (en/zh/ja).
        resourceConfigurations += listOf("en", "zh", "zh-rCN", "zh-rTW", "ja")
        if (distributionAbi != null) {
            ndk { abiFilters.add(distributionAbi) }
        }
    }

    signingConfigs {
        if (hasDistributionSigning) {
            create("distribution") {
                storeFile = file(signingEnvironment.getValue("DONTFORGET_ANDROID_KEYSTORE_PATH"))
                storePassword = signingEnvironment.getValue("DONTFORGET_ANDROID_STORE_PASSWORD")
                keyAlias = signingEnvironment.getValue("DONTFORGET_ANDROID_KEY_ALIAS")
                keyPassword = signingEnvironment.getValue("DONTFORGET_ANDROID_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(
                if (hasDistributionSigning) "distribution" else "debug"
            )
        }
    }

    androidResources {
        // Drop Windows-only tray ICO and Web-only record_web JS assets from Android APK/AAB.
        ignoreAssetsPattern =
            "!.svn:!.git:!.ds_store:!*.scc:.*:<dir>_*:!CVS:!thumbs.db:!picasa.ini:!*~:!*app_icon.ico:!record_web"
    }

    packaging {
        jniLibs {
            // Compress native libraries inside direct-download APKs (~65-70% smaller
            // download) and drop desktop-only libsqlite3.so (Android uses sqflite).
            useLegacyPackaging = true
            excludes += setOf("**/libsqlite3.so")
        }
        resources {
            excludes += setOf(
                "DebugProbesKt.bin",
                "META-INF/androidx/**/LICENSE.txt",
                "META-INF/*.version",
                "kotlin/*.kotlin_builtins",
                "kotlin/**/*.kotlin_builtins",
                "kotlin-tooling-metadata.json",
            )
        }
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

// Flutter's copyFlutterAssets* task copies pubspec assets into the merged
// Android assets directory after ignoreAssetsPattern filtering; explicitly
// strip Windows-only tray ICO and Web-only record_web assets before APK/AAB
// packaging so they never bloat Android builds.
tasks.matching { it.name.startsWith("copyFlutterAssets") }.configureEach {
    doLast {
        outputs.files.files.forEach { outDir ->
            file("${outDir}/flutter_assets/assets/app_icon.ico").delete()
            delete(file("${outDir}/flutter_assets/packages/record_web"))
        }
    }
}
