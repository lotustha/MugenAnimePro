/// The player stack of the watch page, extracted so other pages can host
/// the exact same player (the party room composes it without the episode
/// list). Extraction only -- every widget here kept its body; the private
/// names simply went public ([WatchPlayer] was `WatchPlayer`, and so on).
library;

import 'package:suraj_anime/app/data/cast/cast_service.dart';
import 'package:suraj_anime/app/modules/cast/cast_ui.dart';
import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:suraj_anime/app/utils/auto_skip.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/utils/embed_rules.dart';
import 'package:suraj_anime/app/utils/orientation_policy.dart';
import 'package:suraj_anime/app/utils/player_failure.dart';
import 'package:suraj_anime/app/utils/safe_launch.dart';
import 'package:suraj_anime/app/utils/web_player_scripts.dart';
import 'package:suraj_anime/app/utils/webview_calls.dart';
import 'package:suraj_anime/app/utils/server_choice.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/theme/theme.dart';

import '../controllers/up_next_offer.dart';
import '../controllers/watch_anime_controller.dart';
import '../playback/audio_track_picker.dart';
import '../playback/native_player_controls.dart';
import '../playback/native_player_host_ui.dart';
import '../playback/player_format.dart';
import '../playback/player_servers.dart';
import '../playback/native_player_view.dart';
import '../player_ad_blocklist.dart';

/// The watch page's palette, shared with every view that composes the player.
const kWatchAccent = AppColors.hiAnime;
const kWatchDark = AppColors.background;
const kWatchSurface = AppColors.surface;

/// Minimal shell whose only job is to give the embed a parent frame.
String _iframeWrapperHtml(String embedUrl) {
  final safeUrl = embedUrl
      .replaceAll('&', '&amp;')
      .replaceAll('"', '&quot;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');
  return '''
<!DOCTYPE html>
<html>
<head>
<meta name="viewport" content="width=device-width, initial-scale=1.0, user-scalable=no">
<style>
  html,body{margin:0;padding:0;height:100%;background:#000;overflow:hidden}
  iframe{display:block;border:0;width:100%;height:100%}
</style>
</head>
<body>
<iframe src="$safeUrl"
        allow="autoplay; fullscreen; encrypted-media; picture-in-picture"
        allowfullscreen
        scrolling="no"></iframe>
</body>
</html>
''';
}

void _openExternal(String url) {
  openExternalUrl(url);
}

/// Back button and title, directly above the player.
///
/// Replaces the AppBar: same two functions, no fixed toolbar height, and it
/// keeps the back affordance where the eye already is rather than in a bar the
/// player has to make room for.
class PlayerChrome extends StatelessWidget {
  final WatchAnimeController controller;
  const PlayerChrome({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    // Returns bare content, NOT a Positioned.
    //
    // A Positioned is a ParentDataWidget for Stack and has to be the Stack's
    // direct child. It used to position itself here, which silently broke the
    // moment the caller wrapped it to fade it: the parent data had nowhere to
    // apply, and in a release build that fails quietly -- the buttons simply
    // stopped being drawn at all. Positioning belongs to whoever owns the
    // Stack.
    return Stack(
      children: [
        // The scrim is decoration and nothing else. It must sit BESIDE the
        // button rather than around it: an IgnorePointer wrapping both would
        // take the button down with it, and nesting an ignoring:false inside
        // an ignoring:true does not bring it back.
        IgnorePointer(
          child: Container(
            height: 84,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x99000000), Color(0x00000000)],
              ),
            ),
          ),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 44x44 minimum, and the icon is smaller than its target on
            // purpose — this sits over moving video, where a miss reads as
            // the button being dead rather than as a near miss.
            Semantics(
              button: true,
              label: 'Back',
              child: SizedBox(
                width: 48,
                height: 48,
                child: IconButton(
                  padding: EdgeInsets.zero,
                  tooltip: 'Back',
                  icon: const Icon(Icons.arrow_back,
                      color: Colors.white, size: 22),
                  // Navigator.maybePop, NOT Get.back(): Get.back() resolves
                  // to an unconditional NavigatorState.pop(), which skips
                  // PopScope.canPop/onPopInvokedWithResult entirely (only
                  // the system back gesture/button and
                  // Navigator.maybePop honour it). During an active party
                  // that let this on-screen arrow end the party with no
                  // "Leave the party?" confirm -- maybePop routes through
                  // the same PopScope the system back press already uses,
                  // so both entry points now hit the confirm identically.
                  onPressed: () => Navigator.maybePop(context),
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 15, right: 12),
                child: Text(
                  controller.mainAnime.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    // The video behind this can be any colour at all.
                    shadows: [
                      Shadow(color: Color(0xCC000000), blurRadius: 4),
                    ],
                  ),
                ),
              ),
            ),
            // Google Cast; invisible until a cast device is on the network.
            const CastButton(),
            PlayerOverflowMenu(controller: controller),
            // Fullscreen, mirroring Back across the player.
            //
            // Turning the phone used to be the only way to fill the screen,
            // which is undiscoverable and does nothing whatsoever with
            // rotation locked. It cannot be the embed's own fullscreen
            // either: the wrapped abyss players are cross-origin and never
            // report it. So this grows the Flutter player instead, and asks
            // for landscape on the way in.
            Obx(() {
              final on = controller.isAppFullscreen.value;
              return Semantics(
                button: true,
                label: on ? 'Exit fullscreen' : 'Fullscreen',
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    tooltip: on ? 'Exit fullscreen' : 'Fullscreen',
                    icon: Icon(
                      on
                          ? Icons.fullscreen_exit_rounded
                          : Icons.fullscreen_rounded,
                      color: Colors.white,
                      size: 24,
                      shadows: const [
                        Shadow(color: Color(0xCC000000), blurRadius: 4),
                      ],
                    ),
                    onPressed: controller.toggleAppFullscreen,
                  ),
                ),
              );
            }),
          ],
        ),
      ],
    );
  }
}

