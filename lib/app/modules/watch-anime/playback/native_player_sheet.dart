import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/utils/server_choice.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:video_player/video_player.dart';

import 'native_playback_controller.dart';
import 'native_player_host_ui.dart';
import 'player_format.dart';
import 'player_servers.dart';

/// The pickers the control bar's buttons open, one per option. There is no
/// settings menu above them any more: each button opens its own.
enum PlayerSheetPage { quality, audio, subtitles, speed, server }

const _kRowStyle = TextStyle(
  fontFamily: 'Mulish',
  fontSize: 15,
  fontWeight: FontWeight.w600,
  color: AppColors.text,
);

const _kValueStyle = TextStyle(
  fontFamily: 'Mulish',
  fontSize: 14,
  color: AppColors.textMuted,
);

/// The widest the landscape side panel gets.
const kPlayerPanelMaxWidth = 360.0;

String pickerTitle(PlayerSheetPage page) => switch (page) {
      PlayerSheetPage.quality => 'Quality',
      PlayerSheetPage.audio => 'Audio',
      PlayerSheetPage.subtitles => 'Subtitles',
      PlayerSheetPage.speed => 'Speed',
      PlayerSheetPage.server => 'Server',
    };

/// Opens the picker for [page] over the player: a bottom sheet while the
/// screen is upright, a panel sliding in from the right edge while it is
/// sideways (a sheet there would cover the whole picture). Picking a row
/// applies it and closes the picker. Quality, audio language, subtitles and
/// speed are kept for the episode (speed and subtitles for later ones too);
/// picking a server hands over to the page. The controls stay up while a
/// picker is open, and the caller reveals them again when this completes.
Future<void> showPlayerPicker(
  BuildContext context,
  NativePlaybackController player,
  NativePlayerHostUi hostUi,
  PlayerSheetPage page,
) {
  player.sheetOpen.value = true;
  final sideways = MediaQuery.orientationOf(context) == Orientation.landscape;
  final body = _PickerBody(player: player, hostUi: hostUi, page: page);
  final Future<void> shown;
  if (sideways) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    shown = showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close ${pickerTitle(page)}',
      barrierColor: Colors.black38,
      transitionDuration:
          reduceMotion ? Duration.zero : const Duration(milliseconds: 200),
      pageBuilder: (ctx, _, __) => _SidePanel(child: body),
      transitionBuilder: (ctx, animation, _, child) => SlideTransition(
        position: Tween(begin: const Offset(1, 0), end: Offset.zero).animate(
            CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
        child: child,
      ),
    );
  } else {
    shown = showModalBottomSheet<void>(
      context: context,
      // Kiro's sheet surface, as on the page's other sheets.
      backgroundColor: AppColors.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints:
              BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.85),
          child: body,
        ),
      ),
    );
  }
  return shown.whenComplete(() => player.sheetOpen.value = false);
}

/// The landscape picker: the sheet's grey, full height at the right edge,
/// clear of the notch and the gesture bar.
class _SidePanel extends StatelessWidget {
  const _SidePanel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final width = (size.width * 0.45).clamp(280.0, kPlayerPanelMaxWidth);
    return Align(
      alignment: Alignment.centerRight,
      child: Material(
        color: AppColors.surface,
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.horizontal(left: Radius.circular(16))),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: width,
          height: size.height,
          child: SafeArea(left: false, child: child),
        ),
      ),
    );
  }
}

class _PickerBody extends StatelessWidget {
  const _PickerBody({
    required this.player,
    required this.hostUi,
    required this.page,
  });

  final NativePlaybackController player;
  final NativePlayerHostUi hostUi;
  final PlayerSheetPage page;

