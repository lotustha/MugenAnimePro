import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/theme/theme.dart';
import 'package:video_player/video_player.dart';

import 'device_levels.dart';
import 'native_playback_controller.dart';
import 'native_player_gestures.dart';
import 'native_player_host_ui.dart';
import 'native_player_scrubber.dart';
import 'native_player_sheet.dart';
import 'player_format.dart';

// Everything in this file is drawn over the video: its white text and icons
// and its black scrims are content, and stay literal whatever the palette is.
const _kLabelStyle = TextStyle(
  fontFamily: 'Mulish',
  fontSize: 13,
  fontWeight: FontWeight.w600,
  color: Colors.white,
);

const _kFade = Duration(milliseconds: 200);

/// Height of the two bottom rows (scrubber 32 + buttons 48 + 4 under them);
/// the Skip pill sits just above it while the controls are up.
const _kBottomBarHeight = 84.0;

/// Height of the top bar.
const _kTopBarHeight = 48.0;

/// The tallest the Skip pill gets, with the gap kept around it.
const _kSkipPillRoom = 48.0;

/// The countdown appears this close to the end.
const _kCountdownSeconds = 10;

/// Whole seconds left (rounded up) while the countdown should show: 10 ... 1;
/// null before the last [_kCountdownSeconds] or without a known length.
int? nextEpisodeCountdown(Duration position, Duration duration) {
  if (duration <= Duration.zero) return null;
  final ms = (duration - position).inMilliseconds;
  if (ms <= 0) return null;
  final n = (ms / 1000).ceil();
  return n <= _kCountdownSeconds ? n : null;
}

/// The centre band (between the bars) needs this much for the Skip pill to
/// sit above the bottom bar without reaching the transport centred in it:
/// half the band below the 56 dp circle's centre must hold the pill.
const _kTallBand = 56 + 2 * _kSkipPillRoom;

/// The same for the countdown stacked over the Skip pill (two 32 dp pills,
/// 8 between them, and the gap kept around them).
const _kTallBandForTwo = 56 + 2 * (_kSkipPillRoom + 32 + 8);

/// The narrowest the scrubber gets while the Skip pill shares its row.
const _kMinScrubberWidth = 48.0;

