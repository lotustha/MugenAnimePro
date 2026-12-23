import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/adult_mode_actions.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_parts.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/utils/device_lock.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';

import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

/// The 18+ question, worded once for every place that asks it.
const String kAdultModeQuestion = 'Do you want to turn on 18+ mode?';

/// What the mode does, for the Settings switch.
const String kAdultModeSummary =
    'Shows adult (18+) anime titles. Off keeps them hidden everywhere in '
    'the app.';

/// What the mode does, for the question: the summary, where to change it,
/// and what saying Yes leads to.
const String kAdultModeExplainer =
    '$kAdultModeSummary You can change this anytime in Settings. '
    "Turning it on asks for this phone's screen lock.";

/// The two answers, in the order the question lists them. No is first: it is
/// the preselected answer.
const String kAdultModeNoLabel = 'No, keep 18+ titles hidden';
const String kAdultModeYesLabel = 'Yes, show 18+ titles';

/// The button that confirms the chosen answer.
const String kAdultModeContinueLabel = 'Continue';

/// Said when the phone asked for its lock and did not accept the answer.
/// Title and message read as one line: "Could not confirm it's you. 18+
/// mode stays off."
const String kAdultUnlockFailedTitle = "Could not confirm it's you";
const String kAdultUnlockFailedMessage = '18+ mode stays off.';

/// Said when the phone could not ask for its lock at all.
const String kAdultUnlockUnavailableTitle =
    "Could not check this phone's lock";
const String kAdultUnlockUnavailableMessage = 'Try again.';

/// The sheet for a phone with no PIN, pattern or password.
const String kAdultNoLockTitle = 'Set a screen lock first';
const String kAdultNoLockBody =
    "18+ mode is unlocked with this phone's fingerprint, face, PIN, pattern "
    "or password. Set one in your phone's security settings, then turn 18+ "
    'mode on again.';
const String kAdultNoLockSettingsLabel = 'Open security settings';
const String kAdultNoLockLaterLabel = 'Not now';

/// A title that is closed while 18+ mode is off: the headline, what turning
/// the mode on gives, and the button that asks for it.
const String kAdultLockedTitle = 'This title is 18+';
const String kAdultLockedBody =
    'Turn on 18+ mode to watch it and see its comments.';
const String kAdultUnlockLabel = 'Unlock 18+';

/// The short form, on [AdultHiddenNote]'s button.
const String kAdultLockedNoticeUnlock = 'Unlock';

/// The comments of a title that is closed while 18+ mode is off: what the
/// sheet shown in their place, and the thread itself once the backend
/// refuses it, are headed with and say.
const String kCommentsLockedTitle = 'Comments are locked';
const String kCommentsLockedBody =
    'This title is 18+. Turn on 18+ mode to read and write comments.';

/// Under [kAdultLockedTitle] on the notice a refused like or post gets.
const String kCommentsLockedNoticeMessage =
    'Turn on 18+ mode to read and write comments.';

/// Confirms a change of 18+ mode with an [AppNotice].
void showAdultModeNotice(bool on) {
  AppNotice.show(
    title: on ? '18+ mode on' : '18+ mode off',
    message:
        on ? 'Adult titles are now shown.' : 'Adult titles are now hidden.',
    icon: Icons.eighteen_up_rating_outlined,
    duration: const Duration(seconds: 2),
  );
}

/// Asks the 18+ question in a Kiro sheet, with No preselected.
///
/// Resolves to the chosen answer; dismissing the sheet (back, a tap outside,
/// a swipe down) counts as No.
Future<bool> askAdultModeQuestion(BuildContext context) async {
  final answer = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: KiroTokens.surfaceContainerLow,
    barrierColor: Colors.black.withValues(alpha: 0.65),
    shape: const RoundedRectangleBorder(
      borderRadius:
          BorderRadius.vertical(top: Radius.circular(KiroTokens.radiusLg)),
      side: BorderSide(color: KiroTokens.outlineVariant),
    ),
    builder: (_) => const AdultModeQuestionSheet(),
  );
  return answer ?? false;
}

