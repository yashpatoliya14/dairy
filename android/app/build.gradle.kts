import java.util.Base64
import java.util.Properties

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

    // Signing secrets stay out of git: android/key.properties locally, env vars in CI.
    val keyProps = Properties().apply {
        rootProject.file("key.properties").takeIf { it.exists() }?.inputStream()?.use { load(it) }
    }
    fun secret(name: String, env: String): String? = keyProps.getProperty(name) ?: System.getenv(env)

    signingConfigs {
        create("release") {
            storeFile = file(secret("storeFile", "ANDROID_KEYSTORE_PATH") ?: "dairy-release.keystore")
            storePassword = secret("storePassword", "ANDROID_KEYSTORE_PASSWORD")
            keyAlias = secret("keyAlias", "ANDROID_KEY_ALIAS") ?: "dairy"
            keyPassword = secret("keyPassword", "ANDROID_KEY_PASSWORD")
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
            // R8 shrinks and obfuscates the Java/Kotlin (DEX) code: Play flags apps below 25% obfuscation.
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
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
