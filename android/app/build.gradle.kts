import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing key: kept OUT of the repository (it is public). Point to it with
// android/key.properties (git-ignored) or the AURAAQ_KEY_PROPERTIES environment variable.
// storeFile is relative to the properties file. Without it, release builds use the debug key.
val keyPropsFile = System.getenv("AURAAQ_KEY_PROPERTIES")?.let { file(it) } ?: rootProject.file("key.properties")
val keyProps = Properties().apply { if (keyPropsFile.exists()) keyPropsFile.inputStream().use { load(it) } }
val hasReleaseKey = keyProps.getProperty("storeFile") != null

// AURAAQ_PREVIEW=1: a separate app, "Auraaq Preview", that installs next to the real one and shares no data with it.
val isPreview = System.getenv("AURAAQ_PREVIEW") == "1"

// AURAAQ_PLAY=1: for Google Play, which updates its apps itself and does not allow one that installs files.
val isPlay = System.getenv("AURAAQ_PLAY") == "1"

android {
    namespace = "app.auraaq"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // required by flutter_local_notifications (scheduled notifications on older Android versions)
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    // the widget's tests draw its real layout
    testOptions { unitTests { isIncludeAndroidResources = true } }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "app.auraaq"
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
        if (isPreview) applicationIdSuffix = ".preview"
        manifestPlaceholders["appLabel"] = if (isPreview) "Auraaq Preview" else "Auraaq"
    }

    if (isPlay) sourceSets.getByName("release").manifest.srcFile("src/play/AndroidManifest.xml")

    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                storeFile = keyPropsFile.parentFile.resolve(keyProps.getProperty("storeFile"))
                storePassword = keyProps.getProperty("storePassword")
                keyAlias = keyProps.getProperty("keyAlias")
                keyPassword = keyProps.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(if (hasReleaseKey) "release" else "debug")
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    implementation("com.google.android.gms:play-services-location:21.2.0") // the version geolocator uses
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.robolectric:robolectric:4.14.1")
}

flutter {
    source = "../.."
}

// Flutter copies its assets into the same folder, which Gradle wants to be told
tasks.configureEach { if (name.startsWith("package") && name.endsWith("UnitTestForUnitTest")) dependsOn(tasks.matching { it.name == "copyFlutterAssetsDebug" }) }
