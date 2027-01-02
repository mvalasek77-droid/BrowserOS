// Maven Central is listed behind Google's mirror of it on purpose. Central
// rate-limits by IP, and when it does it answers with HTTP 200 and a plain-text
// notice in place of the file — so Gradle caches a rate-limit message where a
// POM should be and then reports the artifact as simply missing, which sends
// you looking for a dependency problem that does not exist. The GCS mirror
// serves the same artifacts without the limit.
pluginManagement {
    repositories {
        google()
        maven { url = uri("https://maven-central.storage-download.googleapis.com/maven2") }
        maven { url = uri("https://repo1.maven.org/maven2") }
        gradlePluginPortal()
    }
}
dependencyResolutionManagement {
    repositories {
        google()
        maven { url = uri("https://maven-central.storage-download.googleapis.com/maven2") }
        maven { url = uri("https://repo1.maven.org/maven2") }
    }
}
rootProject.name = "cinema-composer-android"
include(":engine")
include(":app")