/// Laid-out width of [text] in [style] at the context's text scale.
double _textWidth(BuildContext context, String text, TextStyle style) {
  final painter = TextPainter(
    // Merged over the page's text style as a Text would be: it carries the
    // theme's letter spacing (0.25 a glyph), which alone put a row of
    // labelled buttons 9 dp over the bar.
    text: TextSpan(
        text: text, style: DefaultTextStyle.of(context).style.merge(style)),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width.ceilToDouble();
}

/// The 28 dp white ring shown while the video loads or buffers. Never red.
class PlayerLoadingRing extends StatelessWidget {
  const PlayerLoadingRing({super.key});

  @override
  Widget build(BuildContext context) => const SizedBox(
        width: 28,
        height: 28,
        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
      );
}

/// The overlay over the native player: top bar (back, title and episode,
/// then Audio, Subtitles, Server and Web player), centre transport (-10 /
/// play / +10), a two-row bottom bar (times and scrubber; lock, speed,
/// quality, aspect, next episode, fullscreen), the Skip intro / Skip outro
/// pill, the `Next episode in N` countdown and lock mode.
///
/// There is no settings menu: every option is a button in one of the two
/// bars, each opening its own picker ([showPlayerPicker]). Upright the
/// buttons are icons (tooltip, TalkBack label and value, and a tiny badge
/// where the value helps: `720p`, `1.5×`, `HI`); sideways each also says what
/// it is and what it is set to (`Quality Auto (720p)`), as far as the bar
/// has room -- see [fitControlLabels]. docs/player-controls.md has the
/// layout.
///
/// Touches that miss a control fall through to [NativePlayerGestures]. Dark
/// throughout; red is only the played part of the scrubber.
class NativePlayerControls extends StatefulWidget {
  const NativePlayerControls({
    super.key,
    required this.player,
    required this.value,
    this.live,
    required this.hostUi,
    required this.visible,
    required this.onToggle,
    required this.onInteract,
    this.gestureClock = defaultPlayerGestureClock,
    this.levels,
  });

  final NativePlaybackController player;

  /// What the controls are built from. The view hands a new one only when
  /// something they show has changed: a new second, not every 100 ms report.
  final VideoPlayerValue value;

  /// The player's value as it changes, for the scrubber: the thumb and the
  /// buffered mark move with every report. Null before there is a player;
  /// the scrubber then draws [value].
  final ValueListenable<VideoPlayerValue>? live;
  final NativePlayerHostUi hostUi;

  /// Whether the controls are drawn (the watch page's chrome flag). They also
  /// stay up while paused and while a sheet is open.
  final bool visible;
  final VoidCallback onToggle;

  /// Any use of a control: keeps them up a little longer.
  final VoidCallback onInteract;

  /// Tap timing for the gesture layer; tests pass the fake clock.
  final Duration Function() gestureClock;

  /// Brightness and volume for the fullscreen swipes (null: no swipes).
  final DeviceLevels? levels;

  @override
  State<NativePlayerControls> createState() => _NativePlayerControlsState();
}

class _NativePlayerControlsState extends State<NativePlayerControls> {
  /// `Controls locked`, shown for a second after locking.
  bool _lockPill = false;
  Timer? _lockTimer;

  /// A double-tap streak, 2x hold, drag or pinch is going on: the overlay
  /// steps aside so later taps reach the gesture layer and its pills show.
  bool _gestureActive = false;

  NativePlaybackController get _player => widget.player;
  VideoPlayerValue get _value => widget.value;

  @override
  void dispose() {
    _lockTimer?.cancel();
    super.dispose();
  }

  void _lock() {
    _player.toggleLock();
    _lockTimer?.cancel();
    setState(() => _lockPill = true);
    _lockTimer = Timer(const Duration(seconds: 1), () {
      if (mounted) setState(() => _lockPill = false);
    });
  }

  void _unlock() {
    widget.onInteract();
    _lockTimer?.cancel();
    setState(() => _lockPill = false);
    _player.toggleLock();
  }

  void _openPicker(PlayerSheetPage page) {
    showPlayerPicker(context, _player, widget.hostUi, page)
        .whenComplete(widget.onInteract);
  }

  /// Whether the buttons carry their words: the screen is sideways (the
  /// player fullscreen, or the two-pane page).
  bool get _sideways =>
      MediaQuery.orientationOf(context) == Orientation.landscape;

  /// Fullscreen draws edge to edge, so the controls keep clear of the notch
  /// and the gesture bar; windowed, the page already did.
  Widget _safe(Widget child) =>
      widget.hostUi.fullscreen ? SafeArea(child: child) : child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Theme(
      // Reduced motion: fades only, no ripple.
      data: reduceMotion
          ? theme.copyWith(splashFactory: NoSplash.splashFactory)
          : theme,
      child: Material(
        type: MaterialType.transparency,
        child: LayoutBuilder(builder: (context, box) {
          final insets = widget.hostUi.fullscreen
              ? MediaQuery.paddingOf(context).vertical
              : 0.0;
          final band =
              box.maxHeight - insets - _kTopBarHeight - _kBottomBarHeight;
          // Short frames (the windowed 16:9 player): no room above the bars
          // that clears +10, so with the controls up the Skip pill rides at
          // the right end of the scrubber row instead (row 2 is full).
          final shortBand = band < _kTallBand;
          // The scrubber row's inner width (16 dp padding each side).
          final rowWidth = box.maxWidth -
              (widget.hostUi.fullscreen
                  ? MediaQuery.paddingOf(context).horizontal
                  : 0.0) -
              32;
          return Obx(() {
            final locked = _player.locked.value;
            final skip = _player.skipLabel.value;
            final shown = !_gestureActive &&
                (widget.visible ||
                    !_value.isPlaying ||
                    _player.sheetOpen.value);
            final loading = !_value.isInitialized || _value.isBuffering;
            // In the scrubber row the pill takes the length's place, and the
            // position's too when the text is large; if even that leaves the
            // scrubber too little, it floats as on a tall frame.
            final skipWidth = skip == null
                ? 0.0
                : 52 +
                    _textWidth(context, skip,
                        _kLabelStyle.copyWith(fontWeight: FontWeight.w700));
            final positionWidth = _textWidth(
                context, formatPlayerTime(_value.position), _kLabelStyle);
            final skipInline = skip != null &&
                shown &&
                shortBand &&
                skipWidth + 10 + _kMinScrubberWidth <= rowWidth;
            final showPosition = !skipInline ||
                positionWidth + 10 + _kMinScrubberWidth + 10 + skipWidth <=
                    rowWidth;
            final onNext = widget.hostUi.onNextEpisode;
            // The last seconds, playing: tells the viewer what comes next. It
            // only informs -- the end of the video still goes through the
            // page's up-next path, so nothing plays (and no ad shows) without
            // a tap. On a short frame with the controls up it gives way to
            // the Next ep button, which is the same action.
            final floatingSkip = !locked && skip != null && !skipInline;
            // Above the bars it needs room for itself, and for the Skip pill
            // too when that floats under it; otherwise Next ep stands in.
            final roomAbove =
                band >= (floatingSkip ? _kTallBandForTwo : _kTallBand);
            final countdown = onNext == null ||
                    locked ||
                    !_value.isPlaying ||
                    (shown && !roomAbove)
                ? null
                : nextEpisodeCountdown(_value.position, _value.duration);
            return Stack(
              fit: StackFit.expand,
              children: [
                // Taps, double-tap seeks, 2x hold, drag seek and pinch, under
                // the controls; locked, only a tap gets through.
                NativePlayerGestures(
                  player: _player,
                  fullscreen: widget.hostUi.fullscreen,
                  onToggle: widget.onToggle,
                  onInteract: widget.onInteract,
                  controlsVisible: widget.visible,
                  onActiveChanged: (active) {
                    if (mounted) setState(() => _gestureActive = active);
                  },
                  clock: widget.gestureClock,
                  levels: widget.levels,
                ),
                if (!locked)
                  IgnorePointer(
                    ignoring: !shown,
                    child: AnimatedOpacity(
                      opacity: shown ? 1 : 0,
                      duration: _kFade,
                      // The ring sits in the circle only while it is seen;
                      // hidden, the lone ring below stands in for it.
                      child: _overlay(
                        loading: loading && shown,
                        inlineSkip: skipInline ? skip : null,
                        showPosition: showPosition,
                      ),
                    ),
                  ),
                // With the controls away the ring shows on its own.
                if (loading && (locked || !shown))
                  const IgnorePointer(
                      child: Center(child: PlayerLoadingRing())),
                if (locked)
                  _safe(Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 16),
                      child: IgnorePointer(
                        ignoring: !shown,
                        child: AnimatedOpacity(
                          opacity: shown ? 1 : 0,
                          duration: _kFade,
                          child: _unlockButton(),
                        ),
                      ),
                    ),
                  )),
                // The skip pill stays reachable whether or not the controls are
                // up: the moment it matters is usually the moment nobody is
                // touching. The countdown stacks above it.
                if (floatingSkip || countdown != null)
                  _safe(Stack(
                    children: [
                      AnimatedPositioned(
                        duration: reduceMotion ? Duration.zero : _kFade,
                        right: 12,
                        bottom: shown ? _kBottomBarHeight + 8 : 16,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            if (countdown != null)
                              _countdownPill(countdown, onNext!),
                            if (countdown != null && floatingSkip)
                              const SizedBox(height: 8),
                            if (floatingSkip) _skipPill(skip),
                          ],
                        ),
                      ),
                    ],
                  )),
                IgnorePointer(
                  child: Center(
                    child: AnimatedSwitcher(
                      duration: _kFade,
                      child: _lockPill
                          ? const PlayerFeedbackPill('Controls locked',
                              key: ValueKey('lock'))
                          : const SizedBox.shrink(),
                    ),
                  ),
                ),
              ],
            );
          });
        }),
      ),
    );
  }

  Widget _overlay({
    required bool loading,
    String? inlineSkip,
    bool showPosition = true,
  }) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: 96,
          child:
              _Scrim(begin: Alignment.topCenter, end: Alignment.bottomCenter),
        ),
        const Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          height: 120,
          child:
              _Scrim(begin: Alignment.bottomCenter, end: Alignment.topCenter),
        ),
        _safe(Stack(
          fit: StackFit.expand,
          children: [
            // Centred in the band between the bars, so neither bar's tap
            // area reaches the circle or the +-10 targets.
            Positioned(
              top: _kTopBarHeight,
              bottom: _kBottomBarHeight,
              left: 0,
              right: 0,
              child: Center(child: _transport(loading)),
            ),
            Positioned(top: 0, left: 0, right: 0, child: _topBar()),
            Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _bottomBar(inlineSkip, showPosition: showPosition)),
          ],
        )),
      ],
    );
  }

  /// A white 24 dp icon in a 48 dp target, labelled for TalkBack and with
  /// the same text as its tooltip. Every press keeps the controls up.
  Widget _button(IconData icon, String label, VoidCallback onTap,
          {double size = 24}) =>
      Semantics(
        button: true,
        label: label,
        child: SizedBox(
          width: 48,
          height: 48,
          child: IconButton(
            padding: EdgeInsets.zero,
            tooltip: label,
            icon: Icon(icon, color: Colors.white, size: size),
            onPressed: () {
              widget.onInteract();
              onTap();
            },
          ),
        ),
      );

  Widget _topBar() {
    final ui = widget.hostUi;
    final line = ui.episodeLine;
    final title = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          ui.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontFamily: kDisplayFont,
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: Colors.white,
            height: 1.2,
          ),
        ),
        if (line != null)
          Text(
            line,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: 'Mulish',
              fontSize: 12,
              color: AppColors.textMuted,
              height: 1.2,
            ),
          ),
      ],
    );
    // Read here, inside the overlay's Obx, so a change rebuilds the bar.
    final items = _topItems();
    return SizedBox(
      height: _kTopBarHeight,
      child: LayoutBuilder(builder: (context, box) {
        // Back, and room for at least a short title, come first.
        final room = box.maxWidth - 48 - _kMinTitleWidth;
        final labelled =
            fitControlLabels(context, items, room, sideways: _sideways);
        return Row(
          children: [
            _button(Icons.arrow_back_rounded, 'Back', ui.onBack),
            Expanded(child: title),
            for (var i = 0; i < items.length; i++)
              _ControlButton(
                  item: items[i],
                  labelled: labelled[i],
                  onInteract: widget.onInteract),
          ],
        );
      }),
    );
  }

  /// The top bar's buttons, in order: what is being played.
  List<PlayerControlItem> _topItems() {
    final ui = widget.hostUi;
    final audio = _player.audioChoice;
    final serverLabel = ui.servers
        .firstWhereOrNull((s) => s.server.id == ui.selectedServerId)
        ?.label;
    final subtitle = _player.subtitle.value;
    final subDub = ui.onSelectAudio != null && _player.audioTracks.length < 2;
    return [
      // A Sub/Dub stream has one track: the language is the server's group,
      // so the same Audio button switches group instead.
      if (subDub)
        PlayerControlItem(
          key: 'audio',
          icon: Icons.audiotrack_rounded,
          name: 'Audio',
          value: ui.audio?.label,
          badge: ui.audio?.tag,
          labelRank: 4,
          onTap: () => _openPicker(PlayerSheetPage.audio),
        )
      else if (_player.audioTracks.length >= 2)
        PlayerControlItem(
          key: 'audio',
          icon: Icons.audiotrack_rounded,
          name: 'Audio',
          value: audio?.label,
          badge: audio == null ? null : audioBadge(audio.language, audio.label),
          labelRank: 4,
          onTap: () => _openPicker(PlayerSheetPage.audio),
        ),
      if (_player.subtitleTracks.isNotEmpty)
        PlayerControlItem(
          key: 'subtitles',
          icon: subtitle == null
              ? Icons.closed_caption_off_rounded
              : Icons.closed_caption_rounded,
          name: 'Subtitles',
          value: subtitle ?? 'Off',
          labelRank: 3,
          onTap: () => _openPicker(PlayerSheetPage.subtitles),
        ),
      if (ui.servers.length >= 2)
        PlayerControlItem(
          key: 'server',
          icon: Icons.dns_rounded,
          name: 'Server',
          value: serverLabel,
          // Server labels already read as names (`Dub HD-1`).
          text: serverLabel ?? 'Server',
          labelRank: 2,
          onTap: () => _openPicker(PlayerSheetPage.server),
        ),
      if (ui.onSwitchToWeb != null)
        PlayerControlItem(
          key: 'web',
          icon: Icons.public_rounded,
          name: 'Switch to web player',
          text: 'Web player',
          labelRank: 1,
          onTap: ui.onSwitchToWeb!,
        ),
    ];
  }

  Widget _transport(bool loading) {
    final playing = _value.isPlaying;
    final label = playing ? 'Pause' : 'Play';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _button(Icons.replay_10_rounded, 'Back 10 seconds',
            () => _player.seekBy(-10),
            size: 36),
        const SizedBox(width: 24),
        Container(
          width: 56,
          height: 56,
          decoration: const BoxDecoration(
            color: Color(0x66000000),
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          // Loading or buffering: the ring takes the play button's place.
          child: loading
              ? const PlayerLoadingRing()
              : Semantics(
                  button: true,
                  label: label,
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    constraints:
                        const BoxConstraints.tightFor(width: 56, height: 56),
                    tooltip: label,
                    icon: Icon(
                      playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: 36,
                    ),
                    onPressed: () {
                      widget.onInteract();
                      _player.togglePlay();
                    },
                  ),
                ),
        ),
        const SizedBox(width: 24),
        _button(Icons.forward_10_rounded, 'Forward 10 seconds',
            () => _player.seekBy(10),
            size: 36),
      ],
    );
  }

  /// The seek bar for [v]. Built from the live value where there is one, so
  /// it is the one part of the overlay that follows every position report.
  Widget _scrubber(VideoPlayerValue v) => PlayerScrubber(
        position: v.position,
        duration: v.duration,
        buffered: v.buffered.isEmpty
            ? Duration.zero
            : v.buffered.map((r) => r.end).reduce((a, b) => a > b ? a : b),
        intro: _player.intro,
        outro: _player.outro,
        // Never onto the end itself: that finishes the episode.
        onSeek: (d) =>
            _player.seekTo(clampSeekSeconds(d.inSeconds, v.duration)),
        onInteract: widget.onInteract,
      );

  Widget _bottomBar(String? inlineSkip, {bool showPosition = true}) {
    final ui = widget.hostUi;
    final live = widget.live;
    // Read here, inside the overlay's Obx, so a change rebuilds the bar.
    final lead = _bottomLeadItems();
    final trail = _bottomTrailItems(ui);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                if (showPosition) ...[
                  Text(formatPlayerTime(_value.position), style: _kLabelStyle),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: live == null
                      ? _scrubber(_value)
                      : ValueListenableBuilder<VideoPlayerValue>(
                          valueListenable: live,
                          builder: (_, v, __) => _scrubber(v),
                        ),
                ),
                const SizedBox(width: 10),
                // Windowed with the controls up, the Skip pill takes the
                // length's place: full size, and clear of row 2 and the
                // transport.
                if (inlineSkip != null)
                  _skipPill(inlineSkip)
                else
                  Text(formatPlayerTime(_value.duration), style: _kLabelStyle),
              ],
            ),
          ),
          SizedBox(
            height: 48,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: LayoutBuilder(builder: (context, box) {
                final all = [...lead, ...trail];
                // The fullscreen button is always an icon.
                final labelled = fitControlLabels(
                    context, all, box.maxWidth - 48,
                    sideways: _sideways);
                return Row(
                  children: [
                    for (var i = 0; i < lead.length; i++)
                      _ControlButton(
                          item: lead[i],
                          labelled: labelled[i],
                          onInteract: widget.onInteract),
                    const Spacer(),
                    for (var i = 0; i < trail.length; i++)
                      _ControlButton(
                          item: trail[i],
                          labelled: labelled[lead.length + i],
                          onInteract: widget.onInteract),
                    _button(
                      ui.fullscreen
                          ? Icons.fullscreen_exit_rounded
                          : Icons.fullscreen_rounded,
                      ui.fullscreen ? 'Exit fullscreen' : 'Fullscreen',
                      ui.onToggleFullscreen,
                    ),
                  ],
                );
              }),
            ),
          ),
        ],
      ),
    );
  }

  /// The bottom bar's left group: how it plays.
  List<PlayerControlItem> _bottomLeadItems() {
    final speed = _player.speed.value;
    final quality = _player.quality.value;
    final shown = qualityDisplay(quality, _player.playingQualityLabel);
    return [
      PlayerControlItem(
        key: 'lock',
        icon: Icons.lock_open_rounded,
        name: 'Lock controls',
        text: 'Lock',
        labelRank: 1,
        onTap: _lock,
      ),
      PlayerControlItem(
        key: 'speed',
        icon: Icons.speed_rounded,
        name: 'Speed',
        value: formatSpeed(speed),
        badge: speed == 1.0 ? null : formatSpeed(speed),
        labelRank: 4,
        onTap: () => _openPicker(PlayerSheetPage.speed),
      ),
      if (_player.qualities.isNotEmpty)
        PlayerControlItem(
          key: 'quality',
          icon: Icons.high_quality_rounded,
          name: 'Quality',
          value: shown,
          badge: quality == kQualityAuto ? 'AUTO' : quality,
          labelRank: 5,
          onTap: () => _openPicker(PlayerSheetPage.quality),
        ),
      PlayerControlItem(
        key: 'aspect',
        icon: Icons.aspect_ratio_rounded,
        name: 'Aspect',
        value: _player.fit.value.label,
        labelRank: 2,
        onTap: _player.cycleFit,
      ),
    ];
  }

  /// The bottom bar's right group, before the fullscreen button.
  List<PlayerControlItem> _bottomTrailItems(NativePlayerHostUi ui) => [
        // Kiro only: Previous episode was in the old ⋮ menu. It gives its
        // words up first, before Lock.
        if (ui.onPreviousEpisode != null)
          PlayerControlItem(
            key: 'previous',
            icon: Icons.skip_previous_rounded,
            name: 'Previous episode',
            text: 'Prev ep',
            labelRank: 0,
            onTap: ui.onPreviousEpisode!,
          ),
        if (ui.onNextEpisode != null)
          PlayerControlItem(
            key: 'next',
            icon: Icons.skip_next_rounded,
            name: 'Next episode',
            text: 'Next ep',
            labelRank: 3,
            onTap: ui.onNextEpisode!,
          ),
        // Google Cast, only while a cast device is on the network.
        if (ui.onCast != null)
          PlayerControlItem(
            key: 'cast',
            icon: Icons.cast_rounded,
            name: 'Cast to TV',
            text: 'Cast',
            labelRank: 6,
            onTap: ui.onCast!,
          ),
      ];

  Widget _countdownPill(int seconds, VoidCallback onNext) {
    final label = 'Next episode in $seconds';
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: const Color(0x99000000),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            widget.onInteract();
            onNext();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.skip_next_rounded,
                    color: Colors.white, size: 18),
                const SizedBox(width: 6),
                Text(label, style: _kLabelStyle),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _unlockButton() => Semantics(
        button: true,
        label: 'Unlock controls',
        child: Material(
          color: const Color(0x99000000),
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: 48,
            height: 48,
            child: IconButton(
              padding: EdgeInsets.zero,
              tooltip: 'Unlock controls',
              icon:
                  const Icon(Icons.lock_rounded, color: Colors.white, size: 24),
              onPressed: _unlock,
            ),
          ),
        ),
      );

  Widget _skipPill(String label) => Material(
        color: const Color(0x99000000),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: Colors.white24),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            widget.onInteract();
            _player.skip();
          },
          // 32 dp tall (18 dp icon, 7 above and below) so it fits the
          // scrubber row's height when it rides there.
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.fast_forward_rounded,
                    color: Colors.white, size: 18),
                const SizedBox(width: 6),
                Text(label,
                    style: _kLabelStyle.copyWith(fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        ),
      );
}

