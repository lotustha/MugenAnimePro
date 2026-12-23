import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/preferred_language.dart';
import 'package:suraj_anime/app/views/views/preferred_language_widgets.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

/// Text and buttons stop growing with the window here, as on onboarding.
const double _kMaxContentWidth = 560;

/// How far below its place the content starts as it eases in.
const double _kRise = 12;

/// Where Home goes once the page is answered: the app's home by default.
void _openHome() => Get.offAllNamed(Routes.HOME_SCREEN);

/// The one-time language step, shown after sign-in or sign-up when neither
/// the phone nor the account has an answer.
///
/// Every language is a chip, all visible at once; one tap selects, Continue
/// saves and opens Home. Skip, top right as on onboarding, keeps today's
/// behaviour (Hindi first) and is remembered, so the question is not asked
/// again.
class PreferredLanguageView extends StatefulWidget {
  const PreferredLanguageView({super.key, this.language, this.onDone});

  /// The stored choice; the app's own when null.
  final PreferredLanguage? language;

  /// Leaves the page once answered; opens Home when null.
  final VoidCallback? onDone;

  static const Key skipKey = ValueKey<String>('language-page-skip');
  static const Key continueKey = ValueKey<String>('language-page-continue');

  @override
  State<PreferredLanguageView> createState() => _PreferredLanguageViewState();
}

class _PreferredLanguageViewState extends State<PreferredLanguageView> {
  late final PreferredLanguage _pref =
      widget.language ?? PreferredLanguage.instance;
  String? _code;
  bool _left = false;
  Worker? _accountAnswer;

  @override
  void initState() {
    super.initState();
    refreshLanguageList(language: _pref);
    // The account sync may land after the page opened, with an answer made
    // on another phone: take it and move on instead of asking.
    _accountAnswer = ever<int>(_pref.changes, (_) {
      if (_pref.answered) _leave();
    });
  }

  @override
  void dispose() {
    _accountAnswer?.dispose();
    super.dispose();
  }

  void _leave() {
    if (_left || !mounted) return;
    _left = true;
    (widget.onDone ?? _openHome)();
  }

  void _answer(LanguagePick pick) {
    if (_left) return;
    _accountAnswer?.dispose();
    _accountAnswer = null;
    applyLanguagePick(pick, language: _pref);
    // English or Japanese hide the Hindi titles: say so once, over Home.
    final name = _pref.nameOf(pick.code);
    if (name != null && !_pref.showHindi) {
      showLanguageNotice(name, hindiHidden: true);
    }
    _leave();
  }

  @override
  Widget build(BuildContext context) {
    final gutter = pageGutter(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return KiroPage(
      child: Scaffold(
        backgroundColor: KiroTokens.background,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Skip: quiet, top right, the onboarding page's own.
              Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: EdgeInsets.only(top: 4, right: gutter - 12),
                  child: TextButton(
                    key: PreferredLanguageView.skipKey,
                    onPressed: () => _answer(const LanguagePick.skip()),
                    style: TextButton.styleFrom(
                      foregroundColor: KiroTokens.onSurfaceVariant,
                      minimumSize: const Size(48, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    child: Text(
                      kLanguageSkipLabel,
                      style: KiroText.labelMd
                          .copyWith(color: KiroTokens.onSurfaceVariant),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints:
                        const BoxConstraints(maxWidth: _kMaxContentWidth),
                    child: SingleChildScrollView(
                      padding: EdgeInsets.symmetric(horizontal: gutter),
                      child: _EaseIn(
                        reduceMotion: reduceMotion,
                        child: _body(),
                      ),
                    ),
                  ),
                ),
              ),
              Center(
                child: ConstrainedBox(
                  constraints:
                      const BoxConstraints(maxWidth: _kMaxContentWidth),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(gutter, 16, gutter, 32),
                    child: KiroPrimaryButton(
                      key: PreferredLanguageView.continueKey,
                      height: 48,
                      label: kLanguageContinueLabel,
                      onPressed: _code == null
                          ? null
                          : () => _answer(LanguagePick(_code)),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const LanguageBadge(size: 48),
        const SizedBox(height: KiroTokens.gutterXl),
        Semantics(
          header: true,
          child: const Text(kLanguageQuestion, style: KiroText.displayLgMobile),
        ),
        const SizedBox(height: KiroTokens.gutterSm),
        Text(
          kLanguageExplainer,
          style: KiroText.bodyMd.copyWith(color: KiroTokens.onSurfaceVariant),
        ),
        const SizedBox(height: KiroTokens.gutterXl),
        Obx(() {
          _pref.changes.value;
          return LanguageChips(
            languages: _pref.languages,
            selected: _code,
            onSelected: (c) => setState(() => _code = c),
          );
        }),
      ],
    );
  }
}

/// Fades the page's content in from a little below, once, on the design's
/// surface-enter timing. Still under reduced motion.
class _EaseIn extends StatelessWidget {
  const _EaseIn({required this.child, required this.reduceMotion});

  final Widget child;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    if (reduceMotion) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: KiroTokens.surfaceEnter,
      curve: KiroTokens.surfaceEnterCurve,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
            offset: Offset(0, (1 - t) * _kRise), child: child),
      ),
      child: child,
    );
  }
}
