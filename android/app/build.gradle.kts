import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val uploadSigning = Properties()
val uploadSigningFile = rootProject.file("key.properties")
if (uploadSigningFile.exists()) {
    uploadSigningFile.inputStream().use { uploadSigning.load(it) }
}
val hasUploadSigning = listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
    .all { !uploadSigning.getProperty(it).isNullOrBlank() }

val verifyReleaseConfiguration = tasks.register("verifyReleaseConfiguration") {
    doLast {
        check(file("google-services.json").exists()) {
            "Android release requires android/app/google-services.json."
        }
        check(hasUploadSigning) {
            "Android release requires upload signing in android/key.properties. See docs/release/ANDROID-SETUP.md."
        }
        check(rootProject.file(uploadSigning.getProperty("storeFile")).isFile) {
            "The Android upload keystore configured in key.properties does not exist."
        }
    }
}
tasks.configureEach {
    if (name == "preReleaseBuild") dependsOn(verifyReleaseConfiguration)
}

if (file("google-services.json").exists()) {
    apply(plugin = "com.google.gms.google-services")
    apply(plugin = "com.google.firebase.crashlytics")
}

android {
    namespace = "com.xcelaudit.callassist"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // The Play listing on the Mobil80 developer account. The earlier
        // com.callcentral.callcentral listing stays on XcelAudit, unpublished;
        // Play never lets a package name be reused, so this one is permanent.
        // The Kotlin namespace and iOS bundle ID stay com.xcelaudit.callassist.
        applicationId = "com.mobil80.callassist"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasUploadSigning) {
            create("upload") {
                storeFile = rootProject.file(uploadSigning.getProperty("storeFile"))
                storePassword = uploadSigning.getProperty("storePassword")
                keyAlias = uploadSigning.getProperty("keyAlias")
                keyPassword = uploadSigning.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasUploadSigning) signingConfigs.getByName("upload") else null
        }
    }
}

flutter {
    source = "../.."
}

// Native decline/end callbacks also need Auth while Flutter is suspended.
dependencies {
    implementation(platform("com.google.firebase:firebase-bom:34.18.0"))
    implementation("com.google.firebase:firebase-auth")
}
