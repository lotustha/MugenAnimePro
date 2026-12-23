package com.mugenstream.pro

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

// Ad-blocker response (backend-admin/ADBLOCK_API.md): when an ad fails, Dart
// asks what Private DNS and network the phone is on (lib/app/data/adblock/
// ad_env.dart), and the "Ads are blocked" screen opens the network settings.
// The DNS hostname is mapped to a provider label in Dart and never sent.
object AdEnvChannel {
    fun register(activity: Activity, messenger: BinaryMessenger) {
        MethodChannel(messenger, "app/ad_env").setMethodCallHandler { call, result ->
            when (call.method) {
                "state" -> result.success(state(activity.applicationContext))
                "openSettings" -> result.success(openSettings(activity))
                else -> result.notImplemented()
            }
        }
    }

    private fun state(ctx: Context): Map<String, String?> {
        val dns = privateDns(ctx)
        return mapOf("mode" to dns.first, "host" to dns.second, "network" to network(ctx))
    }

    // Public API first (Android 9+, ACCESS_NETWORK_STATE), then the hidden
    // Settings.Global keys by name; any failure reads as "unknown".
    private fun privateDns(ctx: Context): Pair<String, String?> {
        if (Build.VERSION.SDK_INT < 28) return Pair("off", null)
        return try {
            val cm = ctx.getSystemService(ConnectivityManager::class.java)
                ?: return Pair("unknown", null)
            val lp = cm.getLinkProperties(cm.activeNetwork)
            val host = lp?.privateDnsServerName
            val mode = when {
                host != null -> "hostname"
                lp?.isPrivateDnsActive == true -> "opportunistic"
                else -> null
            } ?: Settings.Global.getString(ctx.contentResolver, "private_dns_mode")
            ?: "opportunistic"
            val h = host ?: if (mode == "hostname")
                Settings.Global.getString(ctx.contentResolver, "private_dns_specifier") else null
            Pair(mode, h)
        } catch (_: Exception) {
            Pair("unknown", null)
        }
    }

    private fun network(ctx: Context): String = try {
        val cm = ctx.getSystemService(ConnectivityManager::class.java)
        val caps = if (cm == null) null else cm.getNetworkCapabilities(cm.activeNetwork)
        when {
            caps == null -> "none"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN) -> "vpn"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "cellular"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "ethernet"
            else -> "other"
        }
    } catch (_: Exception) {
        "other"
    }

    // No public intent opens the Private DNS page, so the wireless settings
    // (where it lives on most phones), then the main Settings screen.
    private fun openSettings(activity: Activity): Boolean {
        for (action in listOf(Settings.ACTION_WIRELESS_SETTINGS, Settings.ACTION_SETTINGS)) {
            try {
                activity.startActivity(Intent(action))
                return true
            } catch (_: Exception) {
            }
        }
        return false
    }
}
