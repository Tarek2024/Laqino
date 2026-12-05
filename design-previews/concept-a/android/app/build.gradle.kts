import java.util.Properties
plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing: read android/key.properties (never committed). Without it the
// release build falls back to the debug key (fine for the preview APK, NOT for Play).
val keyProps = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}

// Apply the Firebase plugin only when a google-services.json exists for the flavor being built,
// so the "app" flavor builds before the production Firebase file is added (it is NOT in this repo).
val wanted = gradle.startParameter.taskNames.joinToString(" ").lowercase()
val flavorName = if (wanted.contains("app") && !wanted.contains("preview")) "app" else "preview"
if (file("src/$flavorName/google-services.json").exists()) {
    apply(plugin = "com.google.gms.google-services")
}

android {
    namespace = "com.tarekmarket.laqino"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_11.toString()
    }

    defaultConfig {
        // Preview identity: this build must never replace the Play app.
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    flavorDimensions += "env"
    productFlavors {
        // Test build: separate package + separate test Firebase project (laqino-preview-test).
        create("preview") {
            dimension = "env"
            applicationId = "com.tarekmarket.preview"
            resValue("string", "app_label", "لاقينو")
        }
        // Official release identity (Play). Needs src/app/google-services.json of the production
        // Firebase and a release keystore (key.properties) supplied by the owner.
        create("app") {
            dimension = "env"
            applicationId = "com.tarekmarket.app"
            // إصدار Play: أرقام صريحة، مستقلة عن pubspec (versionCode 200 أول إصدار من فلاتر).
            versionCode = 200
            versionName = "1.0.0"
            resValue("string", "app_label", "لاقينو")
        }
    }

    signingConfigs {
        if (keyProps.getProperty("storeFile") != null) {
            create("release") {
                storeFile = file(keyProps.getProperty("storeFile"))
                storePassword = keyProps.getProperty("storePassword")
                keyAlias = keyProps.getProperty("keyAlias")
                keyPassword = keyProps.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}
