buildscript {
    repositories {
        google()
        mavenCentral()
    }
    dependencies {
        classpath("com.google.gms:google-services:4.4.2")
        classpath("com.google.firebase:firebase-crashlytics-gradle:3.0.2")
    }
}

allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

// The async_wallpaper plugin's wallpaper.xml references @mipmap/ic_launcher,
// which is supplied by the app (present in android/app/src/main/res/mipmap-*).
// The library module's verifyReleaseResources task validates resources in
// isolation, where the app's mipmap isn't visible, so it fails release builds.
// The reference resolves correctly in the final merged APK, so skip the
// library-level check for this module only.
subprojects {
    if (project.name == "async_wallpaper") {
        afterEvaluate {
            tasks.matching { it.name == "verifyReleaseResources" }
                .configureEach { enabled = false }
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