  NativePlaybackController get _p => player;
  List<PlayerServerChoice> get _servers => hostUi.servers;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Header(pickerTitle(page)),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: 8),
              child: Obx(() {
                // The server list is not reactive; this keeps the Obx valid
                // on that page (and closes nothing: the picker is open).
                _p.sheetOpen.value;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: switch (page) {
                    PlayerSheetPage.quality => _qualityRows(context),
                    PlayerSheetPage.audio => _audioRows(context),
                    PlayerSheetPage.subtitles => _subtitleRows(context),
                    PlayerSheetPage.speed => _speedRows(context),
                    PlayerSheetPage.server => _serverRows(context),
                  },
                );
              }),
            ),
          ),
        ],
      );

  void _close(BuildContext context) => Navigator.of(context).pop();

  /// Auto first, with what it plays now (`Auto (720p)`), then each variant.
  List<Widget> _qualityRows(BuildContext context) {
    final current = _p.quality.value;
    final video = _p.player.value;
    Widget autoRow(VideoPlayerValue? _) => _Row(
          label: qualityDisplay(kQualityAuto, _p.playingQualityLabel),
          selected: current == kQualityAuto,
          onTap: () {
            _p.selectQuality(kQualityAuto);
            _close(context);
          },
        );
    return [
      if (video == null)
        autoRow(null)
      else
        // The height Auto plays at moves with the stream, not with an Rx.
        ValueListenableBuilder<VideoPlayerValue>(
          valueListenable: video,
          builder: (_, v, __) => autoRow(v),
        ),
      for (final q in _p.qualities.where((q) => q != kQualityAuto).toList())
        _Row(
          label: q,
          selected: q == current,
          onTap: () {
            _p.selectQuality(q);
            _close(context);
          },
        ),
    ];
  }

  List<Widget> _audioRows(BuildContext context) => [
        // Sub or Dub: one track per stream, the language chosen by server.
        if (_p.audioTracks.length < 2 && hostUi.onSelectAudio != null)
          for (final a in SubDubAudio.values)
            _Row(
              label: '${a.label} (${a == SubDubAudio.sub ? 'Sub' : 'Dub'})',
              selected: a == hostUi.audio,
              onTap: () {
                _close(context);
                if (a != hostUi.audio) hostUi.onSelectAudio!(a);
              },
            )
        // A reload onto a stream with one track ends the choice.
        else if (_p.audioTracks.length < 2)
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Text('This stream has one audio track', style: _kValueStyle),
          )
        else
          for (final t in _p.audioTracks.toList())
            _Row(
              label: t.label,
              selected: t.id == _p.audioTrack.value,
              onTap: () {
                _p.selectAudioTrack(t.id);
                _close(context);
              },
            ),
      ];

  List<Widget> _subtitleRows(BuildContext context) => [
        _Row(
          label: 'Off',
          selected: _p.subtitle.value == null,
          onTap: () {
            _p.selectSubtitle(null);
            _close(context);
          },
        ),
        for (final t in _p.subtitleTracks)
          _Row(
            label: t.lang,
            selected: _p.subtitle.value == t.lang,
            onTap: () {
              _p.selectSubtitle(t.lang);
              _close(context);
            },
          ),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Text('Text size', style: _kValueStyle),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final s in SubtitleSize.values)
                _SizeChip(
                  label: s.label,
                  selected: s == _p.subtitleSize.value,
                  onTap: () => _p.setSubtitleSize(s),
                ),
            ],
          ),
        ),
        SizedBox(
          height: 52,
          child: Padding(
            padding: const EdgeInsets.only(left: 16, right: 8),
            child: Row(
              children: [
                const Expanded(
                    child: Text('Background',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _kRowStyle)),
                Switch(
                  value: _p.subtitleBackground.value,
                  onChanged: _p.setSubtitleBackground,
                ),
              ],
            ),
          ),
        ),
      ];

  List<Widget> _speedRows(BuildContext context) => [
        for (final s in kPlaybackSpeeds)
          _Row(
            label: speedPickerLabel(s),
            selected: s == _p.speed.value,
            onTap: () {
              _p.setSpeed(s);
              _close(context);
            },
          ),
      ];

  List<Widget> _serverRows(BuildContext context) => [
        for (final s in _servers)
          _Row(
            label: s.label,
            selected: s.server.id == hostUi.selectedServerId,
            onTap: () {
              _close(context);
              hostUi.onSelectServer?.call(s.server);
            },
          ),
        // The same line the page shows under its server chips.
        if (hostUi.serverNote != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Text(hostUi.serverNote!, style: _kValueStyle),
          ),
      ];
}

/// `Normal` for 1×, else `1.5×`.
String speedPickerLabel(double s) => s == 1.0 ? 'Normal' : formatSpeed(s);

/// A 52 dp row: the label, and a cyan check when [selected].
class _Row extends StatelessWidget {
  const _Row({
    required this.label,
    required this.onTap,
    this.selected = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final row = InkWell(
      onTap: onTap,
      child: SizedBox(
        height: 52,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              // Track names come from the stream, server names from the
              // API: a long one is cut short, not pushed off the row.
              Expanded(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _kRowStyle),
              ),
              if (selected)
                const Icon(Icons.check_rounded, color: AppColors.text, size: 22),
            ],
          ),
        ),
      ),
    );
    // Only the picked row carries a selected state; the rest are plain
    // buttons rather than "not selected".
    return selected ? Semantics(selected: true, child: row) : row;
  }
}

/// The picker's title, with a close button at the far end.
class _Header extends StatelessWidget {
  const _Header(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 52,
        child: Row(
          children: [
            const SizedBox(width: 16),
            Expanded(
              child: Semantics(
                header: true,
                child: Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _kRowStyle.copyWith(fontWeight: FontWeight.w800)),
              ),
            ),
            IconButton(
              tooltip: 'Close',
              constraints: const BoxConstraints.tightFor(width: 48, height: 48),
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.close_rounded,
                  color: AppColors.textMuted, size: 22),
            ),
            const SizedBox(width: 4),
          ],
        ),
      );
}

class _SizeChip extends StatelessWidget {
  const _SizeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          // Kiro's pills: off-white with dark words when picked.
          // 44 dp tall: a touch target of its own.
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? AppColors.action : AppColors.surfaceElevated,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                  color: selected ? AppColors.action : AppColors.border),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontFamily: 'Mulish',
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: selected ? AppColors.onAction : AppColors.text,
              ),
            ),
          ),
        ),
      );
}
