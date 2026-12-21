import java.util.Properties
import java.util.Base64
import java.net.URI

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val signingFile = providers.environmentVariable("RENOJOT_SIGNING_PROPERTIES")
    .map { file(it) }.getOrElse(rootProject.file("key.properties"))
val signing = Properties().apply {
    if (signingFile.isFile) signingFile.inputStream().use { load(it) }
}
val releaseUrl = providers.gradleProperty("dart-defines").orNull.orEmpty()
    .split(",").map { String(Base64.getDecoder().decode(it)) }
    .lastOrNull { it.startsWith("API_BASE_URL=") }?.substringAfter("=")

android {
    namespace = "com.extra2001.renojot"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.extra2001.renojot"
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
            storeFile = signing.getProperty("storeFile")?.let { file(it) }
            storePassword = signing.getProperty("storePassword")
            keyAlias = signing.getProperty("keyAlias")
            keyPassword = signing.getProperty("keyPassword")
        }
    }

    buildTypes {
        debug {
            applicationIdSuffix = ".debug"
        }
        release {
            signingConfig = signingConfigs.getByName("release")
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

val validateRelease = tasks.register("validateRenoJotRelease") {
    doLast {
        check(listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
            .all { !signing.getProperty(it).isNullOrBlank() }) {
            "Release requires a complete android/key.properties or RENOJOT_SIGNING_PROPERTIES."
        }
        check(!signing.getProperty("keyAlias").equals("androiddebugkey", ignoreCase = true)
            && !file(signing.getProperty("storeFile")).name.equals("debug.keystore", ignoreCase = true)) {
            "Debug signing keys cannot be used for release."
        }
        val uri = releaseUrl?.let { URI(it) }
        check(uri?.scheme == "https" && !uri.host.isNullOrBlank()) {
            "Release requires --dart-define=API_BASE_URL=https://..."
        }
    }
}
tasks.matching { it.name == "preReleaseBuild" }.configureEach { dependsOn(validateRelease) }
