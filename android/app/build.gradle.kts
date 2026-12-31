plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.pulselog.pulse_log"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {

        applicationId = "com.pulselog.pulse_log"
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

    val keystorePath = providers.environmentVariable("PULSELOG_KEYSTORE").orNull
    val releasePassword = providers.environmentVariable("PULSELOG_KEY_PASSWORD").orNull
    val signingAvailable = !keystorePath.isNullOrBlank() && !releasePassword.isNullOrBlank()
    if (signingAvailable) {
        signingConfigs.create("release") {
            storeFile = file(requireNotNull(keystorePath))
            storePassword = releasePassword
            keyAlias = "pulselog"
            keyPassword = releasePassword
        }
    }
    buildTypes {
        release {
            if (signingAvailable) {
                signingConfig = signingConfigs.getByName("release")
            }
        }
    }

    // Never substitute the local debug key for a distribution build.
    tasks.matching { it.name == "preReleaseBuild" }.configureEach {
        doFirst {
            check(signingAvailable) {
                "Set PULSELOG_KEYSTORE and PULSELOG_KEY_PASSWORD to build a signed release."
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
