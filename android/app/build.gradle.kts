import java.util.Base64

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The release key is kept out of the repository. Each build decodes the keystore
// that MAGPIE_MOBILE_RELEASE_KEYSTORE_BASE64 carries into the build directory,
// which git ignores. mobile/README.md lists the three variables.
fun releaseVariable(suffix: String): String? =
    System.getenv("MAGPIE_MOBILE_RELEASE_$suffix")?.takeIf { it.isNotBlank() }

val releaseKeystore = releaseVariable("KEYSTORE_BASE64")
val releaseKeyPassword = releaseVariable("KEY_PASSWORD")
val releaseKeyAlias = releaseVariable("KEY_ALIAS")

android {
    namespace = "com.magpie.mobilemonitor"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.magpie.mobilemonitor"
        testInstrumentationRunner = "android.test.InstrumentationTestRunner"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 26
        targetSdk = 35
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (releaseKeystore != null && releaseKeyPassword != null && releaseKeyAlias != null) {
            create("release") {
                val keystoreFile = layout.buildDirectory.file("keystore/release.jks").get().asFile
                keystoreFile.parentFile.mkdirs()
                keystoreFile.writeBytes(Base64.getMimeDecoder().decode(releaseKeystore))
                storeFile = keystoreFile
                // PKCS12 protects the key with the keystore's own password.
                storePassword = releaseKeyPassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        debug {
            if (providers.gradleProperty("magpieWidgetTests").isPresent) {
                applicationIdSuffix = ".testing"
            }
        }
        release {
            // Without the variables the debug key stands in so Gradle can still
            // configure the project; the check below stops every release build.
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
        }
    }
}

// A package signed with the debug key is refused by a phone that holds the
// release-signed app, so a release build without the variables stops here.
gradle.taskGraph.whenReady {
    if (releaseKeystore == null || releaseKeyPassword == null || releaseKeyAlias == null) {
        if (gradle.taskGraph.allTasks.any { it.name == "validateSigningRelease" }) {
            throw GradleException(
                "Release signing is not configured. Set MAGPIE_MOBILE_RELEASE_KEYSTORE_BASE64, " +
                    "MAGPIE_MOBILE_RELEASE_KEY_PASSWORD and MAGPIE_MOBILE_RELEASE_KEY_ALIAS; " +
                    "mobile/README.md lists them."
            )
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

// Never build or install this instrumentation against the ordinary debug app.
androidComponents.beforeVariants(androidComponents.selector().withBuildType("debug")) {
    it.enableAndroidTest = providers.gradleProperty("magpieWidgetTests").isPresent
}

dependencies {
    implementation("androidx.work:work-runtime-ktx:2.10.5")
    testImplementation("junit:junit:4.13.2")
    // The platform instrumentation runner supplies these classes on the emulator.
    androidTestCompileOnly(files(androidComponents.sdkComponents.sdkDirectory.map {
        it.file("platforms/android-${android.compileSdk}/optional/android.test.base.jar")
    }))
}