/// What the player's overflow menu can do.
enum PlayerMenuAction { previousEpisode, switchToWeb, switchToNative }

/// The player's overflow menu: `Previous episode` (native player only, when
/// there is one), and switching this episode between the native and the web
/// player. The switch is only for the episode on screen -- the Settings
/// preference is never touched.
class PlayerOverflowMenu extends StatelessWidget {
  final WatchAnimeController controller;
  const PlayerOverflowMenu({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final onNative = controller.nativePlayer.value != null;
      // Read for its reactivity: the server can change under the menu.
      controller.currentSelectedServer.value;
      if (!onNative && !controller.canSwitchToNative) {
        return const SizedBox.shrink();
      }
      final previous =
          onNative && controller.previousPlayingEpisode.value != null;
      return SizedBox(
        width: 44,
        height: 48,
        child: PopupMenuButton<PlayerMenuAction>(
          tooltip: 'More',
          padding: EdgeInsets.zero,
          color: kWatchSurface,
          icon: const Icon(
            Icons.more_vert_rounded,
            color: Colors.white,
            size: 22,
            shadows: [Shadow(color: Color(0xCC000000), blurRadius: 4)],
          ),
          onOpened: controller.revealChrome,
          onSelected: (action) {
            switch (action) {
              case PlayerMenuAction.previousEpisode:
                controller.playPreviousEpisode();
              case PlayerMenuAction.switchToWeb:
                controller.switchToWebPlayer();
              case PlayerMenuAction.switchToNative:
                controller.switchToNativePlayer();
            }
          },
          itemBuilder: (_) => [
            if (previous)
              const PopupMenuItem<PlayerMenuAction>(
                value: PlayerMenuAction.previousEpisode,
                child: Text(
                  'Previous episode',
                  style: TextStyle(color: AppColors.text),
                ),
              ),
            PopupMenuItem<PlayerMenuAction>(
              value: onNative
                  ? PlayerMenuAction.switchToWeb
                  : PlayerMenuAction.switchToNative,
              child: Text(
                onNative ? 'Switch to web player' : 'Switch to native player',
                style: const TextStyle(color: AppColors.text),
              ),
            ),
          ],
        ),
      );
    });
  }
}

/// The video player and everything drawn over it: the webview, the
/// back/title/fullscreen chrome, the crash panel and the up-next card.
/// Sized by [widthOverride]/[heightOverride] when given, 16:9 otherwise.
class WatchPlayer extends StatelessWidget {
  final WatchAnimeController controller;

  /// Height to draw at. Fullscreen this is the whole window; in the two-pane
  /// layout it is capped so the title, nav and conversation below it still fit;
  /// upright it is the 16:9 the width implies.
  final double? heightOverride;

  /// Width to draw at, when the pane is narrower than the window.
  final double? widthOverride;