/// How long after home appears the one-time question waits, so it does not
/// land on the first frame.
const Duration kAdultModeAskDelay = Duration(milliseconds: 1200);

/// Asks the 18+ question once, for viewers who finished onboarding before
/// the question existed (or left it without being asked). Viewers who
/// answered during onboarding are marked asked, so this returns at once.
///
/// Home calls it [kAdultModeAskDelay] after it appears (on a timer it cancels
/// when it goes away). It gives up for this launch, asking again next time,
/// if anything else is on top of home by then -- a notification's page, a
/// message dialog. Dismissing the sheet counts as No.
Future<void> maybeAskAdultModeOnce(BuildContext context) async {
  final mode = AdultMode.instance;
  if (mode.asked || !context.mounted) return;
  if (ModalRoute.of(context)?.isCurrent == false) return;

  final on = await askAdultModeQuestion(context);
  if (on) {
    // Yes is a request, not the switch: the phone's lock decides. Whatever
    // it says, the question has been answered and does not come back.
    await requestAdultModeOn(context.mounted ? context : null);
    return;
  }
  final changed = await applyAdultMode(false, answered: true);
  if (changed) showAdultModeNotice(false);
}

/// Turns 18+ mode on for the viewer, if the phone's own lock confirms them,
/// and tells them how it went. Every place that offers to turn the mode on
/// (the Settings switch, the 18+ question, a locked title's "Unlock 18+")
/// calls this; true means the mode is on when it returns.
///
///  * confirmed: the "18+ mode on" notice;
///  * prompt closed by the viewer: nothing at all;
///  * not accepted, or the phone could not ask: a notice, the mode stays off;
///  * no screen lock on the phone: a sheet that explains and leads to the
///    phone's security settings.
///
/// [context] is where the sheet is drawn; null, or a page that has gone
/// meanwhile, falls back to the app's own. With [answered] the attempt
/// counts as the one-time 18+ question's answer, whichever way it ends.
/// [mode] and [unlock] replace the app's flag and the phone's prompt (tests).
Future<bool> requestAdultModeOn(
  BuildContext? context, {
  bool answered = true,
  AdultMode? mode,
  AdultUnlock? unlock,
}) async {
  final outcome = await unlockAdultMode(
    answered: answered,
    mode: mode,
    unlock: unlock,
    // The caller's page follows the flag; it need not wait for home.
    waitForLists: false,
  );
  switch (outcome) {
    case AdultUnlockOutcome.alreadyOn:
      return true;
    case AdultUnlockOutcome.unlocked:
      showAdultModeNotice(true);
      return true;
    case AdultUnlockOutcome.cancelled:
      return false;
    case AdultUnlockOutcome.failed:
      AppNotice.show(
        title: kAdultUnlockFailedTitle,
        message: kAdultUnlockFailedMessage,
      );
      return false;
    case AdultUnlockOutcome.unavailable:
      AppNotice.show(
        title: kAdultUnlockUnavailableTitle,
        message: kAdultUnlockUnavailableMessage,
      );
      return false;
    case AdultUnlockOutcome.noLock:
      // On the caller's page while it is still there, else on the app's
      // top context; with neither (no window yet) there is nowhere to draw.
      if (context != null && context.mounted) {
        await showAdultNoLockSheet(context);
      } else {
        final app = Get.overlayContext ?? Get.context;
        if (app != null && app.mounted) await showAdultNoLockSheet(app);
      }
      return false;
  }
}

