import java.util.Base64

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Dev builds pass --dart-define=API_BASE_URL=<dev server>; prod builds use the default URL.
// Dev gets its own package id and name so both apps can be installed side by side.
val isDevBuild = (project.findProperty("dart-defines") as String?).orEmpty()
    .split(",").filter { it.isNotBlank() }
    .map { String(Base64.getDecoder().decode(it)) }
    .any { it.startsWith("API_BASE_URL=") }

android {
    namespace = "com.example.dairy"
    compileSdk = 36
    // ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    signingConfigs {
        create("release") {
            storeFile = file("dairy-release.keystore")
            storePassword = "dairy@desk123"
            keyAlias = "dairy"
            keyPassword = "dairy@desk123"
            enableV1Signing = true
            enableV2Signing = true
        }
    }

    defaultConfig {
        applicationId = if (isDevBuild) "com.dairydesk.management.dev" else "com.dairydesk.management"
        manifestPlaceholders["appLabel"] = if (isDevBuild) "Dairy Desk Dev" else "Dairy Desk"
        minSdk = flutter.minSdkVersion
        targetSdk = 35
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
            isMinifyEnabled = false
            isShrinkResources = false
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

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
