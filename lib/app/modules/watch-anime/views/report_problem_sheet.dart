import 'package:flutter/material.dart';
import 'package:suraj_anime/app/utils/playback_report.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

const _surface = KiroTokens.surfaceContainer;

/// "Report a problem" for the episode on screen, ported from NooN in the
/// Kiro look.
///
/// Same family as `DownloadPickerSheet` beside it: the same surface, caption
/// faces, [KiroPill] chips and primary button. Depends only on a callback,
/// not on the controller, for the same reason that sheet does.
///
/// A reason and one tap on Send. The note is optional and stays out of the
/// way: someone whose episode just failed should not be handed a form.
///
/// Nothing is chosen when it opens, and Send waits for a reason. NooN's sheet
/// once opened on "Video won't play" with Send live, so a note typed without
/// touching a chip was filed as not_playing whatever it said: 17 of the 25
/// notes about language in the reports studied on 2026-12-20 arrived that
/// way.
class ReportProblemSheet extends StatefulWidget {
  /// What is being reported, e.g. "Solo Leveling · Episode 2".
  final String episodeLabel;

  /// Sends the report; resolves true when the backend took it.
  final Future<bool> Function(PlaybackProblem problem, String note) onSend;

  const ReportProblemSheet({
    super.key,
    required this.episodeLabel,
    required this.onSend,
  });

  @override
  State<ReportProblemSheet> createState() => _ReportProblemSheetState();
}

class _ReportProblemSheetState extends State<ReportProblemSheet> {
  /// Null until the viewer picks one. Never a default: see the class comment.
  PlaybackProblem? _problem;
  final _note = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final problem = _problem;
    if (_sending || problem == null) return;
    setState(() => _sending = true);
    final ok = await widget.onSend(problem, _note.text);
    if (!mounted) return;
    if (!ok) {
      // Stay open on a failure: the reason and the note are still there to
      // send again, instead of being typed twice.
      setState(() => _sending = false);
      // Not "check your connection": a report the server turned down, or one
      // sent while signed out, ends here too.
      AppNotice.show(
        title: 'Not sent',
        message: 'Could not send the report. Try again in a moment.',
        icon: Icons.error_outline_rounded,
      );
      return;
    }
    // The navigator's own pop, never Get.back: see the GetX snackbar/back
    // trap note.
    Navigator.of(context).pop();
    AppNotice.show(
      title: 'Thanks',
      message: 'Reported. We check these and fix the episode.',
      icon: Icons.flag_rounded,
    );
  }

  @override
  Widget build(BuildContext context) {
    final picked = _problem != null;
    OutlineInputBorder border(Color c) => OutlineInputBorder(
          borderRadius: KiroTokens.borderSm,
          borderSide: BorderSide(color: c),
        );
    return Padding(
      // Lifts the whole sheet clear of the keyboard when the note is focused.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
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
          child: SingleChildScrollView(
            // Only ever scrolls on a short screen with the keyboard up; the
            // chips themselves are all on screen at once.
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: const Text('Report a problem',
                      style: KiroText.sectionTitle),
                ),
                const SizedBox(height: 2),
                Text(widget.episodeLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: kKiroCaption),
                const SizedBox(height: 16),
                const Text('WHAT WENT WRONG', style: kKiroGroupCaption),
                const SizedBox(height: 8),
                // IntrinsicWidth: a KiroPill centres itself in the width it is
                // given, which in a Wrap is the whole line.
                Wrap(
                  spacing: 8,
                  runSpacing: 0,
                  children: [
                    for (final p in PlaybackProblem.values)
                      IntrinsicWidth(
                        child: KiroPill(
                          label: p.label,
                          selected: p == _problem,
                          onTap: _sending
                              ? null
                              : () => setState(() => _problem = p),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _note,
                  maxLength: playbackReportNoteMax,
                  minLines: 1,
                  maxLines: 3,
                  textCapitalization: TextCapitalization.sentences,
                  style: KiroText.bodyMd,
                  cursorColor: KiroTokens.primary,
                  decoration: InputDecoration(
                    hintText: 'Anything else? (optional)',
                    hintStyle: KiroText.bodyMd
                        .copyWith(color: KiroTokens.onSurfaceVariant),
                    // The counter only matters near the limit, and the field
                    // already refuses to go past it.
                    counterText: '',
                    filled: true,
                    fillColor: KiroTokens.surfaceContainerHigh,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: KiroTokens.gutterMd, vertical: 12),
                    border: border(KiroTokens.outlineVariant),
                    enabledBorder: border(KiroTokens.outlineVariant),
                    focusedBorder: border(KiroTokens.primary),
                  ),
                ),
                const SizedBox(height: 20),
                // Waiting for a reason, the button is the quiet secondary face
                // and says what it is waiting for: a dimmed primary button
                // reads as one that is broken. Once a reason is picked it
                // turns into the primary action.
                AnimatedSwitcher(
                  duration: KiroTokens.stateChange,
                  switchInCurve: KiroTokens.stateChangeCurve,
                  switchOutCurve: KiroTokens.stateChangeCurve,
                  child: picked
                      ? KiroPrimaryButton(
                          key: const ValueKey('send'),
                          label: _sending ? 'Sending' : 'Send report',
                          icon: Icons.flag_rounded,
                          loading: _sending,
                          onPressed: _send,
                        )
                      : const KiroSecondaryButton(
                          key: ValueKey('pick'),
                          label: 'Pick what went wrong',
                          onPressed: null,
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
