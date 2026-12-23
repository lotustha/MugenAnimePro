package com.mugenstream.pro

import android.annotation.TargetApi
import android.app.Activity
import android.app.Application
import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executor

// 18+ unlock (lib/app/utils/device_lock.dart): turning 18+ on asks for the
// phone's own lock, fingerprint or face with PIN/pattern/password behind it.
// A channel and not the local_auth plugin: that plugin needs MainActivity to
// be a FlutterFragmentActivity and brings androidx.biometric and
// androidx.fragment; this is the framework classes only.
//
//   Android 11+ (API 30+)  the system sheet, android.hardware.biometrics.
//                          BiometricPrompt, BIOMETRIC_WEAK or DEVICE_CREDENTIAL.
//   Android 7-10 (24-29)   the system's "confirm your lock" screen,
//                          KeyguardManager.createConfirmDeviceCredentialIntent,
//                          answered through MainActivity.onActivityResult.
//                          Android 10 is here on purpose: its BiometricPrompt
//                          with a device-credential fallback is the one
//                          androidx.biometric itself routes around.
//
// "authenticate" answers one word, always exactly once: success, cancelled,
// failed, no_lock, unavailable. Only "success" may turn 18+ on.
object DeviceLockChannel {
    private const val CHANNEL = "app/device_lock"

    // Not used by any plugin in the app (google_sign_in 53293-53295,
    // share_plus 0x5873, async_wallpaper 42043, inappwebview 100/101,
    // local_notifications 1-4, gal 1317298).
    private const val REQUEST_CONFIRM = 0x4C4B

    private val main = Handler(Looper.getMainLooper())

    // Everything below is read and written on the main thread only.
    private var host: Activity? = null
    private var watcher: Application.ActivityLifecycleCallbacks? = null
    private var pending: MethodChannel.Result? = null
    private var attempt = 0
    private var signal: CancellationSignal? = null
    private var confirmScreenUp = false