class _Scrim extends StatelessWidget {
  const _Scrim({required this.begin, required this.end});
  final Alignment begin;
  final Alignment end;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: begin,
              end: end,
              colors: const [Color(0xB3000000), Color(0x00000000)],
            ),
          ),
        ),
      );
}

/// Leaves room for this much title beside the top bar's buttons.
const _kMinTitleWidth = 96.0;

/// One button of the control bars.
class PlayerControlItem {
  const PlayerControlItem({
    required this.key,
    required this.icon,
    required this.name,
    required this.onTap,
    this.value,
    this.text,
    this.badge,
    this.labelRank = 0,
  });

  /// Names the button in tests (`ValueKey('control-$key')`).
  final String key;
  final IconData icon;

  /// What it is: its tooltip and TalkBack label (`Quality`).
  final String name;

  /// What it is set to, read out after [name] (`Auto (720p)`).
  final String? value;

  /// The words it carries sideways; `name value` when not given.
  final String? text;

  /// The upright icon's corner badge (`720p`, `1.5×`, `HI`); none if null.
  final String? badge;

  /// Which words go first when the bar is short of room: the lowest rank.
  final int labelRank;
  final VoidCallback onTap;

  String get label => text ?? (value == null ? name : '$name $value');
}

/// The badge for an audio track: its language code (`HI`), else the first
/// two letters of its name.
String audioBadge(String? language, String label) {
  final code = (language ?? '').trim();
  if (code.isNotEmpty) return code.toUpperCase();
  final l = label.trim();
  return (l.length > 2 ? l.substring(0, 2) : l).toUpperCase();
}

