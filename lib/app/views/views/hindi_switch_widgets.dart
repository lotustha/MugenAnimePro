import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/sources/home_filter.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_parts.dart';
import 'package:suraj_anime/app/utils/preferred_language.dart';
import 'package:suraj_anime/app/views/views/preferred_language_widgets.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

/// The Settings row's title.
const String kShowHindiRowTitle = 'Show Hindi anime';

/// The row's subtitle with Hindi on, and with it off.
const String kShowHindiOnSummary = 'Hindi and Sub/Dub titles together.';
const String kShowHindiOffSummary =
    'Only Sub/Dub titles. Your lists and downloads stay.';

/// The offer a Hindi chip makes while Hindi is off.
const String kHindiOffTitle = 'Hindi anime is off';
const String kHindiOffMessage =
    'Turn it on to see Hindi titles on Home, in Search and in View all.';
const String kHindiTurnOnLabel = 'Turn on Hindi';
const String kHindiNotNowLabel = 'Not now';

/// Stores the Hindi switch and sends it to the account, once the account
/// has been read (see [sendLanguageToAccount]). The `all_hindi` topic
/// follows on its own (NotificationService listens). [push] replaces the
/// `/user` sync in tests.
void applyShowHindi(bool on,
    {PreferredLanguage? language, void Function()? push}) {
  final pref = language ?? PreferredLanguage.instance;
  if (pref.storedShowHindi == on) return;
  pref.setShowHindi(on);
  sendLanguageToAccount(pref, push: push);
}

/// Test seam: answers the offer without a sheet.
@visibleForTesting
Future<bool> Function()? offerHindiOnOverride;

/// Asks whether to turn Hindi back on. Turns it on and resolves true when
/// the viewer agrees; false when they decline or dismiss the sheet.
Future<bool> offerHindiOn(BuildContext context,
    {PreferredLanguage? language}) async {
  final override = offerHindiOnOverride;
  final yes = override != null
      ? await override()
      : await KiroSheet.show<bool>(
            context,
            child: const HindiOffSheet(),
          ) ??
          false;
  if (yes) {
    applyShowHindi(true, language: language);
    if (context.mounted) {
      await askAudioAfterHindiSwitch(context, on: true, language: language);
    }
  }
  return yes;
}

/// A tap on a language chip (Home, Search, View all). While Hindi is off
/// the Hindi chip offers to turn Hindi back on, and selects itself only if
/// the viewer agrees; every other tap selects at once.
Future<void> tapLanguageChip(
  BuildContext context,
  LanguageFilter chip, {
  required bool hindiOn,
  required void Function(LanguageFilter chip) select,
  PreferredLanguage? language,
}) async {
  if (chip != LanguageFilter.hindi || hindiOn) return select(chip);
  final on = await offerHindiOn(context, language: language);
  if (on) select(chip);
}

/// The audio question the Hindi switch raises once it has moved.
enum HindiAudioAsk {
  /// Hindi went off, and the audio the viewer asked for is not on Sub/Dub
  /// titles (Hindi, a regional language, or none chosen, which starts on
  /// Hindi): offer Japanese with English subtitles or the English dub.
  subDubAudio,

  /// Hindi came back on while another language is preferred: offer Hindi.
  hindiAudio,
}

/// Which question follows the switch moving to [on], with [code] the
/// preferred language at that moment; null when the language already fits.
HindiAudioAsk? audioAskAfterHindiSwitch(
    {required bool on, required String? code}) {
  if (!on) {
    return kHindiOffLanguages.contains(code) ? null : HindiAudioAsk.subDubAudio;
  }
  return code == null || code == 'hi' ? null : HindiAudioAsk.hindiAudio;
}

/// The Sub/Dub audio sheet's words.
const String kSubDubAudioTitle = 'Pick your audio';
const String kSubDubAudioMessage =
    'Sub/Dub titles have no Hindi audio. Which should videos start in?';
