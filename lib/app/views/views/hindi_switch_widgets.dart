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
  if (yes) applyShowHindi(true, language: language);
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
      void set(bool v) => applyShowHindi(v, language: pref);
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
