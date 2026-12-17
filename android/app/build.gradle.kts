plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.example.kalkulator_po"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.example.kalkulator_po"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true
    }

    // KUNCI PERMANEN (17 Des): APK release ditandatangani kunci milik Wingchun
    // yang disimpan di GitHub Secrets, supaya APK baru SELALU bisa menimpa
    // aplikasi lama di HP dan data tetap tersimpan. Kunci & password TIDAK
    // pernah ditulis di repo; workflow mengisinya lewat variabel WCUN_*.
    // Kalau WCUN_KEYSTORE_PATH kosong (build lokal), tetap pakai kunci debug.
    val kunciPermanen = System.getenv("WCUN_KEYSTORE_PATH")
    signingConfigs {
        create("permanen") {
            if (!kunciPermanen.isNullOrEmpty()) {
                storeFile = file(kunciPermanen)
                storePassword = System.getenv("WCUN_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("WCUN_KEY_ALIAS")
                keyPassword = System.getenv("WCUN_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (!kunciPermanen.isNullOrEmpty())
                signingConfigs.getByName("permanen")
            else
                signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation("androidx.multidex:multidex:2.0.1")
}