/// Tells a viewer whose phone has no screen lock why 18+ mode cannot be
/// turned on, and offers the phone's security settings. The mode is not
/// turned on from here: with a lock set, the viewer turns it on again.
Future<void> showAdultNoLockSheet(BuildContext context) async {
  final open = await showAdultLockedSheet(
    context,
    icon: Icons.phonelink_lock_outlined,
    title: kAdultNoLockTitle,
    body: kAdultNoLockBody,
    primaryLabel: kAdultNoLockSettingsLabel,
    primaryIcon: Icons.settings_outlined,
    secondaryLabel: kAdultNoLockLaterLabel,
  );
  if (!open) return;
  if (await DeviceLock.instance.openSecuritySettings()) return;
  AppNotice.show(
    title: 'Could not open Settings',
    message: "Open your phone's Settings and set a screen lock under "
        'Security.',
    icon: Icons.settings_outlined,
  );
}

/// Shows an [AdultLockedSheet] with the 18+ question's chrome. Resolves true
/// when the viewer took the main button, false for the other button, back, a
/// tap outside or a swipe down. The sheet only reports the choice; the
/// caller acts on it.
Future<bool> showAdultLockedSheet(
  BuildContext context, {
  required String title,
  required String body,
  required String primaryLabel,
  required IconData primaryIcon,
  String secondaryLabel = kAdultNoLockLaterLabel,
  IconData icon = Icons.lock_outline_rounded,
}) async {
  final taken = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: KiroTokens.surfaceContainerLow,
    barrierColor: Colors.black.withValues(alpha: 0.65),
    shape: const RoundedRectangleBorder(
      borderRadius:
          BorderRadius.vertical(top: Radius.circular(KiroTokens.radiusLg)),
      side: BorderSide(color: KiroTokens.outlineVariant),
    ),
    builder: (_) => AdultLockedSheet(
      icon: icon,
      title: title,
      body: body,
      primaryLabel: primaryLabel,
      primaryIcon: primaryIcon,
      secondaryLabel: secondaryLabel,
    ),
  );
  return taken ?? false;
}

/// The sheet shown where a comment thread would open while its title is
/// closed: [kCommentsLockedTitle], why, and "Unlock 18+". Resolves true when
/// the viewer asked to unlock; turning the mode on is the caller's.
Future<bool> showCommentsLockedSheet(BuildContext context) =>
    showAdultLockedSheet(
      context,
      title: kCommentsLockedTitle,
      body: kCommentsLockedBody,
      primaryLabel: kAdultUnlockLabel,
      primaryIcon: Icons.lock_open_rounded,
    );

/// "This is closed, here is why, here is the way on": a badge, a headline,
/// a sentence, one main button and a quiet way out. Laid out like the 18+
/// question so the two read as one family. Pops true for the main button
/// and false for the other.
class AdultLockedSheet extends StatelessWidget {
  const AdultLockedSheet({
    super.key,
    required this.title,
    required this.body,
    required this.primaryLabel,
    required this.primaryIcon,
    this.secondaryLabel = kAdultNoLockLaterLabel,
    this.icon = Icons.lock_outline_rounded,
  });

  final IconData icon;
  final String title;
  final String body;
  final String primaryLabel;
  final IconData primaryIcon;
  final String secondaryLabel;

  static const Key primaryKey = ValueKey('adult-locked-primary');
  static const Key secondaryKey = ValueKey('adult-locked-secondary');

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(KiroTokens.gutterLg,
            KiroTokens.gutterSm, KiroTokens.gutterLg, KiroTokens.gutterLg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The sheet theme draws the drag handle (showDragHandle).
            Align(
              alignment: Alignment.centerLeft,
              child: _AdultBadge(icon: icon),
            ),
            const SizedBox(height: KiroTokens.gutterMd),
            Semantics(
              header: true,
              child: Text(title, style: KiroText.headlineMd),
            ),
            const SizedBox(height: KiroTokens.gutterSm),
            Text(
              body,
              style:
                  KiroText.bodyMd.copyWith(color: KiroTokens.onSurfaceVariant),
            ),
            const SizedBox(height: KiroTokens.gutterLg),
            KiroButton(
              key: primaryKey,
              label: primaryLabel,
              icon: primaryIcon,
              large: true,
              expand: true,
              onPressed: () => Navigator.of(context).pop(true),
            ),
            const SizedBox(height: KiroTokens.gutterSm),
            KiroButton(
              key: secondaryKey,
              label: secondaryLabel,
              icon: Icons.close_rounded,
              primary: false,
              large: true,
              expand: true,
              onPressed: () => Navigator.of(context).pop(false),
            ),
          ],
        ),
      ),
    );
  }
}