const _kChipPadX = 10.0;
const _kChipIcon = 20.0;
const _kChipGap = 6.0;

/// The longest words a labelled button shows before they are cut short.
const _kMaxChipText = 150.0;

/// Width of [item] with its words, in [context]'s text scale.
double _labelledWidth(BuildContext context, PlayerControlItem item) {
  final text = _textWidth(context, item.label, _kLabelStyle);
  return 2 + // the margin each side of the chip
      _kChipPadX * 2 +
      2 + // its border
      _kChipIcon +
      _kChipGap +
      (text < _kMaxChipText ? text : _kMaxChipText) +
      2;
}

/// Which of [items] carry their words in [room] dp: none upright; sideways
/// all of them, then -- while they do not fit -- the lowest
/// [PlayerControlItem.labelRank] first gives its words up and is an icon
/// (48 dp) again. Upright the icons alone are known to fit at 320 dp.
List<bool> fitControlLabels(
  BuildContext context,
  List<PlayerControlItem> items,
  double room, {
  required bool sideways,
}) {
  final labelled = List<bool>.filled(items.length, sideways);
  if (!sideways) return labelled;
  final widths = [for (final i in items) _labelledWidth(context, i)];
  double total() {
    var t = 0.0;
    for (var i = 0; i < items.length; i++) {
      t += labelled[i] ? widths[i] : 48;
    }
    return t;
  }

  final order = [for (var i = 0; i < items.length; i++) i]
    ..sort((a, b) => items[a].labelRank.compareTo(items[b].labelRank));
  for (final i in order) {
    if (total() <= room) break;
    labelled[i] = false;
  }
  return labelled;
}

