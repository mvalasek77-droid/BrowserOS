plugins {
    kotlin("multiplatform")
}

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
        // Device, Apple-silicon simulator, Intel simulator. XCFramework so one
        // artifact covers all three for the Xcode project to drop in.
        listOf(iosArm64(), iosSimulatorArm64(), iosX64()).forEach { target ->
            target.binaries.framework {
                baseName = "CinemaEngine"
                isStatic = true
            }
        }
    }

    sourceSets {
        // Deliberately empty. The timeline, exact time and render-job logic
        // depend on nothing but the Kotlin standard library, which is what lets
        // them compile for the JVM and for Kotlin/Native unchanged.
        commonMain.dependencies {}

        commonTest.dependencies {
            implementation(kotlin("test"))
        }

        jvmMain.dependencies {
            implementation("com.squareup.okhttp3:okhttp:4.12.0")
            implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.7.3")
            implementation("org.jetbrains.kotlinx:kotlinx-coroutines-core:1.9.0")
        }

        jvmTest.dependencies {
            implementation("com.squareup.okhttp3:mockwebserver:4.12.0")
            implementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.9.0")
        }
    }
}

tasks.withType<Test>().configureEach { useJUnitPlatform() }
