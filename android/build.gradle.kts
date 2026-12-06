buildscript {
    dependencies {
        // AGP 9 compiles Kotlin itself; this pins the Kotlin version the Compose libraries need.
        classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:2.5.0")
    }
}

plugins {
    id("com.android.application") version "9.5.1" apply false
    id("org.jetbrains.kotlin.plugin.compose") version "2.5.0" apply false
}