const String kJapaneseSubLabel = 'Japanese, English subtitles';
const String kEnglishDubLabel = 'English dub';

/// The Hindi audio sheet's words.
const String kHindiAudioTitle = 'Make Hindi your audio?';
const String kHindiAudioMessage =
    'Videos start in Hindi when it is available. You can change this in '
    'Preferred language.';
const String kUseHindiLabel = 'Use Hindi';
String keepLanguageLabel(String? name) =>
    name == null ? 'Keep my choice' : 'Keep $name';

/// Test seam: answers the audio question without a sheet (a language code,
/// or null for Not now / Keep).
@visibleForTesting
Future<String?> Function(HindiAudioAsk ask)? askAudioOverride;

/// The Settings switch: moves Hindi to [on], then asks about the audio
/// when the preferred language no longer fits ([audioAskAfterHindiSwitch]).
Future<void> setShowHindiAndAskAudio(BuildContext context, bool on,
    {PreferredLanguage? language}) async {
  final pref = language ?? PreferredLanguage.instance;
  if (pref.showHindi == on) return;
  applyShowHindi(on, language: pref);
  await askAudioAfterHindiSwitch(context, on: on, language: pref);
}

/// Asks the audio question for a switch now at [on], and stores the answer
/// as the preferred language (Japanese and English keep Hindi off; Hindi
/// keeps it on). Not now / Keep leaves the language as it is.
Future<void> askAudioAfterHindiSwitch(BuildContext context,
    {required bool on, PreferredLanguage? language}) async {
  final pref = language ?? PreferredLanguage.instance;
  final ask = audioAskAfterHindiSwitch(on: on, code: pref.code);
  if (ask == null) return;
  final override = askAudioOverride;
  final String? code;
  if (override != null) {
    code = await override(ask);
  } else {
    if (!context.mounted) return;
    code = await KiroSheet.show<String>(
      context,
      child: ask == HindiAudioAsk.subDubAudio
          ? const SubDubAudioSheet()
          : HindiAudioSheet(keepName: pref.nameOf(pref.code)),
    );
  }
  // Answered after the switch moved again: the answer was for the old one.
  if (code == null || pref.showHindi != on) return;
  applyLanguagePick(LanguagePick(code), language: pref);
}

/// Hindi just went off: Japanese with English subtitles, or the English
/// dub. Pops the chosen code, or null for Not now.
class SubDubAudioSheet extends StatelessWidget {
  const SubDubAudioSheet({super.key});

  static const Key japaneseKey = ValueKey<String>('subdub-audio-ja');
  static const Key englishKey = ValueKey<String>('subdub-audio-en');
  static const Key notNowKey = ValueKey<String>('subdub-audio-not-now');

