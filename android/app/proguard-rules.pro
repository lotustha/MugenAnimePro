# =============================================================================
# R8 / ProGuard rules for NooN Anime release builds.
#
# Background: when isMinifyEnabled=true, R8 renames/strips classes. Anything
# accessed reflectively (platform channels, JSON ser/deser, JNI, JS bridges)
# must be explicitly kept here. The note "channel-error: Unable to establish
# connection on channel dev.flutter.pigeon.<plugin>.<Api>" almost always means
# the Pigeon-generated Java class for that plugin was stripped.
# =============================================================================

# -----------------------------------------------------------------------------
# Attributes — required for Pigeon (uses generics + nested interfaces) and for
# any reflection-based serialization. Drop these and Firebase channels break
# even when the classes themselves are kept.
# -----------------------------------------------------------------------------
-keepattributes Signature, *Annotation*, InnerClasses, EnclosingMethod, Exceptions, SourceFile, LineNumberTable

# -----------------------------------------------------------------------------
# Flutter engine + plugin scaffolding
# -----------------------------------------------------------------------------
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-dontwarn io.flutter.embedding.**

# -----------------------------------------------------------------------------
# Firebase — keep BOTH the GMS/Firebase libs AND the Pigeon-generated plugin
# classes. The latter is what was missing and caused the channel-error crash.
# -----------------------------------------------------------------------------
-keep class io.flutter.plugins.firebase.** { *; }
-keep class com.google.firebase.** { *; }
-keep class com.google.android.gms.** { *; }
-dontwarn com.google.firebase.**
-dontwarn com.google.android.gms.**

# google_sign_in
-keep class com.google.android.libraries.identity.** { *; }

# -----------------------------------------------------------------------------
# Google Mobile Ads (AdMob)
# -----------------------------------------------------------------------------
-keep class com.google.android.gms.ads.** { *; }
-dontwarn com.google.android.gms.ads.**

# -----------------------------------------------------------------------------
# Google Cast (incl. flutter_chrome_cast options provider referenced from manifest)
# -----------------------------------------------------------------------------
-keep class com.google.android.gms.cast.** { *; }
-keep class com.felnanuke.google_cast.** { *; }

# -----------------------------------------------------------------------------
# flutter_local_notifications — well-known R8 issue. Uses Gson reflection and
# requires core-library desugaring (already enabled in build.gradle.kts).
# -----------------------------------------------------------------------------
-keep class com.dexterous.** { *; }
-keep class com.google.gson.** { *; }
-keep class * extends com.google.gson.TypeAdapter
-keep class * implements com.google.gson.TypeAdapterFactory
-keep class * implements com.google.gson.JsonSerializer
-keep class * implements com.google.gson.JsonDeserializer
-keepclassmembers,allowobfuscation class * {
    @com.google.gson.annotations.SerializedName <fields>;
}

# -----------------------------------------------------------------------------
# flutter_inappwebview — and the JS bridge attributes used by WatchAnime
# -----------------------------------------------------------------------------
-keep class com.pichillilorenzo.flutter_inappwebview.** { *; }
-keepattributes JavascriptInterface
-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}

# -----------------------------------------------------------------------------
# Native players / codecs
# -----------------------------------------------------------------------------
-keep class org.videolan.libvlc.** { *; }
-keep class com.arthenica.** { *; }
-dontwarn com.arthenica.**

# -----------------------------------------------------------------------------
# Foreground service used to keep Cast/media playing in background
# -----------------------------------------------------------------------------
-keep class com.pravera.flutter_foreground_task.** { *; }

# -----------------------------------------------------------------------------
# App code — MainActivity is the only Java/Kotlin entry; keeping the whole
# package is cheap and avoids surprises if native plugins are ever added.
# -----------------------------------------------------------------------------
# Must match applicationId/namespace exactly (com.noonanime.watchhindi). A
# previous rule here named the other app variant's package, which matched
# nothing in this build.
-keep class com.noonanime.watchhindi.** { *; }

# -----------------------------------------------------------------------------
# Common Android boilerplate
# -----------------------------------------------------------------------------
-keepclassmembers class * implements android.os.Parcelable {
    public static final ** CREATOR;
}
-keepclasseswithmembernames class * {
    native <methods>;
}

# -----------------------------------------------------------------------------
# Play in-app updates
# -----------------------------------------------------------------------------
# The entry point is AppUpdateManagerFactory.create(), a static factory that R8
# inlines and then deletes -- the release mapping showed it as
# "R8$$REMOVED$$CLASS$$". That is almost certainly a safe inline, but "almost
# certainly" is a bad basis here: in-app updates only run on a build Play itself
# installed, so a mistake cannot be reproduced locally and would surface as a
# silently dead update check in production. Keeping the package removes the
# question for a few KB. Play Core also hands results back through Task
# callbacks and listener interfaces, which are exactly what shrinkers mishandle.
-keep class com.google.android.play.core.appupdate.** { *; }
-keep class com.google.android.play.core.install.** { *; }
-keep interface com.google.android.play.core.install.** { *; }
-keep class de.ffuf.in_app_update.** { *; }
-dontwarn com.google.android.play.core.**
