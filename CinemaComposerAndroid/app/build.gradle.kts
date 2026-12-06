// The Android app module. NOT yet wired into settings.gradle.kts, because the
// Android SDK is not installed in the environment this was written in and an
// unbuildable module would break `:engine:test` for everyone.
//
// To switch it on: install the Android SDK, add `include(":app")` to
// settings.gradle.kts, and add the AGP plugin to the root build file.
plugins {
    id("com.android.application")
    kotlin("android")
    id("org.jetbrains.kotlin.plugin.compose")
}

android {
    namespace = "com.steroidos.cinema"
    compileSdk = 35

    defaultConfig {
        applicationId = "com.steroidos.cinemacomposer"
        minSdk = 26            // Keystore-backed EncryptedSharedPreferences
        targetSdk = 35
        versionCode = 1
        versionName = "1.0.0"
    }

    buildFeatures { compose = true }

    // The editor's logic is plain Kotlin, so it is tested on the JVM rather
    // than on a device: no emulator in the loop, and the suite runs in seconds.
    testOptions { unitTests.isReturnDefaultValues = true }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
}

dependencies {
    implementation(project(":engine"))
    implementation(platform("androidx.compose:compose-bom:2024.10.01"))
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.activity:activity-compose:1.9.3")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.8.7")
    // viewModelScope, for launching a generation run.
    implementation("androidx.lifecycle:lifecycle-viewmodel-ktx:2.8.7")
    // API keys at rest — the Android counterpart of the iOS Keychain.
    implementation("androidx.security:security-crypto:1.1.0-alpha06")
    // Play Billing — the counterpart of StoreKit 2.
    implementation("com.android.billingclient:billing-ktx:7.1.1")

    // The editor's logic is tested on the JVM. kotlin("test") carries no
    // version under the Android plugin, unlike the JVM one, so name it.
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.jetbrains.kotlin:kotlin-test-junit:2.0.21")
    testImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.9.0")
    // A real socket for the generation tests: the vendor driver is worth
    // exercising over HTTP rather than behind a stub.
    testImplementation("com.squareup.okhttp3:mockwebserver:4.12.0")
}