/// What a locked title's page shows in place of everything that would
/// expose it: a lock badge, [title], [body] and "Unlock 18+". The button
/// asks the phone's lock ([requestAdultModeOn]); the page around it follows
/// the flag, so the panel goes away by itself the moment the mode is on.
///
/// The comment thread of a locked title shows the same panel under its own
/// words ([kCommentsLockedTitle]).
class AdultLockedPanel extends StatefulWidget {
  const AdultLockedPanel({
    super.key,
    this.title = kAdultLockedTitle,
    this.body = kAdultLockedBody,
    this.framed = true,
    this.onUnlock,
  });

  /// The headline and the sentence under it.
  final String title;
  final String body;

  /// Whether the panel is its own card: filled, outlined and padded, as it
  /// stands on a page. False draws the badge, the words and the button
  /// straight on whatever surface it is given: a sheet that is one surface
  /// already, where a second card of another shade would read as a hole.
  final bool framed;

  /// What the button does in place of asking the phone's lock itself: a
  /// thread that reloads once the mode is on, a test. Completes when the
  /// attempt is over.
  final Future<void> Function()? onUnlock;

  static const Key unlockKey = ValueKey('adult-locked-unlock');

  @override
  State<AdultLockedPanel> createState() => _AdultLockedPanelState();
}

class _AdultLockedPanelState extends State<AdultLockedPanel> {
  /// True while the phone is asking, so a second tap starts nothing.
  bool _busy = false;

  Future<void> _unlock() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final unlock = widget.onUnlock;
      if (unlock != null) {
        await unlock();
      } else {
        await requestAdultModeOn(context);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _AdultBadge(
                icon: Icons.lock_outline_rounded, tinted: !widget.framed),
            const SizedBox(width: KiroTokens.gutterMd),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Semantics(
                    header: true,
                    child: Text(widget.title, style: KiroText.titleLg),
                  ),
                  const SizedBox(height: KiroTokens.gutterXs),
                  Text(
                    widget.body,
                    style: KiroText.bodyMd
                        .copyWith(color: KiroTokens.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: KiroTokens.gutterLg),
        KiroButton(
          key: AdultLockedPanel.unlockKey,
          label: kAdultUnlockLabel,
          semanticLabel: 'Unlock 18+ mode',
          icon: Icons.lock_open_rounded,
          large: true,
          expand: true,
          loading: _busy,
          onPressed: _unlock,
        ),
      ],
    );
    if (!widget.framed) return content;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: KiroTokens.surfaceContainer,
        borderRadius: KiroTokens.borderMd,
        border: Border.all(color: KiroTokens.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(KiroTokens.gutterLg),
        child: content,
      ),
    );
  }
}

/// What [AdultHiddenNote] says for [count] hidden downloads. A download is
/// an anime episode or a manga chapter: the count is of both.
String adultHiddenDownloadsLine(int count) => count == 1
    ? '1 download is hidden while 18+ mode is off'
    : '$count downloads are hidden while 18+ mode is off';

/// Said in My List and the watch history when all that is in them is hidden,
/// so an emptied list does not look like a lost one.
const String kAdultHiddenTitlesLine =
    'Your 18+ titles are hidden while 18+ mode is off';

