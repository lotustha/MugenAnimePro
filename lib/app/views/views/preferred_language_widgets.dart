import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_parts.dart';
import 'package:suraj_anime/app/utils/preferred_language.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

/// The question, worded once for the page and the sheet.
const String kLanguageQuestion = 'Which language do you watch in?';

/// What the answer does, under the question.
const String kLanguageExplainer =
    'Videos start in this language when it is available. '
    'You can change it anytime in Settings.';

/// The Settings row and the Settings sheet's title.
const String kLanguageRowTitle = 'Preferred language';

/// The Settings row's subtitle while nothing is chosen.
const String kLanguageNotChosen = 'Not chosen. Hindi plays first.';

const String kLanguageContinueLabel = 'Continue';
const String kLanguageSaveLabel = 'Save';
const String kLanguageSkipLabel = 'Skip';

/// The viewer's answer: a language [code], or Skip (a null code).
@immutable
class LanguagePick {
  const LanguagePick(this.code);
  const LanguagePick.skip() : code = null;

  final String? code;

  bool get skipped => code == null;
}

/// Stores [pick] and sends it to the account (see [sendLanguageToAccount]).
/// [push] replaces the `/user` sync in tests.
void applyLanguagePick(
  LanguagePick pick, {
  PreferredLanguage? language,
  void Function()? push,
}) {
  final pref = language ?? PreferredLanguage.instance;
  final code = pick.code;
  if (code == null) {
    pref.skip();
  } else {
    pref.choose(code);
  }
  sendLanguageToAccount(pref, push: push);
}

/// Sends a language or Hindi-switch change to the account with a `/user`
/// sync, once the account has been read this launch.
///
/// The `/user` POST carries the favourites and history too, and right after
/// sign-in (or while the first read is still retrying) the phone does not
/// hold them yet, so a push then would write empty lists over the
/// account's. Until then the change stays pending and
/// [PreferredLanguage.adoptFromServer] has it sent up with the account's
/// lists in place. [push] replaces the `/user` sync in tests.
void sendLanguageToAccount(PreferredLanguage pref, {void Function()? push}) {
  if (!pref.accountWasRead) return;
  if (push != null) {
    push();
  } else if (Get.isRegistered<LocalStorageService>()) {
    Get.find<LocalStorageService>().saveOrUpdateSettingsInServer();
  }
}

/// Starts the once-per-launch `/languages` fetch, when the backend is known.
void refreshLanguageList({PreferredLanguage? language}) {
  if (!Get.isRegistered<LocalStorageService>()) return;
  final pref = language ?? PreferredLanguage.instance;
  unawaited(pref.refreshLanguages(Get.find<LocalStorageService>().dio));
}

/// The confirmation's text. When the pick turned the Hindi switch off
/// (English or Japanese), it says so and where to turn it back on.
String languageNoticeMessage(String name, {bool hindiHidden = false}) =>
    hindiHidden
        ? 'Videos start in $name when it is available. Hindi titles are '
            'now hidden. Turn them back on in Settings.'
        : 'Videos start in $name when it is available.';

/// Confirms a chosen language with an [AppNotice].
void showLanguageNotice(String name, {bool hindiHidden = false}) {
  AppNotice.show(
    title: 'Language saved',
    message: languageNoticeMessage(name, hindiHidden: hindiHidden),
    icon: Icons.translate_rounded,
    duration: Duration(seconds: hindiHidden ? 4 : 2),
  );
}

/// Every language as a chip, all visible at once (a wrap, never a scroll),
/// several to a line and every line centred.
/// One tap selects; the selected chip takes the inverse fill.
class LanguageChips extends StatelessWidget {
  const LanguageChips({
    super.key,
    required this.languages,
    required this.selected,
    required this.onSelected,
  });

  final List<AppLanguage> languages;
  final String? selected;
  final ValueChanged<String> onSelected;

  static Key chipKey(String code) => ValueKey<String>('language-chip-$code');

  @override
  Widget build(BuildContext context) {
    // The wrap takes the whole width it is given, so each line of chips,
    // the shorter last one too, is centred in it (a start-aligned column
    // would otherwise shrink it to its widest line and keep it left).
    return LayoutBuilder(
      builder: (context, constraints) => SizedBox(
        width: constraints.hasBoundedWidth ? constraints.maxWidth : null,
        child: _wrap(),
      ),
    );
  }