  const WatchPlayer({
    super.key,
    required this.controller,
    this.heightOverride,
    this.widthOverride,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final width = widthOverride ?? constraints.maxWidth;
      final height = heightOverride ?? width * 9 / 16;

      return SizedBox(
        // Keyed so the comments sheet can measure where the video ends and
        // stop there instead of covering it.
        key: controller.playerKey,
        width: width,
        height: height,
        child: Stack(fit: StackFit.expand, children: [
          Obx(() {
            // On the TV: the casting card stands where the video was.
            if (controller.castingHere) {
              return CastingCard(controller: controller);
            }
            final src = controller.currentPlayingEpisodeVideoSource.value;
            // The native player when this episode resolved to a direct stream;
            // the web player otherwise, and whenever native gives up.
            final native = controller.nativePlayer.value;

            // playerAreaFor owns the order of these tests -- in particular that
            // a failure is shown before the source is even looked at, and that
            // it does not take a native player off the screen. See there.
            switch (playerAreaFor(
              loading: controller.loadingVideo.value,
              failed: controller.playerCrashed.value,
              nativeOnScreen: native != null,
              link: src?.link,
            )) {
              case PlayerArea.loading:
                // The white 2 dp ring, as the native player draws it. Red here
                // read as a thin red bar before the video on a black frame.
                // Pure black: this is the video frame, not a page surface.
                return const ColoredBox(
                  color: Colors.black,
                  child: Center(child: PlayerLoadingRing()),
                );
              case PlayerArea.failed:
                return PlayerCrashedPanel(controller: controller);
              case PlayerArea.empty:
                // The empty video frame: black, with white drawn on it as the
                // player's own controls are.
                return const ColoredBox(
                  color: Colors.black,
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.play_circle_outline,
                            color: AppColors.text, size: 56),
                        SizedBox(height: 8),
                        Text('Select an episode',
                            style: TextStyle(color: Colors.white54)),
                      ],
                    ),
                  ),
                );
              case PlayerArea.video:
                break;
            }

            // PlayerArea.video is only returned for a non-empty link.
            final rawLink = src!.link!;
            final playerUrl = src.type == 'iframe'
                ? '$rawLink${rawLink.contains('?') ? '&' : '?'}autoPlay=1&oa=1&asi=0'
                : rawLink;
            final wrapped = src.type == 'iframe' && needsIframeWrapper(rawLink);
            final referer = controller.hindiReferer;

            return Stack(
              fit: StackFit.expand,
              children: [
                if (native != null)
                  // Its own Obx: the episode line and fullscreen flag change
                  // without the rest of the player stack rebuilding.
                  Obx(() => NativePlayerView(
                        key: ObjectKey(native),
                        player: native,
                        // The overlay draws its own top bar (back, title,
                        // its own buttons), so PlayerChrome stays off it.
                        hostUi: NativePlayerHostUi(
                          title: controller.mainAnime.title,
                          episodeLine: formatEpisodeLine(
                              controller.currentPlayingEpisode.value),
                          // maybePop, not Get.back(): the party's leave
                          // confirm -- see the note in PlayerChrome.
                          onBack: () => Navigator.maybePop(context),
                          fullscreen: controller.isAppFullscreen.value,
                          onToggleFullscreen: controller.toggleAppFullscreen,
                          onSwitchToWeb: controller.switchToWebPlayer,
                          servers: playerServerChoices(
                              controller.currentPlayEpisodeInfo.value),
                          selectedServerId:
                              controller.currentSelectedServer.value.id,
                          onSelectServer: controller.onServerSelected,
                          serverNote: controller.noHindiAudioNote,
                          audio: controller.currentAudio,
                          onSelectAudio: offersSubAndDub(
                                  controller.currentPlayEpisodeInfo.value)
                              ? controller.selectAudio
                              : null,
                          // Read here so it follows episode, season and
                          // filler changes.
                          onNextEpisode: controller.nextUp == null
                              ? null
                              : controller.playNextEpisode,
                          onPreviousEpisode:
                              controller.previousPlayingEpisode.value == null
                                  ? null
                                  : controller.playPreviousEpisode,
                          onCast: CastService.to.available
                              ? () => showCastDevicePicker(context)
                              : null,
                        ),
                        // The controls come and go with the page's chrome.
                        controlsVisible: controller.chromeVisible,
                        onToggleControls: controller.toggleChrome,
                        onInteract: controller.revealChrome,
                      ))
                else
                  PlayerWebView(
                    controller: controller,
                    // The generation suffix is what makes a renderer-death
                    // reload build a genuinely new webview rather than reusing
                    // the dead one.
                    webViewKey: ValueKey(
                        '$rawLink#${controller.playerGeneration.value}'),
                    playerUrl: playerUrl,
                    wrapped: wrapped,
                    referer: referer,
                  ),
                // Back and title, over the video rather than in a bar above it.
                //
                // The bar cost a permanent 48pt strip on a screen whose whole point
                // is a 16:9 frame, to carry one button and a title. Over the player
                // it costs nothing, and every streaming app puts it here — the top
                // corners are where embedded players leave room, their own controls
                // being centre and bottom.
                //
                // Suppressed while fullscreen for the same reason as the up-next
                // card: the webview's video layer sits above the Flutter surface,
                // so nothing drawn here would be visible.
                // Touching the video anywhere brings the chrome back.
                //
                // A Listener, NOT a GestureDetector. onTap has to win the gesture
                // arena, and the webview's platform view claims the tap first --
                // so the first version of this never fired and the buttons, once
                // faded, never returned. A Listener reports the raw pointer the
                // moment hit testing reaches it, with no arena to lose.
                //
                // Translucent, and painted below the chrome: the embed keeps
                // receiving the same touch for its own controls, and the buttons
                // above stay tappable.
                //
                // Web only: the native player's own tap toggles the chrome, and
                // a reveal on every pointer-down would undo each hide.
                if (native == null)
                  Positioned.fill(
                    child: Listener(
                      behavior: HitTestBehavior.translucent,
                      onPointerDown: (_) => controller.revealChrome(),
                    ),
                  ),
                // A free viewer tapped another episode and its servers are being
                // asked for before the unlock prompt. This episode keeps playing
                // under the veil, on whichever player has it -- they may still
                // turn the unlock down -- but the tap has to be seen to have
                // landed.
                //
                // Its own Obx for the same reason as the chrome below: the flag
                // flips twice per tap and must not rebuild the player under it.
                // The ring is the one the loading frame draws.
                Positioned.fill(
                  child: Obx(
                    () => controller.checkingEpisode.value
                        ? const IgnorePointer(
                            child: ColoredBox(
                              color: Color(0x8A000000),
                              child: Center(child: PlayerLoadingRing()),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ),
                // Web only: the native overlay has its own top bar.
                if (native == null && !controller.isFullscreen.value)
                  // Faded rather than removed: AnimatedOpacity keeps the buttons
                  // in the tree, so nothing below them is renumbered when they
                  // go. IgnorePointer stops an invisible button swallowing the
                  // touch meant to bring it back.
                  //
                  // The Positioned stays OUT here as the Stack's direct child --
                  // see the note in PlayerChrome.
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    // Its OWN Obx, deliberately.
                    //
                    // chromeVisible flips twice every time the buttons come and
                    // go. Read from the player's outer Obx it rebuilt the whole
                    // player subtree -- webview widget included -- for what is
                    // only ever a change of opacity on two icons.
                    child: Obx(
                      () => AnimatedOpacity(
                        opacity: controller.chromeVisible.value ? 1 : 0,
                        duration: const Duration(milliseconds: 220),
                        child: IgnorePointer(
                          ignoring: !controller.chromeVisible.value,
                          child: PlayerChrome(controller: controller),
                        ),
                      ),
                    ),
                  ),
                // Up after every episode that has a successor. It counts down
                // and plays by itself when no unlock prompt or ad is due, and
                // waits for a tap otherwise (WatchAnimeController.onEpisodeFinished).
                //
                // Suppressed while the web player is fullscreen: the webview's
                // fullscreen video sits above the Flutter surface, so this card
                // would be invisible there. The in-page button injected by
                // syncInPageUpNext covers that case. The native player is all
                // Flutter, so it shows this card windowed and fullscreen alike.
                UpNextSlot(
                  next: controller.upNextPrompt,
                  secondsLeft: controller.upNextSecondsLeft,
                  hidden: () =>
                      controller.nativePlayer.value == null &&
                      controller.isFullscreen.value,
                  onRoute: controller.attachPlayerRoute,
                  onPlay: () => controller.playUpNext(),
                  onDismiss: controller.dismissUpNext,
                ),
              ],
            );
          }),
          // A TV was picked and has not answered yet: its status stands
          // over the (already paused) player. The player stays where it
          // is in the tree, so a connection that fails leaves it intact.
          Obx(() => controller.castStarting
              ? CastConnectingCard(poster: controller.shortAnimeDetail.imageUrl)
              : const SizedBox.shrink()),
        ]),
      );
    });
  }
}

