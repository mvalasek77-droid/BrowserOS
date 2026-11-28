import org.jetbrains.kotlin.gradle.plugin.mpp.apple.XCFramework

plugins {
    kotlin("multiplatform")
}

val ktor = "3.0.3"

// Kotlin/Native can only link Apple targets on macOS, so declaring iOS here
// unconditionally would break `:engine:jvmTest` on Linux and in CI. The targets
// are therefore host-gated: a Mac gets the framework, everything else gets the
// JVM target, and the shared code is identical either way. Force them on with
// -Pccp.appleTargets=true if you have a cross-toolchain.
val appleTargets = System.getProperty("os.name").orEmpty().startsWith("Mac") ||
    providers.gradleProperty("ccp.appleTargets").orNull == "true"

kotlin {
    jvmToolchain(21)

    // Drives Android, and is where the suite runs during development because it
    // is by far the fastest target to compile.
    jvm()

    if (appleTargets) {
        // Device, Apple-silicon simulator, Intel simulator — bundled into one
        // XCFramework so the Xcode project links a single artifact instead of
        // choosing per architecture. Build it with:
        //     ./gradlew :engine:assembleCinemaEngineXCFramework
        val xcframework = XCFramework("CinemaEngine")
        listOf(iosArm64(), iosSimulatorArm64(), iosX64()).forEach { target ->
            target.binaries.framework {
                baseName = "CinemaEngine"
                // Static: nothing to embed or code-sign at app build time, and
                // the linker drops what the app never calls.
                isStatic = true
                xcframework.add(this)
            }
        }
    }

    sourceSets {
        commonMain.dependencies {
            // All three are multiplatform, which is what lets the render path
            // itself be shared rather than reimplemented per platform: Ktor for
            // HTTP, okio for the filesystem, kotlinx for JSON and coroutines.
            implementation("io.ktor:ktor-client-core:$ktor")
            implementation("com.squareup.okio:okio:3.9.1")
            implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.7.3")
            implementation("org.jetbrains.kotlinx:kotlinx-coroutines-core:1.9.0")
        }

        commonTest.dependencies {
            implementation(kotlin("test"))
        }

        jvmMain.dependencies {
            // Ktor needs a platform engine. OkHttp on the JVM and Android,
            // NSURLSession on iOS — the shared code never names either.
            implementation("io.ktor:ktor-client-okhttp:$ktor")
        }

        if (appleTargets) {
            iosMain.dependencies {
                implementation("io.ktor:ktor-client-darwin:$ktor")
            }
        }

        jvmTest.dependencies {
            implementation("com.squareup.okhttp3:mockwebserver:4.12.0")
            implementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.9.0")
        }
    }
}

tasks.withType<Test>().configureEach { useJUnitPlatform() }