  Widget _wrap() {
    return Wrap(
      spacing: KiroTokens.gutterSm,
      alignment: WrapAlignment.center,
      runAlignment: WrapAlignment.center,
      children: [
        for (final l in languages)
          // IntrinsicWidth: a KiroPill centres itself in the width it is
          // given, which in a Wrap is the whole line (one chip per row).
          IntrinsicWidth(
            child: KiroPill(
              key: chipKey(l.code),
              label: l.name,
              selected: l.code == selected,
              onTap: () => onSelected(l.code),
            ),
          ),
      ],
    );
  }
}

/// What the sheet is for: the one-time question on Home (with Skip) or the
/// Settings row (with Save, the current choice preselected).
enum LanguageSheetMode { ask, settings }

/// Opens the language sheet in the 18+ question's look.
///
/// Resolves to the pick, or null when the sheet was dismissed.
Future<LanguagePick?> askPreferredLanguage(
  BuildContext context, {
  LanguageSheetMode mode = LanguageSheetMode.ask,
  PreferredLanguage? language,
}) {
  return showModalBottomSheet<LanguagePick>(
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
    builder: (_) => PreferredLanguageSheet(mode: mode, language: language),
  );
}

/// How long the one-time question waits for the account's answer before it
/// asks anyway (a phone that cannot reach the server).
const Duration kLanguageAccountWait = Duration(seconds: 6);

/// The longest the one-time question waits for the launch messages (the
/// message center's fetch and every dialog it opens). The question waits
/// for them to close however long they are read; this cap is only for a
/// fetch that never completes.
const Duration kLanguageLaunchMessagesWait = Duration(minutes: 3);

/// The longest the one-time question waits for Home to be on top again
/// (a dialog or a screen opened over it) before it leaves the question to
/// the next launch.
const Duration kLanguageHomeWait = Duration(minutes: 3);

/// How often the question looks whether Home is on top again.
const Duration kLanguageHomePoll = Duration(milliseconds: 500);

/// Asks the language question once, for viewers who were signed in before
/// it existed. Home calls it right after the 18+ question's turn, so the two
/// sheets never stack.
///
/// It first waits (bounded) for the account sync: an account that already
/// has an answer, from another phone, is taken and nothing is asked. It then
/// waits for [launchMessages], the message center's run, until its dialogs
/// are closed, however long they are read ([launchMessagesWait] only caps a
/// fetch that never ends). If a dialog or a screen is still over Home, it
/// waits for Home to be on top again (up to [homeWait]) instead of opening
/// over it; past that it leaves the question to the next launch.
/// Dismissing the sheet counts as Skip.
Future<void> maybeAskLanguageOnce(BuildContext context,
    {PreferredLanguage? language,
    Duration accountWait = kLanguageAccountWait,
    Future<void>? launchMessages,
    Duration launchMessagesWait = kLanguageLaunchMessagesWait,
    Duration homeWait = kLanguageHomeWait}) async {
  // Listened to at once: a failed run is only a reason not to wait.
  final messagesDone =
      launchMessages?.then<void>((_) {}, onError: (Object _) {});
  final pref = language ?? PreferredLanguage.instance;
  if (pref.answered || !context.mounted) return;
  refreshLanguageList(language: pref);
  try {
    await pref.accountRead.timeout(accountWait);
  } catch (_) {
    // No answer from the server: ask anyway.
  }
  if (messagesDone != null) {
    try {
      await messagesDone.timeout(launchMessagesWait);
    } catch (_) {
      // A fetch that hangs: ask anyway (a dialog still up is waited for
      // below).
    }
  }
  if (!context.mounted) return;
  if (!await _waitForHomeOnTop(context, homeWait)) return;
  if (pref.answered || !context.mounted) return;

  final pick = await askPreferredLanguage(context, language: pref);
  final answer = pick ?? const LanguagePick.skip();
  applyLanguagePick(answer, language: pref);
  final name = pref.nameOf(answer.code);
  if (name != null) showLanguageNotice(name, hindiHidden: !pref.showHindi);
}

/// Waits until [context]'s route is the current one (nothing over Home), up
/// to [limit]. False when Home went away or stayed covered.
Future<bool> _waitForHomeOnTop(BuildContext context, Duration limit) async {
  var waited = Duration.zero;
  while (true) {
    if (!context.mounted) return false;
    if (ModalRoute.of(context)?.isCurrent != false) return true;
    if (waited >= limit) return false;
    await Future<void>.delayed(kLanguageHomePoll);
    waited += kLanguageHomePoll;
  }
}