/// Headers for a direct (non-wrapped) embed load.
///
/// Referer only. `Origin` was sent alongside it and was worth 500s:
/// as-cdn26.top answers `500 Internal Server Error` to any request carrying an
/// Origin header -- reproducibly, three for three -- and returns 200 the moment
/// it is dropped. That took out every episode whose only server is an as-cdn
/// host: reported on "I Became a Legend After My 10 Year-Long Last Stand"
/// episodes 3-5, which showed a white nginx error page inside the player.
///
/// Nothing needed it. The hosts that care about framing are the abyss ones, and
/// they are iframe-wrapped (see [needsIframeWrapper]) so they never receive
/// these headers at all; asked directly they answer 200 with no headers
/// whatsoever. The referer-gated hosts gate on Referer, which stays.
Map<String, String> playerHeaders(String referer) => {
      'User-Agent': PlayerWebView.desktopUa,
      // From the server config, so it follows the source site without a release.
      'Referer': referer,
    };

/// Scripts the player's web view runs in a page before the page's own.
///
/// Wrapped embeds only, and only [abyssGateJs]. Document start, every frame:
/// the player sits in the wrapper's cross-origin iframe, out of reach of
/// evaluateJavascript. A direct embed gets none; its `<video>` is reached from
/// onLoadStop instead.
UnmodifiableListView<UserScript>? playerUserScripts({required bool wrapped}) {
  if (!wrapped) return null;
  return UnmodifiableListView([
    UserScript(
      source: abyssGateJs,
      injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
      forMainFrameOnly: false,
    ),
  ]);
}

/// Error types that mean *this host* is unusable.
///
/// Deliberately excludes TIMEOUT, NOT_CONNECTED_TO_INTERNET and
/// NETWORK_CONNECTION_LOST: those describe the viewer's connection, not the
/// server, and treating them as a dead host would march through every server in
/// the list on one flaky train journey and then declare the episode unavailable.
bool isDeadHostError(WebResourceErrorType? type) =>
    type == WebResourceErrorType.HOST_LOOKUP ||
    type == WebResourceErrorType.CANNOT_CONNECT_TO_HOST ||
    type == WebResourceErrorType.FAILED_SSL_HANDSHAKE;

