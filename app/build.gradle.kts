import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
    id("com.google.devtools.ksp")
}

// The release key (keystore/ + keystore.properties, both in the private repo by choice, like Imaganizer).
// Every APK is signed with it so they update each other. Losing it = no more updates.
val keystoreProps = Properties().apply {
    rootProject.file("keystore.properties").takeIf { it.exists() }?.inputStream()?.use { load(it) }
}

android {
    namespace = "com.pocketcofre"
    compileSdk = 37

    defaultConfig {
        applicationId = "com.pocketcofre"
        minSdk = 30 // Android 11
        targetSdk = 36
        versionCode = 1
        versionName = "0.1"
        // In-app feedback: a fine-grained token that can only create issues on the private repo.
        buildConfigField("String", "FEEDBACK_TOKEN", "\"${keystoreProps.getProperty("feedbackToken", "")}\"")
    }

    signingConfigs {
        create("release") {
            storeFile = rootProject.file(keystoreProps.getProperty("storeFile", "keystore/pocketcofre-release.jks"))
            storePassword = keystoreProps.getProperty("storePassword")
            keyAlias = keystoreProps.getProperty("keyAlias")
            keyPassword = keystoreProps.getProperty("keyPassword")
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            signingConfig = signingConfigs.getByName("release")
        }
    }
    splits { abi { isEnable = true; reset(); include("arm64-v8a", "armeabi-v7a", "x86_64"); isUniversalApk = false } }
    buildFeatures { compose = true; buildConfig = true }
}

dependencies {
    val composeBom = platform("androidx.compose:compose-bom:2026.09.00")
    implementation(composeBom)
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-extended:1.7.8")
    implementation("androidx.activity:activity-compose:1.13.0")
    implementation("androidx.appcompat:appcompat:1.7.1") // in-app language on Android 11-12
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.11.1")

    val room = "2.8.5"
    implementation("androidx.room:room-runtime:$room")
    implementation("androidx.room:room-ktx:$room")
    ksp("androidx.room:room-compiler:$room")
    implementation("com.tom-roush:pdfbox-android:2.0.27.0") // reads bank statement PDFs (Apache 2.0)

    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20250517") // real org.json; Android's is a stub in unit tests
    testImplementation("org.apache.pdfbox:pdfbox:2.0.32") // same text extraction as PdfBox-Android, runs on the PC
}