  @override
  Widget build(BuildContext context) {
    return _AudioSheetBody(
      title: kSubDubAudioTitle,
      message: kSubDubAudioMessage,
      actions: [
        KiroButton(
          key: japaneseKey,
          label: kJapaneseSubLabel,
          icon: Icons.subtitles_rounded,
          large: true,
          expand: true,
          onPressed: () => Navigator.of(context).pop('ja'),
        ),
        const SizedBox(height: KiroTokens.gutterSm),
        KiroButton(
          key: englishKey,
          label: kEnglishDubLabel,
          icon: Icons.record_voice_over_rounded,
          primary: false,
          large: true,
          expand: true,
          onPressed: () => Navigator.of(context).pop('en'),
        ),
        const SizedBox(height: KiroTokens.gutterXs),
        Center(
          child: KiroTextAction(
            key: notNowKey,
            label: kHindiNotNowLabel,
            color: KiroTokens.onSurfaceVariant,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
      ],
    );
  }
}

/// Hindi just came back on: offer Hindi as the audio, or keep [keepName].
/// Pops `hi`, or null to keep.
class HindiAudioSheet extends StatelessWidget {
  const HindiAudioSheet({super.key, this.keepName});

  final String? keepName;

  static const Key useHindiKey = ValueKey<String>('hindi-audio-use');
  static const Key keepKey = ValueKey<String>('hindi-audio-keep');

  @override
  Widget build(BuildContext context) {
    return _AudioSheetBody(
      title: kHindiAudioTitle,
      message: kHindiAudioMessage,
      actions: [
        KiroButton(
          key: useHindiKey,
          label: kUseHindiLabel,
          icon: Icons.check_rounded,
          large: true,
          expand: true,
          onPressed: () => Navigator.of(context).pop('hi'),
        ),
        const SizedBox(height: KiroTokens.gutterXs),
        Center(
          child: KiroTextAction(
            key: keepKey,
            label: keepLanguageLabel(keepName),
            color: KiroTokens.onSurfaceVariant,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
      ],
    );
  }
}

/// Title, message and actions laid out as [HindiOffSheet] is.
class _AudioSheetBody extends StatelessWidget {
  const _AudioSheetBody(
      {required this.title, required this.message, required this.actions});

  final String title;
  final String message;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(KiroTokens.gutterLg,
          KiroTokens.gutterSm, KiroTokens.gutterLg, KiroTokens.gutterLg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: KiroText.headlineMd),
          ),
          const SizedBox(height: KiroTokens.gutterSm),
          Text(
            message,
            style: KiroText.bodyMd.copyWith(color: KiroTokens.onSurfaceVariant),
          ),
          const SizedBox(height: KiroTokens.gutterLg),
          ...actions,
        ],
      ),
    );
  }
}

/// The offer's sheet body: what is off, how to bring it back, the button
/// and a quiet Not now.
class HindiOffSheet extends StatelessWidget {
  const HindiOffSheet({super.key});

  static const Key turnOnKey = ValueKey<String>('hindi-off-turn-on');
  static const Key notNowKey = ValueKey<String>('hindi-off-not-now');

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(KiroTokens.gutterLg,
          KiroTokens.gutterSm, KiroTokens.gutterLg, KiroTokens.gutterLg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(kHindiOffTitle, style: KiroText.headlineMd),
          ),
          const SizedBox(height: KiroTokens.gutterSm),
          Text(
            kHindiOffMessage,
            style: KiroText.bodyMd.copyWith(color: KiroTokens.onSurfaceVariant),
          ),
          const SizedBox(height: KiroTokens.gutterLg),
          KiroButton(
            key: turnOnKey,
            label: kHindiTurnOnLabel,
            icon: Icons.check_rounded,
            large: true,
            expand: true,
            onPressed: () => Navigator.of(context).pop(true),
          ),
          const SizedBox(height: KiroTokens.gutterXs),
          Center(
            child: KiroTextAction(
              key: notNowKey,
              label: kHindiNotNowLabel,
              color: KiroTokens.onSurfaceVariant,
              onPressed: () => Navigator.of(context).pop(false),
            ),
          ),
        ],
      ),
    );
  }
}

/// The Settings row: a switch for Hindi titles on Home, Search and View
/// all. Continue watching, My List and downloads are not affected.
class ShowHindiRow extends StatelessWidget {
  const ShowHindiRow({super.key, this.language});

  final PreferredLanguage? language;

  static const Key rowKey = ValueKey<String>('show-hindi-row');

  @override
  Widget build(BuildContext context) {
    final pref = language ?? PreferredLanguage.instance;
    return Obx(() {
      pref.changes.value;
      final on = pref.showHindi;
      void set(bool v) => setShowHindiAndAskAudio(context, v, language: pref);
      return KiroListRow(
        key: rowKey,
        icon: Icons.live_tv_rounded,
        title: kShowHindiRowTitle,
        subtitle: on ? kShowHindiOnSummary : kShowHindiOffSummary,
        subtitleMaxLines: 2,
        trailing: KiroSwitch(value: on, onChanged: set),
        onTap: () => set(!on),
      );
    });
  }
}