/// Statuses that mean this host will not serve this episode: refused (403),
/// gone (404/410), or broken on their side (5xx).
bool isDeadHostStatus(int status) =>
    status == 403 || status == 404 || status == 410 || status >= 500;

class PlayerWebView extends StatelessWidget {
  final WatchAnimeController controller;
  final Key webViewKey;
  final String playerUrl;
  final bool wrapped;
  final String referer;

  const PlayerWebView({
    super.key,
    required this.controller,
    required this.webViewKey,
    required this.playerUrl,
    required this.wrapped,
    required this.referer,
  });

  static const desktopUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/133.0.0.0 Safari/537.36';

  @override
  Widget build(BuildContext context) {
    return InAppWebView(
      key: webViewKey,
      initialUserScripts: playerUserScripts(wrapped: wrapped),
      onWebViewCreated: (wvc) {
        controller.webViewController = wvc;
        wvc.addJavaScriptHandler(
          handlerName: 'onProgressUpdate',
          callback: (args) {
            if (args.length == 2 && args[0] is num && args[1] is num) {
              final position = (args[0] as num).toDouble();
              final d = (args[1] as num).toDouble();
              if (d > 0) {
                // The seconds travel alongside the fraction now. The fraction
                // is the resume point; the seconds are what the comment card
                // anchors to, and dividing them away here is what used to make
                // a timecoded comment impossible.
                controller.updateWatchProgress(position / d,
                    positionSeconds: position);
                // A handover from the built-in player resumes here; and a
                // web video that plays ends any background retry for it.
                controller.onWebProgress(positionSeconds: position);
              }
            }
          },
        );
        // The viewer picked an audio track in the page's own menu: the
        // session's pick from now on, for this player and the built-in one
        // (see webAudioPreferenceJs).
        wvc.addJavaScriptHandler(
          handlerName: 'onAudioPicked',
          callback: (args) {
            final language = args.isNotEmpty ? args[0]?.toString() : null;
            final label = args.length > 1 ? args[1]?.toString() ?? '' : '';
            noteViewerAudioPick(
                AudioPick(language: audioLanguageCode(language), label: label));
          },
        );
        // Pause/play mirror for the party follow engine. Wrapped embeds
        // never fire it (the probe below never injects into their
        // cross-origin iframe) -- isPaused stays false there, and canSeek is
        // false, so the policy never acts on the stale value.
        wvc.addJavaScriptHandler(
          handlerName: 'onPlaybackState',
          callback: (args) => controller
              .onPlaybackStateChanged(args.isNotEmpty && args[0] == true),
        );
      },
      onLoadStop: (wvc, _) async {
        wvc.addJavaScriptHandler(
          handlerName: 'onVideoEnded',
          // Rolls into the next season when this was a season's last episode,
          // and raises the up-next card instead of jumping for ad-supported
          // viewers. See WatchAnimeController.onEpisodeFinished.
          callback: (_) => controller.onEpisodeFinished(),
        );
        // Tapped on the buttons injected into the page for fullscreen
        // playback: Play, and Not now. See
        // WatchAnimeController.syncInPageUpNext.
        wvc.addJavaScriptHandler(
          handlerName: kUpNextTapHandler,
          callback: (_) => controller.playUpNext(),
        );
        wvc.addJavaScriptHandler(
          handlerName: kUpNextDismissHandler,
          callback: (_) => controller.dismissUpNext(),
        );
        wvc.addJavaScriptHandler(
          handlerName: 'onAutoSkipped',
          callback: (args) => controller.noteAutoSkipped(
              args.isNotEmpty ? args[0].toString() : 'Skipped'),
        );
        // Wrapped embeds keep the <video> inside a cross-origin iframe, so
        // this probe can never reach it — injecting would just leave a
        // 500ms interval spinning for the whole session. Progress and
        // auto-next are unavailable for those hosts; stream/subtitle
        // sniffing in onLoadResource still works, since that is
        // webview-level and sees every frame.
        if (wrapped) return;
        // quietWebViewCall, not a bare await: advancing an episode or
        // switching server disposes this webview, and everything below runs
        // after an await on a controller that may no longer have a platform
        // side. See lib/app/utils/webview_calls.dart.
        await quietWebViewCall(() => wvc.evaluateJavascript(source: '''
              (function(){
                const t=setInterval(()=>{
                  const v=document.querySelector('video');
                  if(v){
                    clearInterval(t);
                    v.addEventListener('ended',()=>window.flutter_inappwebview?.callHandler('onVideoEnded'));
                    v.addEventListener('timeupdate',()=>window.flutter_inappwebview?.callHandler('onProgressUpdate',v.currentTime,v.duration));
                    v.addEventListener('pause',()=>window.flutter_inappwebview?.callHandler('onPlaybackState',true));
                    v.addEventListener('play',()=>window.flutter_inappwebview?.callHandler('onPlaybackState',false));
                  }
                },500);
              })();
            '''));
        // A handover from the built-in player (a switch, or its failure mid-
        // episode): started at its second by us, not left to the page,
        // which on a phone only autostarts once it believes it is in view.
        final handover = controller.pendingWebHandover;
        if (handover != null) {
          await quietWebViewCall(
              () => wvc.evaluateJavascript(source: webHandoverJs(handover)));
        }
        // Hindi first on a multi-audio stream, as in the built-in player.
        await quietWebViewCall(() => wvc.evaluateJavascript(
            source: webAudioPreferenceJs(sessionPick: sessionAudioPick)));
        // Same reach as the probe above: only a direct embed's own buttons.
        await quietWebViewCall(() => wvc.evaluateJavascript(
            source: autoSkipProbeJs(enabled: controller.autoSkip.value)));
      },
      // MUST stay registered. flutter_inappwebview reports `true` to
      // WebViewClient.onRenderProcessGone only when this callback exists; with
      // no handler it returns `false` and Android kills the entire app process,
      // throwing the viewer out to the launcher mid-episode. See
      // WatchAnimeController.notePlayerRenderProcessGone.
      onRenderProcessGone: (_, __) => controller.notePlayerRenderProcessGone(),
      // A host that cannot be reached retires that server and moves on. Without
      // this the webview just renders Chrome's error page inside the player and
      // the app carries on believing the episode is playing.
      onReceivedError: (_, request, error) {
        if (!isPlayerFrame(request, playerUrl)) return;
        if (!isDeadHostError(error.type)) return;
        controller.notePlayerLoadFailed(request.url.toString());
      },
      // The other way an embed host dies: it still resolves, but refuses to
      // serve this episode -- a referer gate turning into a 403, or the video
      // being pulled and returning 404/410.
      onReceivedHttpError: (_, request, response) {
        if (!isPlayerFrame(request, playerUrl)) return;
        final status = response.statusCode ?? 0;
        if (!isDeadHostStatus(status)) return;
        controller.notePlayerLoadFailed(request.url.toString());
      },
      onLoadResource: (_, load) {
        final url = load.url.toString();
        if (url.endsWith('.m3u8')) controller.streamLinks.add(url);
        if ((url.contains('.vtt') || url.contains('.srt')) &&
            !controller.streamSubtitle.contains(url)) {
          controller.streamSubtitle.add(url);
        }
      },
      onEnterFullscreen: (_) {
        // setFullscreen, not the flag directly: it also re-draws the in-page
        // "next episode" button, which is the only one visible over the
        // webview's fullscreen video layer.
        controller.setFullscreen(true);
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
        // The one place in the app that asks for landscape.
        allowFullscreenRotation();
      },
      onExitFullscreen: (_) {
        controller.setFullscreen(false);
        // Auto-advance hands the layout to app fullscreen before leaving the
        // page's (fullscreenHandoffForSwitch); that layout is sideways and
        // immersive on purpose, so do not undo it here.
        if (controller.isAppFullscreen.value) return;
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
        applyRestingOrientation();
      },
      shouldOverrideUrlLoading: (_, action) async {
        final url = action.request.url?.toString() ?? '';
        if (isMegaUrl(url)) {
          _openExternal(url);
          return NavigationActionPolicy.CANCEL;
        }
        // The wrapper's <iframe> load is itself a navigation, so a blanket
        // CANCEL would leave the player empty. Permit requests to the embed
        // provider only; ad popups and hotlink bounces go to other hosts
        // and stay blocked, as before.
        if (wrapped && sameHost(url, playerUrl)) {
          return NavigationActionPolicy.ALLOW;
        }
        return NavigationActionPolicy.CANCEL;
      },
      // Embed iframes need the autoPlay query suffix; raw media URLs
      // (HLS / direct MP4 from /downloadLoadLinks) must be loaded as-is
      // or the player path becomes invalid.
      initialUrlRequest: wrapped
          ? null
          : URLRequest(
              url: WebUri(playerUrl),
              headers: playerHeaders(referer),
            ),
      // Guarded embed hosts get a wrapper document instead of a direct
      // navigation. baseUrl is what the iframe request reports as its
      // Referer/Origin, so the server-configured value still applies.
      initialData: wrapped
          ? InAppWebViewInitialData(
              data: _iframeWrapperHtml(playerUrl),
              mimeType: 'text/html',
              encoding: 'utf-8',
              baseUrl: WebUri(referer),
            )
          : null,
      initialSettings: InAppWebViewSettings(
        mediaPlaybackRequiresUserGesture: false,
        allowsInlineMediaPlayback: true,
        // Virtual display, not hybrid composition.
        //
        // Hybrid composition renders a platform view through FlutterImageView,
        // and FlutterImageView.acquireLatestImage is one of the top ANRs in
        // Play vitals -- alongside an fml::KillProcess() SIGABRT and a stall in
        // Impeller's GL present. All three are the platform-view surface path,
        // which a rotation tears down and rebuilds, and which viewers feel as
        // the player lagging when the screen turns.
        //
        // Turning Impeller off would have been the smaller change and is not
        // available: the EnableImpeller manifest opt-out reaches the merged
        // manifest and the engine selects Impeller regardless on Flutter 3.47.
        //
        // The tradeoff is real -- virtual display is the older path and handles
        // text input and some gestures less well -- which is survivable for a
        // surface whose whole job is playing a video.
        useHybridComposition: false,
        allowBackgroundAudioPlaying: true,
        javaScriptEnabled: true,
        limitsNavigationsToAppBoundDomains: true,
        // Ad/tracker subresources never reach the renderer. Navigation-level
        // popups were already cancelled in shouldOverrideUrlLoading, but the
        // embed page's ad *scripts* still loaded and ran — and on 2–4GB
        // devices that renderer load is what stalls the compositor on the
        // main thread (the top ANR cluster in Play vitals / Crashlytics).
        contentBlockers: buildPlayerContentBlockers(),
      ),
    );
  }
}

