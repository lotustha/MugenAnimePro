import java.util.Properties
plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services")
    id("com.google.firebase.crashlytics")
}

android {
    namespace = "com.mugenstream.pro"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion
    packaging {
            jniLibs {
                pickFirsts += listOf("lib/**/libc++_shared.so")
            }
        }
    compileOptions {
        isCoreLibraryDesugaringEnabled  = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // Mugen Pro's Play listing. Must match a client in
        // android/app/google-services.json (Firebase project mugenanime-7482f).
        applicationId = "com.mugenstream.pro"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Release signing: android/key.properties when it exists (gitignored,
    // never committed, with its keystore beside it). Play's upload key for
    // com.mugenstream.pro is NooN's upload key (noonanime.jkd, SHA1
    // 5E:BC:19:...:B7:55), checked by upload on 2026-12-15; the debug key and
    // Kiro's key are both rejected. Without key.properties the release build
    // falls back to the debug key: fine for a sideload, refused by Play.
    val keyPropsFile = rootProject.file("key.properties")
    signingConfigs {
        if (keyPropsFile.exists()) {
            create("release") {
                val props = Properties()
                keyPropsFile.inputStream().use { props.load(it) }
                storeFile = file(props.getProperty("storeFile"))
                storePassword = props.getProperty("storePassword")
                keyAlias = props.getProperty("keyAlias")
                keyPassword = props.getProperty("keyPassword")
            }
        }
    }
    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
            // R8 minification, re-enabled as a trial. It was previously off
            // because Pigeon channel registration broke; the keep rules and
            // enableR8.fullMode=false from that investigation are still in
            // place, and the dependency set has moved on a long way since
            // (Firebase 4.x/6.x, google_mobile_ads 5.3.1, newer AGP/Flutter),
            // with modern Firebase/GMS artifacts shipping their own consumer
            // ProGuard rules.
            //
            // MUST be runtime-tested before shipping: Pigeon failures surface
            // as "Unable to establish connection on channel dev.flutter.pigeon.*"
            // at runtime, so a green build proves nothing. Exercise Google
            // sign-in, Firestore reads, FCM and an AdMob ad. If any channel
            // breaks, check build/app/outputs/mapping/release/missing_rules.txt
            // (R8 lists exactly what it could not resolve) and add those keeps
            // rather than guessing -- or set this back to false.
            //
            // The old comment justified leaving this off by pointing at
            // ffmpeg-kit-full-gpl and libvlc; neither is a dependency of this
            // app. Actual split is ~29 MB of .dex (which R8 shrinks) against
            // ~58 MB of .so (which it cannot).
            isMinifyEnabled = true
            // Left off deliberately: resource shrinking is a separate failure
            // mode, and this trial changes one variable at a time.
            isShrinkResources = false
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            ndk {
                debugSymbolLevel = "FULL"
            }
        }
    }
}

flutter {
    source = "../.."
}
dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // Google Cast (CastBridge.kt).
    implementation("com.google.android.gms:play-services-cast-framework:22.1.0")
    implementation("androidx.mediarouter:mediarouter:1.7.0")
}