/// The one line left where downloads of 18+ titles are hidden: how many,
/// why, and the way to bring them back.
///
/// The episodes and chapters themselves are not listed while 18+ mode is
/// off, but they still take room on the phone, and offline this is the only
/// way to the phone's lock (Settings is not reachable there). So the page
/// says they exist, without a name or a cover. Draws nothing for a [count]
/// of zero.
class AdultHiddenNote extends StatefulWidget {
  const AdultHiddenNote(
      {super.key, required this.count, this.line, this.onUnlock});

  /// How many downloads are hidden.
  final int count;

  /// What it says in place of [adultHiddenDownloadsLine] (a list of titles).
  final String? line;

  /// What Unlock does in place of asking the phone's lock (tests).
  final Future<void> Function()? onUnlock;

  static const Key unlockKey = ValueKey('adult-hidden-unlock');

  @override
  State<AdultHiddenNote> createState() => _AdultHiddenNoteState();
}

class _AdultHiddenNoteState extends State<AdultHiddenNote> {
  /// True while the phone is asking, so a second tap starts nothing.
  bool _busy = false;

  Future<void> _unlock() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final unlock = widget.onUnlock;
      if (unlock != null) {
        await unlock();
      } else {
        await requestAdultModeOn(context);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.count <= 0) return const SizedBox.shrink();
    return DecoratedBox(
      decoration: BoxDecoration(
        color: KiroTokens.surfaceContainer,
        borderRadius: KiroTokens.borderMd,
        border: Border.all(color: KiroTokens.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(KiroTokens.gutterMd,
            KiroTokens.gutterXs, KiroTokens.gutterSm, KiroTokens.gutterXs),
        child: Row(
          children: [
            const Icon(Icons.lock_outline_rounded,
                size: 18, color: KiroTokens.tertiary),
            const SizedBox(width: KiroTokens.gutterSm),
            Expanded(
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(vertical: KiroTokens.gutterSm),
                child: Text(
                  widget.line ?? adultHiddenDownloadsLine(widget.count),
                  style: KiroText.bodySm.copyWith(
                    color: KiroTokens.onSurfaceVariant,
                    fontFeatures: KiroText.tabular,
                  ),
                ),
              ),
            ),
            const SizedBox(width: KiroTokens.gutterSm),
            KiroButton(
              key: AdultHiddenNote.unlockKey,
              label: kAdultLockedNoticeUnlock,
              semanticLabel: 'Unlock 18+ mode',
              icon: Icons.lock_open_rounded,
              primary: false,
              loading: _busy,
              onPressed: _unlock,
            ),
          ],
        ),
      ),
    );
  }
}

/// The question: an 18+ badge, the question and what it means, the two
/// answers as choice rows (No selected), and Continue.
class AdultModeQuestionSheet extends StatefulWidget {
  const AdultModeQuestionSheet({super.key});

  @override
  State<AdultModeQuestionSheet> createState() => _AdultModeQuestionSheetState();
}

class _AdultModeQuestionSheetState extends State<AdultModeQuestionSheet> {
  bool _on = false;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(KiroTokens.gutterLg,
            KiroTokens.gutterSm, KiroTokens.gutterLg, KiroTokens.gutterLg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The sheet theme draws the drag handle (showDragHandle).
            const Align(alignment: Alignment.centerLeft, child: _AdultBadge()),
            const SizedBox(height: KiroTokens.gutterMd),
            Semantics(
              header: true,
              child: const Text(kAdultModeQuestion, style: KiroText.headlineMd),
            ),
            const SizedBox(height: KiroTokens.gutterSm),
            Text(
              kAdultModeExplainer,
              style:
                  KiroText.bodyMd.copyWith(color: KiroTokens.onSurfaceVariant),
            ),
            const SizedBox(height: KiroTokens.gutterLg),
            _ChoiceRow(
              label: kAdultModeNoLabel,
              icon: Icons.visibility_off_outlined,
              selected: !_on,
              onTap: () => setState(() => _on = false),
            ),
            const SizedBox(height: KiroTokens.gutterSm),
            _ChoiceRow(
              label: kAdultModeYesLabel,
              icon: Icons.eighteen_up_rating_outlined,
              selected: _on,
              onTap: () => setState(() => _on = true),
            ),
            const SizedBox(height: KiroTokens.gutterLg),
            KiroButton(
              key: const ValueKey('adult-mode-continue'),
              label: kAdultModeContinueLabel,
              icon: Icons.check_rounded,
              large: true,
              expand: true,
              onPressed: () => Navigator.of(context).pop(_on),
            ),
          ],
        ),
      ),
    );
  }
}