    fun register(activity: Activity, messenger: BinaryMessenger) {
        // A new engine: whatever the last one was waiting for is over.
        abandon()
        watch(activity)
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "isDeviceSecure" -> result.success(isDeviceSecure(activity))
                "authenticate" -> {
                    val args = call.arguments as? Map<*, *>
                    authenticate(
                        activity,
                        args?.get("title") as? String,
                        args?.get("subtitle") as? String,
                        result,
                    )
                }
                "openSecuritySettings" -> result.success(openSecuritySettings(activity))
                else -> result.notImplemented()
            }
        }
    }

    // MainActivity hands every onActivityResult here first. True: it was the
    // confirm screen's, and nobody else needs to see it.
    fun onActivityResult(requestCode: Int, resultCode: Int): Boolean {
        if (requestCode != REQUEST_CONFIRM) return false
        // False here: the activity was recreated under the confirm screen and
        // the Dart side that asked is gone. Nothing is unlocked.
        if (!confirmScreenUp) return true
        val activity = host
        answer(
            when {
                resultCode != Activity.RESULT_OK -> "cancelled"
                // Android 10's confirm screen says OK when it finds no lock
                // to ask for; the lock could have been removed meanwhile.
                activity != null && !isDeviceSecure(activity) -> "no_lock"
                else -> "success"
            },
        )
        return true
    }

    // A PIN, pattern or password is set. Swipe and "none" are not a lock,
    // and neither is a SIM PIN (isKeyguardSecure would count that one).
    private fun isDeviceSecure(ctx: Context): Boolean = try {
        keyguard(ctx)?.isDeviceSecure == true
    } catch (_: Throwable) {
        false
    }

    private fun keyguard(ctx: Context): KeyguardManager? =
        ctx.getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager

    private fun authenticate(
        activity: Activity,
        title: String?,
        subtitle: String?,
        result: MethodChannel.Result,
    ) {
        if (pending != null && confirmScreenUp) {
            // The confirm screen is already open for an earlier call and will
            // answer once: the newer caller takes that answer, and no second
            // screen is stacked on the first.
            val earlier = pending
            pending = result
            reply(earlier, "cancelled")
            return
        }
        // A sheet still up from an earlier call is closed and answered.
        abandon()
        pending = result
        val mine = ++attempt
        val heading = title?.trim().takeUnless { it.isNullOrEmpty() } ?: "Confirm it's you"
        val line = subtitle?.trim().takeUnless { it.isNullOrEmpty() }
        val now: String? = try {
            when {
                !isDeviceSecure(activity) -> "no_lock"
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.R ->
                    showSheet(activity, heading, line, mine)
                else -> openConfirmScreen(activity, heading, line)
            }
        } catch (_: Throwable) {
            "unavailable"
        }
        // Null: the system has taken over and the answer comes later.
        if (now != null) settle(mine, now)
    }

    @TargetApi(Build.VERSION_CODES.R)
    private fun showSheet(activity: Activity, title: String, subtitle: String?, mine: Int): String? {
        val cancel = CancellationSignal()
        try {
            Sheet.show(
                // Not the activity: the system keeps hold of the prompt, and
                // through it this context, for longer than the sheet is up.
                activity.applicationContext,
                title,
                subtitle,
                cancel,
                Executor { main.post(it) },
            ) { errorCode ->
                settle(mine, if (errorCode == null) "success" else wordFor(activity, errorCode))
            }
        } catch (_: Throwable) {
            // Thrown before anything was shown: USE_BIOMETRIC missing from a
            // build (SecurityException), or a maker's prompt that refuses the
            // request. The older screen asks for the same lock.
            return openConfirmScreen(activity, title, subtitle)
        }
        signal = cancel
        return null
    }

    private fun openConfirmScreen(activity: Activity, title: String, subtitle: String?): String? {
        val keyguard = keyguard(activity) ?: return "unavailable"
        // Deprecated since API 29 in favour of BiometricPrompt, still there
        // in API 36, and the documented way below API 30. Null: no lock set.
        // Strings on purpose: Android 10's screen reads the title with
        // getStringExtra.
        @Suppress("DEPRECATION")
        val intent = keyguard.createConfirmDeviceCredentialIntent(title, subtitle)
            ?: return "no_lock"
        activity.startActivityForResult(intent, REQUEST_CONFIRM)
        confirmScreenUp = true
        return null
    }

    private fun wordFor(ctx: Context, errorCode: Int): String = when (errorCode) {
        BiometricPrompt.BIOMETRIC_ERROR_USER_CANCELED, // 10: back, or a tap outside
        BiometricPrompt.BIOMETRIC_ERROR_CANCELED, // 5: the system took the sheet away
        13, // BIOMETRIC_ERROR_NEGATIVE_BUTTON, not public
        -> "cancelled"
        BiometricPrompt.BIOMETRIC_ERROR_NO_DEVICE_CREDENTIAL -> "no_lock" // 14
        BiometricPrompt.BIOMETRIC_ERROR_LOCKOUT, // 7
        BiometricPrompt.BIOMETRIC_ERROR_LOCKOUT_PERMANENT, // 9
        BiometricPrompt.BIOMETRIC_ERROR_TIMEOUT, // 3
        BiometricPrompt.BIOMETRIC_ERROR_UNABLE_TO_PROCESS, // 2
        -> "failed"
        // No lock and no enrolled biometric reads as NO_BIOMETRICS (11) on
        // Android 11, not as NO_DEVICE_CREDENTIAL, so ask the keyguard.
        else -> if (isDeviceSecure(ctx)) "unavailable" else "no_lock"
    }

    // From a sheet callback: possibly not on the main thread, and possibly
    // for a sheet that has been replaced or abandoned since.
    private fun settle(forAttempt: Int, value: String) {
        if (Looper.myLooper() != Looper.getMainLooper()) {
            main.post { settle(forAttempt, value) }
            return
        }
        if (forAttempt == attempt) answer(value)
    }

    // The only place Dart is answered. The slot is emptied before the answer
    // goes out, so nothing can answer the same call twice: Flutter throws
    // "Reply already submitted" on a second answer.
    private fun answer(value: String) {
        val result = pending ?: return
        pending = null
        signal = null
        confirmScreenUp = false
        attempt++
        reply(result, value)
    }

    // Closes what is open and answers "cancelled": a newer call, a new
    // engine, or the activity going away.
    private fun abandon() {
        val cancel = signal
        answer("cancelled")
        try {
            cancel?.cancel()
        } catch (_: Throwable) {
        }
    }

    // An engine that is already gone drops the answer; that must not crash.
    private fun reply(result: MethodChannel.Result?, value: String) {
        try {
            result?.success(value)
        } catch (_: Throwable) {
        }
    }

    // The activity being destroyed (a configuration change the manifest does
    // not list, a re-theme, the system reclaiming it) takes the engine and
    // the Dart side with it: close the sheet and answer while the engine is
    // still there. Application callbacks, so MainActivity needs no hook.
    private fun watch(activity: Activity) {
        val app = activity.application
        watcher?.let { app.unregisterActivityLifecycleCallbacks(it) }
        host = activity
        val mine = object : Application.ActivityLifecycleCallbacks {
            override fun onActivityDestroyed(a: Activity) {
                if (a !== activity) return
                app.unregisterActivityLifecycleCallbacks(this)
                if (watcher === this) watcher = null
                if (host === activity) {
                    abandon()
                    host = null
                }
            }

            override fun onActivityCreated(a: Activity, state: Bundle?) {}
            override fun onActivityStarted(a: Activity) {}
            override fun onActivityResumed(a: Activity) {}
            override fun onActivityPaused(a: Activity) {}
            override fun onActivityStopped(a: Activity) {}
            override fun onActivitySaveInstanceState(a: Activity, state: Bundle) {}
        }
        watcher = mine
        app.registerActivityLifecycleCallbacks(mine)
    }

    // The security settings, where the screen lock is set on most phones,
    // else the main Settings screen.
    private fun openSecuritySettings(activity: Activity): Boolean {
        for (action in listOf(Settings.ACTION_SECURITY_SETTINGS, Settings.ACTION_SETTINGS)) {
            try {
                activity.startActivity(Intent(action))
                return true
            } catch (_: Exception) {
            }
        }
        return false
    }

    // Everything that names an API 28+ class lives here, so the outer object
    // loads cleanly on Android 7 and 8.
    @TargetApi(Build.VERSION_CODES.R)
    private object Sheet {
        fun show(
            ctx: Context,
            title: String,
            subtitle: String?,
            cancel: CancellationSignal,
            executor: Executor,
            done: (errorCode: Int?) -> Unit,
        ) {
            val builder = BiometricPrompt.Builder(ctx)
                .setTitle(title)
                // No setNegativeButton: with DEVICE_CREDENTIAL allowed the
                // system puts "Use PIN" there, and build() refuses both.
                .setAllowedAuthenticators(
                    BiometricManager.Authenticators.BIOMETRIC_WEAK or
                        BiometricManager.Authenticators.DEVICE_CREDENTIAL,
                )
            if (subtitle != null) builder.setSubtitle(subtitle)
            builder.build().authenticate(
                cancel,
                executor,
                object : BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(
                        result: BiometricPrompt.AuthenticationResult?,
                    ) = done(null)

                    // errString can be null (the platform passes null on one
                    // path), hence the "?".
                    override fun onAuthenticationError(errorCode: Int, errString: CharSequence?) =
                        done(errorCode)

                    // onAuthenticationFailed / onAuthenticationHelp: one bad
                    // read. The sheet stays up and says so itself.
                },
            )
        }
    }
}
