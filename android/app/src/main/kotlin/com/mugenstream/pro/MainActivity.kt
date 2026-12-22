package com.mugenstream.pro

import android.app.WallpaperManager
import android.content.Intent
import android.graphics.BitmapFactory
import android.graphics.Rect
import android.os.Build
import android.view.KeyEvent
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.FileInputStream
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

class MainActivity : FlutterActivity() {
    // Manga reader: volume keys turn pages. Only while the reader asked for
    // it (setIntercept true) AND Dart is listening; otherwise the keys reach
    // the system and change the volume as usual (lib/app/utils/volume_keys.dart).
    private var interceptVolumeKeys = false
    private var volumeKeySink: EventChannel.EventSink? = null

    // Smooth scrolling on 90/120/144 Hz screens. Several makers (Xiaomi,
    // OnePlus and others) hold an app at 60 Hz unless it asks for more, so
    // ask for the fastest mode at the resolution the screen is already in.
    // The system still has the last word: the owner's own refresh-rate
    // setting and battery saver both outrank an app's request.
    override fun onResume() {
        super.onResume()
        requestFastestDisplayMode()
    }

    private fun requestFastestDisplayMode() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        try {
            @Suppress("DEPRECATION")
            val screen = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) display
            else windowManager.defaultDisplay
            val current = screen?.mode ?: return
            val fastest = screen.supportedModes
                .filter {
                    it.physicalWidth == current.physicalWidth &&
                        it.physicalHeight == current.physicalHeight
                }
                .maxByOrNull { it.refreshRate } ?: return
            val attrs = window.attributes
            if (attrs.preferredDisplayModeId == fastest.modeId) return
            attrs.preferredDisplayModeId = fastest.modeId
            window.attributes = attrs
        } catch (_: Throwable) {
            // A screen that will not say what it supports stays as it is.
        }
    }

    // FLAG_SECURE (screenshot/recording block) is not raised here: it covers
    // the player pages only. Dart raises it when a player page opens and
    // clears it when the last one closes, through the channel below
    // (lib/app/utils/secure_screen.dart), subject to the server kill-switch
    // appConfig.secureScreen=false.
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        AdEnvChannel.register(this, flutterEngine.dartExecutor.binaryMessenger)
        // Google Cast; the SDK starts only when Dart asks (CastBridge.kt).
        CastBridge.register(this, flutterEngine.dartExecutor.binaryMessenger)
        // 18+ unlock: the phone's own lock (DeviceLockChannel.kt).
        DeviceLockChannel.register(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.mugenstream.pro/secure_screen",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "setSecure" -> {
                    // Anything malformed keeps the flag raised.
                    if (call.arguments as? Boolean == false) {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    } else {
                        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mugen/volume_keys")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setIntercept" -> {
                        interceptVolumeKeys = call.arguments as? Boolean ?: false
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "mugen/volume_keys/events")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    volumeKeySink = events
                }

                override fun onCancel(arguments: Any?) {
                    volumeKeySink = null
                }
            })

        // Wallpaper preview: sets a downloaded picture as the home and/or
        // lock wallpaper (lib/app/utils/wallpaper_setter.dart). A channel and
        // not a plugin: the plugin NooN used adds a boot receiver, two
        // exported services and WorkManager for what is one call to
        // WallpaperManager, and cannot pass the crop the preview shows.
        // Needs the normal permission SET_WALLPAPER (in the manifest). Every
        // API used here exists since API 24 or earlier, and minSdk is 24.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.mugenstream.pro/wallpaper",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "isSupported" -> result.success(canSetWallpaper())
                "setImage" -> {
                    val path = call.argument<String>("path")
                    val flags = when (call.argument<String>("target")) {
                        "home" -> WallpaperManager.FLAG_SYSTEM
                        "lock" -> WallpaperManager.FLAG_LOCK
                        else -> WallpaperManager.FLAG_SYSTEM or WallpaperManager.FLAG_LOCK
                    }
                    if (path == null) {
                        result.error("bad_args", "path missing", null)
                        return@setMethodCallHandler
                    }
                    // Off the main thread: the file (up to 20 MB) is copied
                    // into the system's own wallpaper file, and the call
                    // waits until the system has taken it.
                    Thread {
                        try {
                            val wm = WallpaperManager.getInstance(applicationContext)
                            val crop = centreCrop(path) // null = let the system decide
                            // Opened before the system is told anything: if
                            // the app is restarted meanwhile and its cache
                            // file deleted, the open stream still reads it.
                            val id = FileInputStream(path).use {
                                wm.setStream(it, crop, true, flags)
                            }
                            // setStream answers the new wallpaper's id, or 0
                            // when the system did not take it.
                            reply { result.success(id != 0) }
                        } catch (e: Exception) {
                            reply { result.error("set_failed", e.message, null) }
                        }
                    }.start()
                }
                else -> result.notImplemented()
            }
        }
    }

    // False on a device with no wallpaper service, or where the device's
    // owner does not allow this user to change the wallpaper.
    private fun canSetWallpaper(): Boolean = try {
        val wm = WallpaperManager.getInstance(applicationContext)
        wm != null && wm.isWallpaperSupported && wm.isSetWallpaperAllowed
    } catch (_: Exception) {
        false
    }

    // Answers Dart from the worker thread. On Android 12+ a wallpaper change
    // re-themes the system and can recreate this activity; the engine that
    // asked is gone then, the answer has nowhere to go, and it must not crash.
    private fun reply(answer: () -> Unit) {
        try {
            runOnUiThread {
                try {
                    answer()
                } catch (_: Exception) {
                }
            }
        } catch (_: Exception) {
        }
    }

    // The slice of the picture that has the screen's shape, taken from its
    // middle: what the preview shows (BoxFit.cover, centred). Null leaves the
    // choice to the system: a picture whose size cannot be read, or one that
    // is already as narrow as the screen, or narrower, or any picture on a
    // tablet. A tablet's launcher is as a rule landscape: an upright slice
    // would be cut down again and enlarged, when the whole picture fits.
    private fun centreCrop(path: String): Rect? {
        if (resources.configuration.smallestScreenWidthDp >= 600) return null
        // The header only: no pixels are decoded.
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        val imageW = bounds.outWidth
        val imageH = bounds.outHeight
        if (imageW <= 0 || imageH <= 0) return null
        val metrics = resources.displayMetrics
        val shortSide = min(metrics.widthPixels, metrics.heightPixels)
        val longSide = max(metrics.widthPixels, metrics.heightPixels)
        if (shortSide <= 0) return null
        // Upright whichever way the phone is held now.
        val a = shortSide.toDouble() / longSide.toDouble()
        if (imageW.toDouble() / imageH.toDouble() <= a) return null
        val cropW = (imageH * a).roundToInt().coerceIn(1, imageW)
        val left = (imageW - cropW) / 2
        return Rect(left, 0, left + cropW, imageH)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        interceptVolumeKeys = false
        volumeKeySink = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    // Android 7-10 confirm the lock on a system screen that answers here.
    // Everything else still goes to the plugins (sign-in, share).
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (DeviceLockChannel.onActivityResult(requestCode, resultCode)) return
        super.onActivityResult(requestCode, resultCode, data)
    }

    // dispatchKeyEvent, not onKeyDown: FlutterView consumes key events before
    // the activity's onKeyDown would see them.
    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val code = event.keyCode
        val sink = volumeKeySink
        if (interceptVolumeKeys && sink != null &&
            (code == KeyEvent.KEYCODE_VOLUME_UP || code == KeyEvent.KEYCODE_VOLUME_DOWN)
        ) {
            // Consume DOWN and UP alike so the system neither changes the
            // volume nor shows its slider; a held key turns one page only.
            if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) {
                sink.success(if (code == KeyEvent.KEYCODE_VOLUME_UP) "up" else "down")
            }
            return true
        }
        return super.dispatchKeyEvent(event)
    }
}