/// The sheet: a badge, the question and what it means, every language as a
/// chip, the main button and (when asking) a quiet Skip.
class PreferredLanguageSheet extends StatefulWidget {
  const PreferredLanguageSheet(
      {super.key, this.mode = LanguageSheetMode.ask, this.language});

  final LanguageSheetMode mode;
  final PreferredLanguage? language;

  static const Key continueKey = ValueKey<String>('language-sheet-continue');
  static const Key skipKey = ValueKey<String>('language-sheet-skip');

  @override
  State<PreferredLanguageSheet> createState() => _PreferredLanguageSheetState();
}

class _PreferredLanguageSheetState extends State<PreferredLanguageSheet> {
  late final PreferredLanguage _pref =
      widget.language ?? PreferredLanguage.instance;
  late String? _code = _pref.code;

  bool get _asking => widget.mode == LanguageSheetMode.ask;

  @override
  void initState() {
    super.initState();
    refreshLanguageList(language: _pref);
  }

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
            const Align(
                alignment: Alignment.centerLeft, child: LanguageBadge()),
            const SizedBox(height: KiroTokens.gutterMd),
            Semantics(
              header: true,
              child: Text(_asking ? kLanguageQuestion : kLanguageRowTitle,
                  style: KiroText.headlineMd),
            ),
            const SizedBox(height: KiroTokens.gutterSm),
            Text(
              kLanguageExplainer,
              style:
                  KiroText.bodyMd.copyWith(color: KiroTokens.onSurfaceVariant),
            ),
            const SizedBox(height: KiroTokens.gutterMd),
            // The list may arrive from the server while the sheet is open.
            Obx(() {
              _pref.changes.value;
              return LanguageChips(
                languages: _pref.languages,
                selected: _code,
                onSelected: (c) => setState(() => _code = c),
              );
            }),
            const SizedBox(height: KiroTokens.gutterLg),
            KiroButton(
              key: PreferredLanguageSheet.continueKey,
              label: _asking ? kLanguageContinueLabel : kLanguageSaveLabel,
              icon: Icons.check_rounded,
              large: true,
              expand: true,
              onPressed: _code == null
                  ? null
                  : () => Navigator.of(context).pop(LanguagePick(_code)),
            ),
            if (_asking) ...[
              const SizedBox(height: KiroTokens.gutterXs),
              Center(
                child: KiroTextAction(
                  key: PreferredLanguageSheet.skipKey,
                  label: kLanguageSkipLabel,
                  color: KiroTokens.onSurfaceVariant,
                  onPressed: () =>
                      Navigator.of(context).pop(const LanguagePick.skip()),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The square badge at the top of the sheet and the page.
class LanguageBadge extends StatelessWidget {
  const LanguageBadge({super.key, this.size = 40});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: KiroTokens.surfaceContainerHigh,
        borderRadius: KiroTokens.borderMd,
        border: Border.all(color: KiroTokens.outlineVariant),
      ),
      child: Icon(Icons.translate_rounded,
          color: KiroTokens.tertiary, size: size * 0.55),
    );
  }
}

/// The Settings row: the chosen language, a tap opens the chips.
class PreferredLanguageRow extends StatelessWidget {
  const PreferredLanguageRow({super.key, this.language});

  final PreferredLanguage? language;

  static const Key rowKey = ValueKey<String>('preferred-language-row');

  @override
  Widget build(BuildContext context) {
    final pref = language ?? PreferredLanguage.instance;
    return Obx(() {
      pref.changes.value;
      final name = pref.nameOf(pref.code);
      return KiroListRow(
        key: rowKey,
        icon: Icons.translate_rounded,
        title: kLanguageRowTitle,
        subtitle: name ?? kLanguageNotChosen,
        chevron: true,
        onTap: () async {
          final pick = await askPreferredLanguage(context,
              mode: LanguageSheetMode.settings, language: pref);
          final code = pick?.code;
          if (code == null) return;
          if (code == pref.code && pref.answered) return;
          applyLanguagePick(LanguagePick(code), language: pref);
          final picked = pref.nameOf(code);
          if (picked != null) {
            showLanguageNotice(picked, hindiHidden: !pref.showHindi);
          }
        },
      );
    });
  }
}