class _AdultBadge extends StatelessWidget {
  const _AdultBadge({
    this.icon = Icons.eighteen_up_rating_outlined,
    this.tinted = false,
  });

  final IconData icon;

  /// A wash of the icon's own colour in place of the opaque tile: for a
  /// surface that is not one of this design's, which the tile's fixed shade
  /// would not sit on.
  final bool tinted;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: tinted
            ? KiroTokens.tertiary.withValues(alpha: 0.10)
            : KiroTokens.surfaceContainerHigh,
        borderRadius: KiroTokens.borderMd,
        border: Border.all(
            color: tinted
                ? KiroTokens.tertiary.withValues(alpha: 0.28)
                : KiroTokens.outlineVariant),
      ),
      child: Icon(icon, color: KiroTokens.tertiary, size: 22),
    );
  }
}

/// One answer: a `surface-container` row with a hairline, a radio mark on
/// the right. The selected row takes the `primary` hairline and mark.
class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? KiroTokens.primary : KiroTokens.onSurfaceVariant;
    return Semantics(
      button: true,
      inMutuallyExclusiveGroup: true,
      checked: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: KiroTokens.stateChange,
          curve: KiroTokens.stateChangeCurve,
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(
              horizontal: KiroTokens.gutterMd, vertical: KiroTokens.gutterSm),
          decoration: BoxDecoration(
            color: selected
                ? KiroTokens.surfaceContainerHigh
                : KiroTokens.surfaceContainer,
            borderRadius: KiroTokens.borderMd,
            border: Border.all(
                color:
                    selected ? KiroTokens.primary : KiroTokens.outlineVariant),
          ),
          child: Row(
            children: [
              Icon(icon, size: 20, color: fg),
              const SizedBox(width: KiroTokens.gutterMd),
              Expanded(
                child: Text(
                  label,
                  style: KiroText.titleMd.copyWith(
                      color: selected
                          ? KiroTokens.onSurface
                          : KiroTokens.onSurfaceVariant),
                ),
              ),
              const SizedBox(width: KiroTokens.gutterSm),
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                size: 20,
                color: fg,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The Settings row for 18+ mode, styled like the other switches there.
///
/// [highlight] (Settings opened from a title's adult-content banner) scrolls
/// the row into view and lights it up for a moment.
class AdultModeRow extends StatefulWidget {
  const AdultModeRow({super.key, this.highlight = false});

  final bool highlight;

  /// How long the row stays lit when [highlight] is on.
  static const Duration highlightFor = Duration(milliseconds: 1400);

  @override
  State<AdultModeRow> createState() => _AdultModeRowState();
}

class _AdultModeRowState extends State<AdultModeRow> {
  late bool _lit = widget.highlight;
  Timer? _fade;

  @override
  void initState() {
    super.initState();
    if (!widget.highlight) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      Scrollable.ensureVisible(
        context,
        alignment: 0.3,
        duration: reduce ? Duration.zero : const Duration(milliseconds: 300),
        curve: KiroTokens.surfaceEnterCurve,
      );
      _fade = Timer(AdultModeRow.highlightFor, () {
        if (mounted) setState(() => _lit = false);
      });
    });
  }

  @override
  void dispose() {
    _fade?.cancel();
    super.dispose();
  }

  /// True while the phone is asking for its lock, so a second tap on the
  /// row does not start a second request.
  bool _unlocking = false;

  /// Off is applied and confirmed at once. On is only a request: the switch
  /// is drawn from the flag, so it moves, and the notice shows, only once
  /// the phone has confirmed the viewer.
  void _set(bool on) {
    if (!on) {
      unawaited(applyAdultMode(false, answered: true));
      showAdultModeNotice(false);
      return;
    }
    if (_unlocking) return;
    _unlocking = true;
    unawaited(
        requestAdultModeOn(context).whenComplete(() => _unlocking = false));
  }

  @override
  Widget build(BuildContext context) {
    final mode = AdultMode.instance;
    return AnimatedContainer(
      key: const ValueKey('adult-mode-row'),
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeOut,
      color: _lit ? kAdultModeRowHighlight : Colors.transparent,
      child: Obx(() {
        final on = mode.enabled.value;
        return KiroListRow(
          icon: Icons.eighteen_up_rating_outlined,
          title: '18+ mode',
          subtitle: kAdultModeSummary,
          subtitleMaxLines: 3,
          trailing: KiroSwitch(value: on, onChanged: _set),
          onTap: () => _set(!on),
        );
      }),
    );
  }
}

/// The wash behind the Settings row while it is highlighted.
const Color kAdultModeRowHighlight = Color(0x333EB489);

// ── Adult-content banner on a title's page ──────────────────────────────────

/// The banner's headline.
const String kAdultBannerTitle = 'Adult content (18+)';

/// The banner's subline while 18+ mode is on.
const String kAdultBannerOnLine =
    'This title is for adults only. 18+ mode is on \u2014 tap to change.';

/// The banner's subline while 18+ mode is off.
const String kAdultBannerOffLine =
    'This title is for adults only and is locked while 18+ mode is off. '
    'Tap to change.';

/// The warning tone of the banner: `error` text on a dark tint of its hue,
/// distinct from the saffron Hindi tag. Text on fill is well over 4.5:1.
const Color kAdultBannerTone = KiroTokens.error;
const Color kAdultBannerFill = Color(0xFF2A1517);
const Color kAdultBannerBorder = Color(0x80FFB4AB);

/// The warning on the detail page of a title the backend marks adult. Its
/// subline follows 18+ mode live, so coming back from Settings shows the new
/// state; a tap calls [onTap] (the page opens Settings at the toggle).
class AdultTitleBanner extends StatelessWidget {
  const AdultTitleBanner({super.key, required this.onTap, this.mode});

  final VoidCallback onTap;

  /// The flag to follow; the app's own when null.
  final AdultMode? mode;

  @override
  Widget build(BuildContext context) {
    final flag = mode ?? AdultMode.instance;
    return Obx(() {
      final on = flag.enabled.value;
      final line = on ? kAdultBannerOnLine : kAdultBannerOffLine;
      return Semantics(
        button: true,
        label: '$kAdultBannerTitle. $line',
        excludeSemantics: true,
        onTap: onTap,
        child: Material(
          color: kAdultBannerFill,
          shape: const RoundedRectangleBorder(
            borderRadius: KiroTokens.borderMd,
            side: BorderSide(color: kAdultBannerBorder),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: KiroTokens.gutterMd,
                    vertical: KiroTokens.gutterSm + 2),
                child: Row(
                  children: [
                    const Icon(Icons.eighteen_up_rating_outlined,
                        size: 24, color: kAdultBannerTone),
                    const SizedBox(width: KiroTokens.gutterMd),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(kAdultBannerTitle,
                              style: KiroText.labelLg
                                  .copyWith(color: kAdultBannerTone)),
                          const SizedBox(height: 2),
                          Text(line,
                              style: KiroText.bodySm.copyWith(
                                  color: KiroTokens.onSurfaceVariant)),
                        ],
                      ),
                    ),
                    const SizedBox(width: KiroTokens.gutterSm),
                    const Icon(Icons.chevron_right_rounded,
                        size: 20, color: KiroTokens.onSurfaceVariant),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    });
  }
}
