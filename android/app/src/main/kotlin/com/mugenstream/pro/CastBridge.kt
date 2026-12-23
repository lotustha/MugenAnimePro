package com.mugenstream.pro

import android.content.Context
import android.net.wifi.WifiManager
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import androidx.mediarouter.media.MediaRouteSelector
import androidx.mediarouter.media.MediaRouter
import com.google.android.gms.cast.CastDevice
import com.google.android.gms.cast.CastMediaControlIntent
import com.google.android.gms.cast.MediaInfo
import com.google.android.gms.cast.MediaLoadRequestData
import com.google.android.gms.cast.MediaMetadata
import com.google.android.gms.cast.MediaSeekOptions
import com.google.android.gms.cast.MediaStatus
import com.google.android.gms.cast.MediaTrack
import com.google.android.gms.cast.TextTrackStyle
import com.google.android.gms.cast.HlsSegmentFormat
import com.google.android.gms.cast.HlsVideoSegmentFormat
import com.google.android.gms.cast.framework.CastContext
import com.google.android.gms.cast.framework.CastOptions
import com.google.android.gms.cast.framework.CastSession
import com.google.android.gms.cast.framework.OptionsProvider
import com.google.android.gms.cast.framework.SessionManagerListener
import com.google.android.gms.cast.framework.SessionProvider
import com.google.android.gms.cast.framework.media.CastMediaOptions
import com.google.android.gms.cast.framework.media.NotificationOptions
import com.google.android.gms.cast.framework.media.RemoteMediaClient
import com.google.android.gms.common.images.WebImage
import android.net.Uri
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * Google Cast for the watch page (lib/app/data/cast/cast_channel.dart).
 *
 * A channel and not a plugin: the Cast SDK is started lazily, on the first
 * cast button that is built, never at launch (this app's ANR history), and
 * the device picker is drawn in Flutter, so none of the SDK's own UI is used.
 * Selecting a route through MediaRouter is what starts a Cast session; the
 * SDK's SessionManager follows the selection.
 *
 * While a session is up the phone is the stream's proxy (the TV fetches
 * every playlist and segment from it over the LAN), so a Wi-Fi lock and a
 * partial wake lock are held for exactly the session's life.
 */
class CastOptionsProvider : OptionsProvider {
    override fun getCastOptions(context: Context): CastOptions {
        val notification = NotificationOptions.Builder()
            .setTargetActivityClassName(MainActivity::class.java.name)
            .build()
        val media = CastMediaOptions.Builder()
            .setNotificationOptions(notification)
            .build()
        return CastOptions.Builder()
            .setReceiverApplicationId(CastMediaControlIntent.DEFAULT_MEDIA_RECEIVER_APPLICATION_ID)
            .setCastMediaOptions(media)
            .setStopReceiverApplicationWhenEndingSession(true)
            .build()
    }

    override fun getAdditionalSessionProviders(context: Context): List<SessionProvider>? = null
}

class CastBridge private constructor(private val app: Context) {
    companion object {
        private const val CHANNEL = "app/cast"
        private const val EVENTS = "app/cast/events"
        private const val PROGRESS_MS = 1000L

        fun register(context: Context, messenger: BinaryMessenger): CastBridge {
            val bridge = CastBridge(context.applicationContext)
            MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
                try {
                    bridge.handle(call.method, call.arguments, result)
                } catch (e: Exception) {
                    result.error("cast_error", e.message, null)
                }
            }
            EventChannel(messenger, EVENTS).setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    bridge.sink = events
                    bridge.emitDevices()
                    bridge.emitSession()
                }

