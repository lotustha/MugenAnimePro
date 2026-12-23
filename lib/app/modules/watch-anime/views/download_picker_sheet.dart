import 'package:flutter/material.dart';
import 'package:suraj_anime/app/data/offline/hls_playlists.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/audio_track_picker.dart'
    show preferredAudioLanguage, sessionAudioPick;

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

const _surface = KiroTokens.surfaceContainer;

/// Quality + audio-language picker shown before a download starts.
///
/// Depends only on parsed playlist types and a callback — no controller
/// import, so the controller can own the flow without a circular dependency.
class DownloadPickerSheet extends StatefulWidget {
  final HlsMaster master;
  final double durationSeconds;
  final void Function(HlsVariant variant, HlsAudio? audio) onConfirm;

  /// A Sub/Dub stream's one audio track ("Sub" or "Dub"), shown as the only,
  /// selected choice: the sound is muxed into the video, so there is nothing
  /// to pick and the size estimate adds nothing for it. Null for the Hindi
  /// sheet, which lists the master's audio renditions.
  final String? fixedAudio;

  /// One line under the choices ("English subtitles included").
  final String? note;

  const DownloadPickerSheet({
    super.key,
    required this.master,
    required this.durationSeconds,
    required this.onConfirm,
    this.fixedAudio,
    this.note,
  });

  @override
  State<DownloadPickerSheet> createState() => _DownloadPickerSheetState();
}

class _DownloadPickerSheetState extends State<DownloadPickerSheet> {
  late HlsVariant _variant;
  HlsAudio? _audio;

  @override
  void initState() {
    super.initState();
    // Middle quality by default — the audience is mostly on budget phones
    // where 1080p is wasted storage, but the floor quality reads badly.
    final variants = widget.master.variants;
    _variant = variants[variants.length ~/ 2];
    _audio = pickDefaultAudio(widget.master.audios,
        preferredLanguage: preferredAudioLanguage, handPick: sessionAudioPick);
  }

  String? _sizeHint(HlsVariant v) {
    if (widget.durationSeconds <= 0 || v.bandwidth <= 0) return null;
    // Video bandwidth plus a typical audio rendition -- unless the audio is
    // muxed in, where BANDWIDTH already counts it.
    final audio = widget.fixedAudio == null ? 128000 : 0;
    final bytes = (v.bandwidth + audio) * widget.durationSeconds / 8;
    final mb = bytes / (1024 * 1024);
    return mb >= 1024
        ? '~${(mb / 1024).toStringAsFixed(1)} GB'
        : '~${mb.toStringAsFixed(0)} MB';
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: _surface,
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(KiroTokens.radiusLg)),
        border: Border(top: BorderSide(color: KiroTokens.outlineVariant)),
      ),
      padding: const EdgeInsets.fromLTRB(KiroTokens.gutterLg,
          KiroTokens.gutterLg, KiroTokens.gutterLg, KiroTokens.gutterXl),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child:
                  const Text('Download episode', style: KiroText.sectionTitle),
            ),
            const SizedBox(height: 16),
            const Text('QUALITY', style: kKiroGroupCaption),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 0,
              children: [
                for (final v in widget.master.variants)
                  _choiceChip(
                    label: [
                      v.name ?? v.resolution ?? '${v.bandwidth ~/ 1000}k',
                      if (_sizeHint(v) != null) _sizeHint(v)!,
                    ].join(' · '),
                    selected: identical(v, _variant),
                    onTap: () => setState(() => _variant = v),
                  ),
              ],
            ),
            if (widget.master.audios.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Text('AUDIO', style: kKiroGroupCaption),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 0,
                children: [
                  for (final a in widget.master.audios)
                    _choiceChip(
                      label: a.name,
                      selected: identical(a, _audio),
                      onTap: () => setState(() => _audio = a),
                    ),
                ],
              ),
            ] else if (widget.fixedAudio != null) ...[
              const SizedBox(height: 16),
              const Text('AUDIO', style: kKiroGroupCaption),
              const SizedBox(height: 8),
              _choiceChip(
                  label: widget.fixedAudio!, selected: true, onTap: () {}),
            ],
            if (widget.note != null) ...[
              const SizedBox(height: 12),
              Text(widget.note!, style: kKiroCaption),
            ],
            const SizedBox(height: 20),
            // The primary action: `primary-container`, as on the detail page.
            KiroPrimaryButton(
              label: 'Download',
              icon: Icons.download_rounded,
              onPressed: () {
                // Close the sheet with the root navigator's pop, never
                // Get.back — see the GetX snackbar/back-trap note.
                Navigator.of(context).pop();
                widget.onConfirm(_variant, _audio);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _choiceChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) =>
      // IntrinsicWidth: a KiroPill centres itself in the width it is given,
      // which in the sheet's Wraps is the whole line.
      IntrinsicWidth(
          child: KiroPill(label: label, selected: selected, onTap: onTap));
}
