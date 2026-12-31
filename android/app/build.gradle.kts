import java.io.File
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val signingPropertiesFile = rootProject.file("key.properties").takeIf { it.exists() }
    ?: rootProject.file("../../well-spent-log-keys/key.properties")
val uploadSigningProperties = signingPropertiesFile.takeIf { it.isFile }?.let { file ->
    Properties().apply { file.inputStream().use { load(it) } }
}
val uploadKeystore = uploadSigningProperties?.getProperty("storeFile")
    ?.takeIf { it.isNotBlank() }?.let { rootProject.file(it) }
val hasUploadSigning = uploadKeystore?.isFile == true &&
    listOf("storePassword", "keyAlias", "keyPassword").all {
        !uploadSigningProperties?.getProperty(it).isNullOrBlank()
    }

android {
    namespace = "com.yjlee.well_spent_log"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.yjlee.well_spent_log"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    val uploadSigningConfig = uploadSigningProperties?.takeIf { hasUploadSigning }?.let { properties ->
        signingConfigs.create("upload") {
            storeFile = uploadKeystore
            storePassword = properties.getProperty("storePassword")
            keyAlias = properties.getProperty("keyAlias")
            keyPassword = properties.getProperty("keyPassword")
        }
    }

    buildTypes {
        release {
            signingConfig = uploadSigningConfig
        }
    }
}

tasks.matching { it.name == "preReleaseBuild" }.configureEach {
    doFirst {
        check(hasUploadSigning) {
            "A complete key.properties and its upload keystore are required for release builds. " +
                "Debug and profile builds do not need them."
        }
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

// Flutter depfiles contain absolute output paths. After removing a Windows
// SUBST drive, Gradle 9 may recurse past the missing drive root and crash while
// creating output parents, before the Flutter task action can run.
tasks.matching { it.name.startsWith("compileFlutterBuild") }.configureEach {
    val variant = name.removePrefix("compileFlutterBuild")
        .replaceFirstChar { it.lowercaseChar() }
    val intermediate = layout.buildDirectory.dir("intermediates/flutter/$variant").get().asFile
    val depfile = intermediate.resolve("flutter_build.d")
    if (System.getProperty("os.name").startsWith("Windows") && depfile.isFile) {
        val missingDrives = Regex("""\b[A-Za-z]:[\\/]""")
            .findAll(depfile.readText())
            .map { it.value.take(2) + "\\" }
            .distinct()
            .filterNot { File(it).exists() }
            .toList()
        if (missingDrives.isNotEmpty()) {
            logger.lifecycle("Resetting Flutter build cache referencing unavailable drives: $missingDrives")
            val projectRoot = rootProject.projectDir.parentFile.canonicalFile.toPath()
            val generatedCaches = listOf(
                intermediate,
                rootProject.projectDir.parentFile.resolve(".dart_tool/flutter_build"),
            )
            generatedCaches.forEach { cache ->
                val target = cache.canonicalFile.toPath()
                check(target != projectRoot && target.startsWith(projectRoot)) {
                    "Refusing to reset a build cache outside the project: $target"
                }
                check(!cache.exists() || cache.deleteRecursively()) {
                    "Could not reset $cache. Close other builds and retry."
                }
            }
        }
    }
}

// A stale Flutter build cache can report success while omitting bundle files.
// Check the generated bundle before copying it into the APK, on every build.
tasks.matching { it.name.startsWith("copyFlutterAssets") }.configureEach {
    outputs.upToDateWhen { false }
    doFirst {
        val variant = name.removePrefix("copyFlutterAssets")
            .replaceFirstChar { it.lowercaseChar() }
        val bundle = layout.buildDirectory
            .dir("intermediates/flutter/$variant/flutter_assets").get().asFile
        val requiredAssets = listOf(
            "AssetManifest.bin",
            "FontManifest.json",
            "fonts/MaterialIcons-Regular.otf",
            "assets/fonts/Pretendard-Regular.otf",
            "assets/fonts/Pretendard-Medium.otf",
            "assets/fonts/Pretendard-SemiBold.otf",
            "assets/fonts/Pretendard-Bold.otf",
            "assets/fonts/Pretendard-ExtraBold.otf",
            "assets/fonts/Pretendard-OFL.txt",
            "shaders/ink_sparkle.frag",
            "shaders/stretch_effect.frag",
        )
        val missing = requiredAssets.filter { asset ->
            val file = bundle.resolve(asset)
            !file.isFile || file.length() == 0L
        }
        check(missing.isEmpty()) {
            "Flutter asset bundle is incomplete: ${missing.joinToString()}. " +
                "Close running builds, remove only .dart_tool/flutter_build " +
                "from the project root, then rebuild. App data is unaffected."
        }
    }
}
