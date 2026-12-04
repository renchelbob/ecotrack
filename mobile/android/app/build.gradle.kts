import java.io.FileInputStream
import java.net.URI
import java.util.Base64
import java.util.Properties
import org.gradle.api.GradleException

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "ru.vyatsu.ecotrack.ecotrack_mobile"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "ru.vyatsu.ecotrack.ecotrack_mobile"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        val dartDefines = mutableMapOf<String, String>()
        if (project.hasProperty("dart-defines")) {
            val rawDefines = project.property("dart-defines") as String
            rawDefines.split(",").forEach { entry ->
                val decoded = runCatching {
                    String(Base64.getDecoder().decode(entry), Charsets.UTF_8)
                }.getOrNull()
                if (decoded != null && decoded.contains("=")) {
                    val idx = decoded.indexOf("=")
                    dartDefines[decoded.substring(0, idx)] = decoded.substring(idx + 1)
                }
            }
        }
        val googleRedirectRaw = (dartDefines["GOOGLE_OAUTH_REDIRECT_URI"]
            ?: System.getenv("GOOGLE_OAUTH_REDIRECT_URI")
            ?: "").trim()
        val googleClientIdRaw = (dartDefines["GOOGLE_OAUTH_CLIENT_ID"]
            ?: System.getenv("GOOGLE_OAUTH_CLIENT_ID")
            ?: "").trim()
        val computedGoogleRedirect = when {
            googleRedirectRaw.isNotEmpty() && googleRedirectRaw != "ecotrack://auth/callback" ->
                googleRedirectRaw
            googleClientIdRaw.endsWith(".apps.googleusercontent.com") -> {
                val prefix = googleClientIdRaw.removeSuffix(".apps.googleusercontent.com")
                "com.googleusercontent.apps.$prefix:/oauth2redirect"
            }
            else -> "com.googleusercontent.apps.ecotrack-placeholder:/oauth2redirect"
        }
        val googleRedirectScheme = runCatching { URI(computedGoogleRedirect).scheme }
            .getOrNull()
            ?.takeIf { it.isNotBlank() && !it.equals("ecotrack", ignoreCase = true) }
            ?: "com.googleusercontent.apps.ecotrack-placeholder"

        manifestPlaceholders.putAll(
            mapOf(
                "appAuthRedirectScheme" to "ecotrack",
                "googleRedirectScheme" to googleRedirectScheme
            )
        )
    }

    val keystorePropertiesFile = rootProject.file("key.properties")
    val keystoreProperties = Properties().apply {
        if (keystorePropertiesFile.exists()) {
            FileInputStream(keystorePropertiesFile).use { load(it) }
        }
    }
    val releaseStoreFilePath = System.getenv("ECOTRACK_KEYSTORE_PATH")
        ?: keystoreProperties.getProperty("storeFile")
    val releaseStorePassword = System.getenv("ECOTRACK_KEYSTORE_PASSWORD")
        ?: keystoreProperties.getProperty("storePassword")
    val releaseKeyAlias = System.getenv("ECOTRACK_KEY_ALIAS")
        ?: keystoreProperties.getProperty("keyAlias")
    val releaseKeyPassword = System.getenv("ECOTRACK_KEY_PASSWORD")
        ?: keystoreProperties.getProperty("keyPassword")
    val hasReleaseKeystore = !releaseStoreFilePath.isNullOrBlank() &&
        file(releaseStoreFilePath).exists() &&
        !releaseStorePassword.isNullOrBlank() &&
        !releaseKeyAlias.isNullOrBlank() &&
        !releaseKeyPassword.isNullOrBlank()

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                storeFile = file(releaseStoreFilePath)
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    val allowDebugReleaseSigning =
        project.hasProperty("ecotrackAllowDebugSigning")

    buildTypes {
        release {
            // Uses env-var or android/key.properties keystore in CI/production;
            // fails fast on release tasks unless ecotrackAllowDebugSigning is explicitly passed.
            if (hasReleaseKeystore) {
                signingConfig = signingConfigs.getByName("release")
            } else if (allowDebugReleaseSigning) {
                signingConfig = signingConfigs.getByName("debug")
            }
        }
    }

    if (!hasReleaseKeystore && !allowDebugReleaseSigning) {
        gradle.taskGraph.whenReady {
            val hasReleaseTask = allTasks.any { task ->
                task.name.contains("Release", ignoreCase = true)
            }
            if (hasReleaseTask) {
                throw GradleException(
                    "Release keystore is not configured. Configure ECOTRACK_KEYSTORE_* env vars or android/key.properties, or pass -PecotrackAllowDebugSigning for local testing."
                )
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
}

if (file("google-services.json").exists()) {
    apply(plugin = "com.google.gms.google-services")
}