/// Shown in place of the player when it cannot show a video, with the reason.
///
/// It started as the renderer-crash panel and then became the landing place
/// for every other failure too, still saying "ran out of memory" and offering
/// to reload -- which, for an episode with no servers, reloaded the previous
/// episode. The reason and what the button does now come from
/// [WatchAnimeController.playerFailure]; the layout is unchanged.
class PlayerCrashedPanel extends StatelessWidget {
  final WatchAnimeController controller;
  const PlayerCrashedPanel({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final copy = playerFailureCopy(
          controller.playerFailure.value ?? PlayerFailure.rendererCrashed);
      // Drawn in the video frame: black, with white text on it.
      return ColoredBox(
        color: Colors.black,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.refresh, color: AppColors.text, size: 40),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text(
                  copy.message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ),
              const SizedBox(height: 10),
              TextButton(
                onPressed: copy.reloadsPlayer
                    ? controller.reloadPlayer
                    : controller.retryEpisode,
                style: TextButton.styleFrom(
                  backgroundColor: AppColors.action,
                  foregroundColor: AppColors.onAction,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                ),
                child: Text(copy.action,
                    style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ),
      );
    });
  }
}

/// Where the player draws the up-next card: nothing until an episode ends,
/// then [UpNextCard] with the page's count.
///
/// Its own widget and its own Obx. The count changes every second; read from
/// the player's outer Obx each tick would rebuild the whole player subtree,
/// webview included.
class UpNextSlot extends StatelessWidget {
  const UpNextSlot({
    super.key,
    required this.next,
    required this.secondsLeft,
    required this.onPlay,
    required this.onDismiss,
    this.hidden,
    this.onRoute,
  });

