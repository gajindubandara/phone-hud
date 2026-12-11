import java.io.File
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The release key lives outside the project (SETUP §5): %USERPROFILE%\.hud-signing\key.properties, or the folder
// named by HUD_SIGNING_DIR. Without it release builds fall back to Android's debug key, with a warning.
val signingDir = System.getenv("HUD_SIGNING_DIR") ?: (System.getProperty("user.home") + "/.hud-signing")
val keyProps = Properties().apply {
    val f = file("$signingDir/key.properties")
    if (f.isFile) f.inputStream().use { load(it) }
}
val hasOwnKey = keyProps.getProperty("storeFile") != null
val keyStore = keyProps.getProperty("storeFile")?.let { File(it) }?.let { if (it.isAbsolute) it else File(signingDir, it.path) }

android {
    namespace = "dev.hud.hud"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "dev.hud.hud"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 26  // Android 8.0, the Huawei Y6 Prime 2018
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasOwnKey) {
            create("hud") {
                storeFile = keyStore
                storePassword = keyProps.getProperty("storePassword")
                keyAlias = keyProps.getProperty("keyAlias")
                keyPassword = keyProps.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // Profile builds use this config too.
            signingConfig = if (hasOwnKey) signingConfigs.getByName("hud") else {
                logger.warn("HUD: no signing key in $signingDir; signing with the debug key")
                signingConfigs.getByName("debug")
            }
        }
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
