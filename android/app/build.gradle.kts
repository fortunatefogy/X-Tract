import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
    id("com.chaquo.python")
}

// Release signing is read from android/key.properties when present. Without it
// (e.g. a clean checkout) the build falls back to debug signing so the release
// APK still builds, and the file is git-ignored.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasReleaseKeystore = keystorePropertiesFile.exists()
if (hasReleaseKeystore) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.example.linky"
    compileSdk = 36
    ndkVersion = "27.0.12077973"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }
    kotlinOptions { jvmTarget = JavaVersion.VERSION_11.toString() }

    defaultConfig {
        applicationId = "com.example.linky"
        minSdk = maxOf(flutter.minSdkVersion, 24)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
            ndk {
                // The connected device and current target phone are arm64. The
                // embedded Python runtime otherwise multiplies APK size by ABI.
                abiFilters += listOf("arm64-v8a")
            }
    }
    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }
    packaging {
        // The OpenVPN engine execs its bundled binary, so native libraries must be
        // extracted from the APK rather than loaded in place.
        jniLibs {
            useLegacyPackaging = true
        }
    }
    buildTypes {
        release {
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

chaquopy {
    defaultConfig {
        version = "3.11"
        pip {
            // yt-dlp-ejs supplies the challenge-solver scripts used together
            // with the QuickJS runtime for YouTube.
            install("yt-dlp")
            install("yt-dlp-ejs")
            install("mutagen")
            install("gallery-dl")
        }
    }
}

flutter { source = "../.." }

dependencies {
    implementation(project(":vpnLib"))
    implementation("androidx.core:core-ktx:1.16.0")
    implementation("androidx.media3:media3-transformer:1.5.1")
    implementation("androidx.media3:media3-effect:1.5.1")
    implementation("androidx.media3:media3-common:1.5.1")
}