/// A control bar button: a white icon in a 48 dp target, with its badge,
/// upright; an icon-and-words chip (48 dp tall target, 36 dp chip) sideways.
/// Tooltip and TalkBack name it; TalkBack also reads its value.
class _ControlButton extends StatelessWidget {
  const _ControlButton({
    required this.item,
    required this.labelled,
    required this.onInteract,
  });

  final PlayerControlItem item;
  final bool labelled;
  final VoidCallback onInteract;

  void _tap() {
    onInteract();
    item.onTap();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        key: ValueKey('control-${item.key}'),
        button: true,
        label: item.name,
        value: item.value,
        excludeSemantics: true,
        child: Tooltip(
          message: item.name,
          child: labelled ? _chip() : _icon(),
        ),
      );

  Widget _icon() {
    final badge = item.badge;
    return SizedBox(
      width: 48,
      height: 48,
      child: InkResponse(
        onTap: _tap,
        radius: 24,
        child: Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            Icon(item.icon, color: Colors.white, size: 24),
            if (badge != null)
              Positioned(top: 5, right: 1, child: _Badge(badge)),
          ],
        ),
      ),
    );
  }

  Widget _chip() => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: InkWell(
          onTap: _tap,
          borderRadius: BorderRadius.circular(20),
          child: SizedBox(
            height: 48,
            child: Center(
              child: Container(
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: _kChipPadX),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.white24),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(item.icon, color: Colors.white, size: _kChipIcon),
                    const SizedBox(width: _kChipGap),
                    ConstrainedBox(
                      constraints:
                          const BoxConstraints(maxWidth: _kMaxChipText + 2),
                      child: Text(item.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _kLabelStyle),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}

/// The tiny value on an upright button's corner: the light mint, dark
/// bold capitals,
/// at a fixed size (it is a hint; the tooltip and TalkBack carry the value at
/// the viewer's text size) so it never grows into the next button.
class _Badge extends StatelessWidget {
  const _Badge(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => MediaQuery.withNoTextScaling(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 30),
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
          decoration: BoxDecoration(
            color: KiroTokens.primary,
            borderRadius: KiroTokens.borderXs,
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              text,
              maxLines: 1,
              style: const TextStyle(
                fontFamily: 'Mulish',
                fontSize: 9,
                height: 1.1,
                fontWeight: FontWeight.w800,
                color: KiroTokens.onPrimary,
              ),
            ),
          ),
        ),
      );
}
