pluginManagement {
    repositories {
        maven { url = uri("https://repo1.maven.org/maven2") }
        gradlePluginPortal()
    }
}
dependencyResolutionManagement {
    repositories { maven { url = uri("https://repo1.maven.org/maven2") } }
}
rootProject.name = "cinema-composer-android"
include(":engine")