  /// What the card offers; null while there is no card.
  final Rxn<UpNext> next;

  /// Seconds before [next] plays by itself; null while it waits for a tap.
  final RxnInt secondsLeft;

  final VoidCallback onPlay;
  final VoidCallback onDismiss;

  /// True while the card could not be seen and so is not drawn: the web
  /// player's HTML5 fullscreen, where the page's own buttons stand in for it.
  /// Called inside the Obx, so reactive values it reads are followed.
  final bool Function()? hidden;

  /// Handed the route the player is on, so the page can tell when a dialog
  /// or a sheet is open over it (`upNextOnHold`).
  final void Function(ModalRoute<dynamic>? route)? onRoute;

  @override
  Widget build(BuildContext context) {
    onRoute?.call(ModalRoute.of(context));
    return Obx(() {
      final target = next.value;
      if (target == null || (hidden?.call() ?? false)) {
        return const SizedBox.shrink();
      }
      return UpNextCard(
        next: target,
        secondsLeft: secondsLeft.value,
        onPlay: onPlay,
        onDismiss: onDismiss,
      );
    });
  }
}

/// Below this box height the card gives up some of its padding.
///
/// The card is drawn inside the player box, which is 16:9 of the screen's
/// width: 202 high on a 360 dp phone, 231 on a 411 dp one. At full padding a
/// two-line title already filled that; the buttons have to stay inside it.
const double kUpNextTightHeight = 240;

/// Below this the box cannot hold even the buttons under a line of text, so
/// the whole card scrolls rather than overflow.
const double _kUpNextPinnedMinHeight = 132;

/// Offered when an episode ends and another follows.
///
/// With [secondsLeft] its heading reads `Next episode in n` over a bar filling
/// towards the moment the page plays [next] by itself; Play skips the wait and
/// Not now calls it off. The count itself belongs to the page (`UpNextOffer`).
///
/// Counting adds no height: the count takes the `UP NEXT` line and the bar
/// sits in the gap above the buttons. The buttons are outside the part that
/// scrolls, so however long the title, `Not now` stays inside the player box.
///
/// Without it the card only waits. That is the case whenever starting [next]
/// would raise the unlock dialog: the tap keeps the rewarded ad user-initiated
/// the way AdMob's User Choice policy asks, and stops the app from throwing a
/// dialog at someone who set the phone down.
///
/// A touch outside the card does nothing, and does not reach the player.
class UpNextCard extends StatelessWidget {
  final UpNext next;

