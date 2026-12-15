import java.util.Properties
plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services")
    id("com.google.firebase.crashlytics")
}

android {
    namespace = "com.surajanime.watch"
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
        applicationId = "com.surajanime.watch"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Release signing comes from android/key.properties (committed to this
    // private repo on purpose, with android/suraj-anime.jks, so any clone can
    // sign). A missing file fails the build loudly rather than silently
    // falling back to the debug key.
    signingConfigs {
        create("release") {
            val props = Properties()
            val propsFile = rootProject.file("key.properties")
            require(propsFile.exists()) {
                "android/key.properties is missing; it holds the release signing config."
            }
            propsFile.inputStream().use { props.load(it) }
            storeFile = file(props.getProperty("storeFile"))
            storePassword = props.getProperty("storePassword")
            keyAlias = props.getProperty("keyAlias")
            keyPassword = props.getProperty("keyPassword")
        }
    }
    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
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
}