                override fun onCancel(arguments: Any?) {
                    bridge.sink = null
                }
            })
            return bridge
        }
    }

    private val main = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null
    private var cast: CastContext? = null
    private var router: MediaRouter? = null
    private var selector: MediaRouteSelector? = null
    private var scanning = false
    private var sessionState = "none"
    private var sessionDevice: String? = null
    private var wifiLock: WifiManager.WifiLock? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var client: RemoteMediaClient? = null

    private val routerCallback = object : MediaRouter.Callback() {
        override fun onRouteAdded(router: MediaRouter, route: MediaRouter.RouteInfo) = emitDevices()
        override fun onRouteRemoved(router: MediaRouter, route: MediaRouter.RouteInfo) = emitDevices()
        override fun onRouteChanged(router: MediaRouter, route: MediaRouter.RouteInfo) = emitDevices()
    }

    private val sessionListener = object : SessionManagerListener<CastSession> {
        override fun onSessionStarting(session: CastSession) = setSession("connecting", session)
        override fun onSessionStarted(session: CastSession, sessionId: String) = connected(session)
        override fun onSessionStartFailed(session: CastSession, error: Int) = ended("failed")
        override fun onSessionEnding(session: CastSession) = setSession("ending", session)
        override fun onSessionEnded(session: CastSession, error: Int) = ended("ended")
        override fun onSessionResuming(session: CastSession, sessionId: String) =
            setSession("connecting", session)
        override fun onSessionResumed(session: CastSession, wasSuspended: Boolean) = connected(session)
        override fun onSessionResumeFailed(session: CastSession, error: Int) = ended("failed")
        override fun onSessionSuspended(session: CastSession, reason: Int) =
            setSession("suspended", session)
    }

    private val mediaCallback = object : RemoteMediaClient.Callback() {
        override fun onStatusUpdated() = emitStatus()
        override fun onMetadataUpdated() = emitStatus()
    }

    private val progressListener = RemoteMediaClient.ProgressListener { _, _ -> emitStatus() }

    private fun handle(method: String, args: Any?, result: MethodChannel.Result) {
        @Suppress("UNCHECKED_CAST")
        val map = args as? Map<String, Any?> ?: emptyMap()
        when (method) {
            "init" -> init(result)
            "startScan" -> {
                scan(true); result.success(null)
            }
            "stopScan" -> {
                scan(false); result.success(null)
            }
            "discover" -> {
                discover(map["on"] as? Boolean ?: false); result.success(null)
            }
            "select" -> {
                val id = map["id"] as? String
                val route = router?.routes?.firstOrNull { it.id == id }
                if (route == null) {
                    result.error("no_device", "Device is gone", null)
                } else {
                    router?.selectRoute(route)
                    result.success(null)
                }
            }
            "end" -> {
                cast?.sessionManager?.endCurrentSession(map["stopTv"] as? Boolean ?: true)
                result.success(null)
            }
            "setReceiverId" -> {
                val id = map["id"] as? String
                if (!id.isNullOrEmpty()) {
                    try {
                        cast?.setReceiverApplicationId(id)
                    } catch (_: Exception) {
                    }
                }
                result.success(null)
            }
            "load" -> load(map, result)
            "play" -> pending(client?.play(), result)
            "pause" -> pending(client?.pause(), result)
            "stop" -> pending(client?.stop(), result)
            "seek" -> {
                val ms = (map["ms"] as? Number)?.toLong() ?: 0L
                pending(
                    client?.seek(MediaSeekOptions.Builder().setPosition(ms).build()),
                    result,
                )
            }
            "setRate" -> pending(client?.setPlaybackRate((map["rate"] as? Number)?.toDouble() ?: 1.0), result)
            "setVolume" -> {
                val session = cast?.sessionManager?.currentCastSession
                try {
                    session?.volume = ((map["volume"] as? Number)?.toDouble() ?: 0.5).coerceIn(0.0, 1.0)
                } catch (_: Exception) {
                }
                result.success(null)
                main.postDelayed({ emitStatus() }, 300)
            }
            "setTracks" -> {
                @Suppress("UNCHECKED_CAST")
                val ids = (map["ids"] as? List<Number> ?: emptyList()).map { it.toLong() }.toLongArray()
                pending(client?.setActiveMediaTracks(ids), result)
            }
            "setTextScale" -> {
                val style = captionStyle((map["scale"] as? Number)?.toFloat() ?: 1f)
                pending(client?.setTextTrackStyle(style), result)
            }
            "status" -> {
                emitDevices(); emitSession(); emitStatus(); result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun pending(p: com.google.android.gms.common.api.PendingResult<*>?, result: MethodChannel.Result) {
        if (p == null) {
            result.error("no_session", "Not casting", null)
            return
        }
        p.setResultCallback { r ->
            val ok = (r as? com.google.android.gms.common.api.Result)?.status?.isSuccess ?: true
            if (ok) result.success(null) else result.error("cast_failed", "The TV refused", null)
        }
    }

    private fun init(result: MethodChannel.Result) {
        if (cast != null) {
            result.success(true)
            return
        }
        CastContext.getSharedInstance(app, Executors.newSingleThreadExecutor())
            .addOnSuccessListener { context ->
                main.post {
                    cast = context
                    router = MediaRouter.getInstance(app)
                    selector = context.mergedSelector
                        ?: MediaRouteSelector.Builder()
                            .addControlCategory(
                                CastMediaControlIntent.categoryForCast(
                                    CastMediaControlIntent.DEFAULT_MEDIA_RECEIVER_APPLICATION_ID,
                                ),
                            )
                            .build()
                    context.sessionManager.addSessionManagerListener(sessionListener, CastSession::class.java)
                    // Low-power discovery while the watch page is open, so the
                    // cast button appears when a TV is on the Wi-Fi (flags 0
                    // finds nothing on most phones: nobody asked for a search).
                    router?.addCallback(
                        selector!!, routerCallback, MediaRouter.CALLBACK_FLAG_REQUEST_DISCOVERY,
                    )
                    context.sessionManager.currentCastSession?.let { if (it.isConnected) connected(it) }
                    emitDevices()
                    result.success(true)
                }
            }
            .addOnFailureListener { e ->
                main.post { result.success(false) }
                emit(mapOf("type" to "error", "message" to (e.message ?: "Cast unavailable")))
            }
    }

    private var discovering = true

    /// Background discovery on while a watch page is open, off otherwise
    /// (a live session keeps working: it is the session manager's, not this).
    private fun discover(on: Boolean) {
        val r = router ?: return
        val s = selector ?: return
        if (on == discovering) return
        discovering = on
        if (scanning) return
        r.removeCallback(routerCallback)
        if (on) r.addCallback(s, routerCallback, MediaRouter.CALLBACK_FLAG_REQUEST_DISCOVERY)
        else r.addCallback(s, routerCallback, 0)
    }

    private fun scan(on: Boolean) {
        val r = router ?: return
        val s = selector ?: return
        if (on == scanning) return
        scanning = on
        r.removeCallback(routerCallback)
        r.addCallback(
            s, routerCallback,
            when {
                on -> MediaRouter.CALLBACK_FLAG_PERFORM_ACTIVE_SCAN or MediaRouter.CALLBACK_FLAG_REQUEST_DISCOVERY
                discovering -> MediaRouter.CALLBACK_FLAG_REQUEST_DISCOVERY
                else -> 0
            },
        )
        emitDevices()
    }

    private fun emitDevices() {
        val r = router ?: return
        val s = selector ?: return
        val list = r.routes
            .filter { !it.isDefault && it.isEnabled && it.matchesSelector(s) }
            // Speakers and speaker groups ("Google Cast Group") take the
            // sound and drop the picture, so an episode cast to one plays
            // audio only. Only screens are offered; a route the SDK cannot
            // describe is kept.
            .filter {
                CastDevice.getFromBundle(it.extras)
                    ?.hasCapability(CastDevice.CAPABILITY_VIDEO_OUT) != false
            }
            .map {
                mapOf(
                    "id" to it.id,
                    "name" to it.name,
                    "description" to (it.description ?: ""),
                    "selected" to it.isSelected,
                )
            }
        emit(mapOf("type" to "devices", "devices" to list))
    }

    private fun setSession(state: String, session: CastSession?) {
        sessionState = state
        sessionDevice = session?.castDevice?.friendlyName ?: sessionDevice
        emitSession()
    }

    private fun connected(session: CastSession) {
        client?.unregisterCallback(mediaCallback)
        client?.removeProgressListener(progressListener)
        client = session.remoteMediaClient
        client?.registerCallback(mediaCallback)
        client?.addProgressListener(progressListener, PROGRESS_MS)
        holdLocks(true)
        setSession("connected", session)
        emitStatus()
    }

    private fun ended(state: String) {
        client?.unregisterCallback(mediaCallback)
        client?.removeProgressListener(progressListener)
        client = null
        holdLocks(false)
        sessionState = state
        emitSession()
        sessionDevice = null
        sessionState = "none"
        emitSession()
    }

    private fun emitSession() {
        emit(mapOf("type" to "session", "state" to sessionState, "device" to sessionDevice))
    }

    private fun load(map: Map<String, Any?>, result: MethodChannel.Result) {
        val c = client
        if (c == null) {
            result.error("no_session", "Not casting", null)
            return
        }
        val meta = MediaMetadata(MediaMetadata.MEDIA_TYPE_TV_SHOW).apply {
            putString(MediaMetadata.KEY_TITLE, map["title"] as? String ?: "")
            putString(MediaMetadata.KEY_SERIES_TITLE, map["series"] as? String ?: "")
            putString(MediaMetadata.KEY_SUBTITLE, map["subtitle"] as? String ?: "")
            (map["poster"] as? String)?.takeIf { it.isNotEmpty() }?.let {
                addImage(WebImage(Uri.parse(it)))
            }
        }
        @Suppress("UNCHECKED_CAST")
        val subs = map["subtitles"] as? List<Map<String, Any?>> ?: emptyList()
        val tracks = subs.mapIndexed { i, s ->
            MediaTrack.Builder((i + 1).toLong(), MediaTrack.TYPE_TEXT)
                .setName(s["label"] as? String ?: "Subtitles")
                .setSubtype(MediaTrack.SUBTYPE_SUBTITLES)
                .setContentId(s["url"] as? String ?: "")
                .setContentType("text/vtt")
                .setLanguage(s["lang"] as? String ?: "und")
                .build()
        }
        val hls = map["hls"] as? Boolean ?: true
        val info = MediaInfo.Builder(map["url"] as? String ?: "")
            .setStreamType(MediaInfo.STREAM_TYPE_BUFFERED)
            .setContentType(if (hls) "application/x-mpegurl" else "video/mp4")
            .setMetadata(meta)
            .setMediaTracks(tracks)
            .setTextTrackStyle(captionStyle((map["textScale"] as? Number)?.toFloat() ?: 1.1f))
            .apply {
                if (hls) {
                    setHlsSegmentFormat(HlsSegmentFormat.TS)
                    setHlsVideoSegmentFormat(HlsVideoSegmentFormat.MPEG2_TS)
                }
            }
            .build()
        val active = (map["activeSubtitle"] as? Number)?.toLong()
        val request = MediaLoadRequestData.Builder()
            .setMediaInfo(info)
            .setAutoplay(true)
            .setCurrentTime(((map["startMs"] as? Number)?.toLong() ?: 0L))
            .setPlaybackRate((map["rate"] as? Number)?.toDouble() ?: 1.0)
            .apply { if (active != null && active > 0) setActiveTrackIds(longArrayOf(active)) }
            .build()
        c.load(request).setResultCallback { r ->
            if (r.status.isSuccess) {
                result.success(true)
            } else {
                result.error("load_failed", "The TV could not play this stream (${r.status.statusCode})", null)
            }
        }
    }

    /**
     * Subtitles on the TV as streaming apps draw them: plain white sans-serif
     * text with a soft black shadow, no box behind it and no window. Built
     * fresh, not from the phone's caption settings, whose box or colours
     * would otherwise follow onto the TV.
     */
    private fun captionStyle(scale: Float): TextTrackStyle = TextTrackStyle().apply {
        fontScale = scale
        foregroundColor = 0xFFFFFFFF.toInt()
        backgroundColor = 0x00000000
        windowType = TextTrackStyle.WINDOW_TYPE_NONE
        windowColor = 0x00000000
        edgeType = TextTrackStyle.EDGE_TYPE_DROP_SHADOW
        edgeColor = 0xFF000000.toInt()
        fontGenericFamily = TextTrackStyle.FONT_FAMILY_SANS_SERIF
        fontStyle = TextTrackStyle.FONT_STYLE_BOLD
    }

    private fun emitStatus() {
        val c = client ?: return
        val status = c.mediaStatus
        val session = cast?.sessionManager?.currentCastSession
        val tracks = (c.mediaInfo?.mediaTracks ?: emptyList()).map {
            mapOf(
                "id" to it.id,
                "type" to when (it.type) {
                    MediaTrack.TYPE_AUDIO -> "audio"
                    MediaTrack.TYPE_TEXT -> "text"
                    MediaTrack.TYPE_VIDEO -> "video"
                    else -> "other"
                },
                "name" to (it.name ?: ""),
                "lang" to (it.language ?: ""),
            )
        }
        emit(
            mapOf(
                "type" to "status",
                "player" to when (status?.playerState) {
                    MediaStatus.PLAYER_STATE_PLAYING -> "playing"
                    MediaStatus.PLAYER_STATE_PAUSED -> "paused"
                    MediaStatus.PLAYER_STATE_BUFFERING -> "buffering"
                    MediaStatus.PLAYER_STATE_LOADING -> "loading"
                    MediaStatus.PLAYER_STATE_IDLE -> "idle"
                    else -> "unknown"
                },
                "idleReason" to when (status?.idleReason) {
                    MediaStatus.IDLE_REASON_FINISHED -> "finished"
                    MediaStatus.IDLE_REASON_ERROR -> "error"
                    MediaStatus.IDLE_REASON_CANCELED -> "canceled"
                    MediaStatus.IDLE_REASON_INTERRUPTED -> "interrupted"
                    else -> "none"
                },
                "contentId" to (c.mediaInfo?.contentId ?: ""),
                "positionMs" to c.approximateStreamPosition,
                "durationMs" to c.streamDuration,
                "rate" to (status?.playbackRate ?: 1.0),
                "volume" to (session?.volume ?: 0.0),
                "muted" to (session?.isMute ?: false),
                "tracks" to tracks,
                "active" to (status?.activeTrackIds?.toList() ?: emptyList<Long>()),
            ),
        )
    }

    private fun holdLocks(on: Boolean) {
        try {
            if (on) {
                if (wifiLock == null) {
                    val wifi = app.getSystemService(Context.WIFI_SERVICE) as WifiManager
                    @Suppress("DEPRECATION")
                    wifiLock = wifi.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "mugenpro:cast")
                        .apply { setReferenceCounted(false); acquire() }
                }
                if (wakeLock == null) {
                    val power = app.getSystemService(Context.POWER_SERVICE) as PowerManager
                    wakeLock = power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "mugenpro:cast")
                        .apply { setReferenceCounted(false); acquire(6 * 60 * 60 * 1000L) }
                }
            } else {
                wifiLock?.let { if (it.isHeld) it.release() }
                wakeLock?.let { if (it.isHeld) it.release() }
                wifiLock = null
                wakeLock = null
            }
        } catch (_: Exception) {
        }
    }

    private fun emit(event: Map<String, Any?>) {
        main.post {
            try {
                sink?.success(event)
            } catch (_: Exception) {
            }
        }
    }
}