  /// Plays [next] (the page's `playUpNext`).
  final VoidCallback onPlay;

  /// Closes the card without playing.
  final VoidCallback onDismiss;

  /// Seconds before [next] plays by itself; null while the card waits for a
  /// tap.
  final int? secondsLeft;

  /// What [secondsLeft] started from, for the progress bar.
  final int countdownFrom;

  const UpNextCard({
    super.key,
    required this.next,
    required this.onPlay,
    required this.onDismiss,
    this.secondsLeft,
    this.countdownFrom = kUpNextCountdownSeconds,
  });

  bool get _isSeasonJump => next.season != null;

  String get _label {
    final episode = next.episode;
    if (episode != null) {
      final number = episode.order != null ? 'Episode ${episode.order}' : null;
      final title = episode.title?.trim();
      return [
        if (number != null) number,
        if (title != null && title.isNotEmpty && title != number) title,
      ].join(' · ');
    }
    final season = next.season;
    final name = season?.title?.trim();
    if (name != null && name.isNotEmpty) return name;
    return 'Season ${season?.season ?? ''}'.trim();
  }

  /// The thin white bar under the text while the card counts.
  ///
  /// It fills across the second it stands for, so it moves steadily instead
  /// of jumping a tenth at a time: at 7 of 10 it runs from 0.3 to 0.4.
  Widget _countdownBar(int left) {
    final total = countdownFrom < 1 ? 1 : countdownFrom;
    final gone = ((total - left) / total).clamp(0.0, 1.0);
    final next = ((total - left + 1) / total).clamp(0.0, 1.0);
    // A fixed width: the indicator otherwise takes all it is offered and
    // would stretch the card to its maximum whenever it counts.
    return SizedBox(
      width: 180,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(1),
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: gone, end: next),
          duration: const Duration(seconds: 1),
          builder: (context, value, _) => LinearProgressIndicator(
            key: const ValueKey('upNextCountdownBar'),
            value: value,
            minHeight: 2,
            backgroundColor: AppColors.border,
            valueColor: const AlwaysStoppedAnimation<Color>(AppColors.text),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final left = secondsLeft;

    // The heading, the title and the season note: all that may scroll.
    final text = <Widget>[
      if (left == null)
        const Text(
          'UP NEXT',
          style: TextStyle(
            fontFamily: 'Mulish',
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.6,
            color: AppColors.textMuted,
          ),
        )
      else
        Text(
          upNextCountdownText(left),
          textAlign: TextAlign.center,
          maxLines: 1,
          style: const TextStyle(
            fontFamily: 'Mulish',
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: AppColors.text,
          ),
        ),
      const SizedBox(height: 6),
      Text(
        _label,
        textAlign: TextAlign.center,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontFamily: kDisplayFont,
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: AppColors.text,
        ),
      ),
      if (_isSeasonJump)
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Text(
            'Starts from the first episode',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Mulish',
              fontSize: 12,
              color: AppColors.textMuted,
            ),
          ),
        ),
    ];

    // 16 between the text and the buttons either way; the bar is drawn in it.
    final gap = left == null
        ? const SizedBox(height: 16)
        : Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: _countdownBar(left),
          );

    final buttons = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        TextButton(
          onPressed: onDismiss,
          style: TextButton.styleFrom(foregroundColor: AppColors.textMuted),
          child: const Text('Not now',
              style: TextStyle(
                  fontFamily: 'Mulish',
                  fontSize: 13,
                  fontWeight: FontWeight.w600)),
        ),
        const SizedBox(width: 8),
        TextButton.icon(
          onPressed: onPlay,
          icon: const Icon(Icons.play_arrow_rounded, size: 20),
          label: const Text('Play',
              style: TextStyle(
                  fontFamily: 'Mulish',
                  fontSize: 13,
                  fontWeight: FontWeight.w700)),
          style: TextButton.styleFrom(
            backgroundColor: AppColors.action,
            foregroundColor: AppColors.onAction,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          ),
        ),
      ],
    );

    // The scrim is over the video; the card on it is a page surface.
    return ColoredBox(
      color: const Color(0x99000000),
      child: LayoutBuilder(builder: (context, box) {
        final tight = box.maxHeight < kUpNextTightHeight;
        final pinned = box.maxHeight >= _kUpNextPinnedMinHeight;
        return Center(
          child: Padding(
            padding: EdgeInsets.all(tight ? 4 : 8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: Container(
                key: const ValueKey('upNextCard'),
                padding: EdgeInsets.symmetric(
                    horizontal: 20, vertical: tight ? 12 : 20),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: pinned
                    // Only the text gives way when the box is short. With
                    // the buttons inside the scroll view a long title pushed
                    // them below the edge of the player, where a viewer
                    // watching the count run had no `Not now` to press.
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: SingleChildScrollView(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: text,
                              ),
                            ),
                          ),
                          gap,
                          buttons,
                        ],
                      )
                    : SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [...text, gap, buttons],
                        ),
                      ),
              ),
            ),
          ),
        );
      }),
    );
  }
}
