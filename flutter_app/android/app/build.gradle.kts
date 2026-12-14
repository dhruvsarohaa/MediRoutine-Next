import java.io.FileInputStream
import java.util.Properties

// The release signing key lives in android/key.properties and android/mediroutine-release.jks (both
// git-ignored, back them up: without them a new release cannot update an installed one).
val keystoreProperties = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) FileInputStream(file).use { load(it) }
}

plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    // END: FlutterFire Configuration
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.mediroutine.mediroutine"
    // Keep ordinary unflavored Flutter builds available alongside the opt-in test APK.
    if (gradle.startParameter.taskNames.any { it.contains("BackendNext", ignoreCase = true) }) {
        flavorDimensions += "backend"
        productFlavors {
            create("backendNext") {
                dimension = "backend"
                applicationIdSuffix = ".backendnext"
            }
        }
    }
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.mediroutine.mediroutine"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as String?
            keyPassword = keystoreProperties["keyPassword"] as String?
            storeFile = (keystoreProperties["storeFile"] as String?)?.let { file(it) }
            storePassword = keystoreProperties["storePassword"] as String?
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
        }
    }
}

tasks.configureEach {
    if (name.startsWith("pre") && name.endsWith("ReleaseBuild")) {
        doFirst {
            val keys = listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
            check(keys.all { !keystoreProperties.getProperty(it).isNullOrBlank() }) {
                "Release builds require a complete android/key.properties."
            }
            check(file(keystoreProperties.getProperty("storeFile")).isFile) {
                "The Android release keystore is missing."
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

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    constraints {
        implementation("com.google.guava:guava:33.8.0-android") {
            because("Fixes CVE-2026-102554 in the Android runtime dependency")
        }
    }
}
