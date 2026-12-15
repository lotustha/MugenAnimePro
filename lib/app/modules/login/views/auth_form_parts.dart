import 'package:flutter/material.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/widget/ui/kiro_mark.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';
// The parts sign-in and create-account share, from
// docs/design/kiro-stitch/sign_in and create_account: the page frame, the
// Google button, the "or" rule and the quiet text link.

/// How long a control takes to change colour; nothing when the system asks
/// for no animations.
Duration _stateChange(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 120);

/// The frame of an entry form: the wordmark, the page [title], the form
/// under it and a [footer].
///
/// On a phone the footer rests at the foot of the screen. When the form does
/// not fit (a small screen, large text, the keyboard up) the whole page
/// scrolls and the footer follows the form.
///
/// On a tablet all of it is one card in the middle of the page, the footer
/// inside it under the form: a form at the top of an empty page with its
/// footer a screen away reads as two things. When the card does not fit
/// (the keyboard up, large text) the page scrolls it.
class AuthFormPage extends StatefulWidget {
  const AuthFormPage({
    super.key,
    required this.title,
    required this.form,
    required this.footer,
  });

  final String title;
  final Widget form;
  final Widget footer;

  /// The card the form sits in on a tablet. There is none on a phone.
  static const Key cardKey = ValueKey<String>('auth-form-card');

  /// A phone's width of form on a tablet, not a field a foot wide.
  static const double _maxWidth = 480;

  /// What the card puts around the form: 480 of form is 560 of card.
  static const double _cardPadding = 40;

  @override
  State<AuthFormPage> createState() => _AuthFormPageState();
}

class _AuthFormPageState extends State<AuthFormPage> {
  /// Holds the form across the two layouts. A tablet's window can be made
  /// as narrow as a phone's (split screen) and wide again: the fields move
  /// with their focus, their selection and the keyboard, instead of being
  /// built again.
  final GlobalKey _formKey = GlobalKey(debugLabel: 'auth form');

  @override
  Widget build(BuildContext context) {
    final head = <Widget>[
      const Align(
        alignment: AlignmentDirectional.centerStart,
        child: KiroWordmark(style: KiroText.sectionTitle),
      ),
      const SizedBox(height: 16),
      Semantics(
        header: true,
        child: Text(widget.title, style: KiroText.headlineMd),
      ),
      const SizedBox(height: 24),
      KeyedSubtree(key: _formKey, child: widget.form),
    ];
    return KiroPage(
      child: GestureDetector(
        // A tap outside a field puts the keyboard away.
        onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
        child: Scaffold(
          backgroundColor: KiroTokens.background,
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, viewport) => SingleChildScrollView(
                child: context.isTabletUi
                    ? _card(context, viewport, head)
                    : _page(viewport, head),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The phone's page: the form from the top, the footer at the foot.
  Widget _page(BoxConstraints viewport, List<Widget> head) {
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: viewport.maxHeight,
          maxWidth: AuthFormPage._maxWidth,
        ),
        child: Padding(
          // 32 above and below in the design. The footer's link
          // brings 14 of tap padding where the design has 8, so
          // the foot gives those 6 back.
          padding: const EdgeInsets.fromLTRB(kPageGutter, 32, kPageGutter, 26),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 16),
                  ...head,
                ],
              ),
              widget.footer,
            ],
          ),
        ),
      ),
    );
  }

  /// The tablet's card, in the middle of the page while it fits.
  Widget _card(
      BuildContext context, BoxConstraints viewport, List<Widget> head) {
    const padding = AuthFormPage._cardPadding;
    return ConstrainedBox(
      // At least the page, so the card is centred in it; taller than the
      // page (the keyboard up, large text) it scrolls.
      constraints: BoxConstraints(minHeight: viewport.maxHeight),
      child: Center(
        child: Padding(
          padding: EdgeInsets.symmetric(
              horizontal: pageGutter(context), vertical: 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
                maxWidth: AuthFormPage._maxWidth + 2 * padding),
            child: DecoratedBox(
              key: AuthFormPage.cardKey,
              decoration: BoxDecoration(
                color: KiroTokens.surfaceContainer,
                border: Border.all(color: KiroTokens.outlineVariant),
                borderRadius: BorderRadius.circular(kSheetRadius),
              ),
              child: Padding(
                // The footer's link brings 13 of tap padding under its
                // text, so the foot gives them back: 40 under the line, as
                // above the wordmark.
                padding: const EdgeInsets.fromLTRB(
                    padding, padding, padding, padding - 13),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [...head, widget.footer],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Continue with Google": a full-width `surface` pill with a `border`
/// outline, the Google logo and the label.
class GoogleSignInButton extends StatelessWidget {
  const GoogleSignInButton({super.key, required this.onPressed});

  /// Null disables the button, as while a request is out.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return OutlinedButton(
      onPressed: onPressed,
      style: ButtonStyle(
        animationDuration: _stateChange(context),
        minimumSize: const WidgetStatePropertyAll(Size.fromHeight(48)),
        padding:
            const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 24)),
        visualDensity: VisualDensity.standard,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: const WidgetStatePropertyAll(StadiumBorder()),
        textStyle: const WidgetStatePropertyAll(KiroText.labelLg),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        backgroundColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.pressed) ||
                    states.contains(WidgetState.hovered)
                ? KiroTokens.surfaceContainerHigh
                : KiroTokens.surfaceContainer),
        foregroundColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.disabled)
                ? KiroTokens.outline
                : KiroTokens.onSurface),
        side: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.focused)
                ? const BorderSide(color: KiroTokens.onSurface, width: 2)
                : const BorderSide(color: KiroTokens.outlineVariant)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // The Google logo keeps its own four colours: it is content.
          Opacity(
            opacity: enabled ? 1 : 0.5,
            child: Image.asset(
              'assets/logo/google.png',
              width: 20,
              height: 20,
              excludeFromSemantics: true,
              errorBuilder: (_, __, ___) =>
                  const SizedBox(width: 20, height: 20),
            ),
          ),
          const SizedBox(width: 12),
          const Flexible(
            child: Text(
              'Continue with Google',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

/// A hairline, "or", a hairline: between the Google button and the form.
class OrDivider extends StatelessWidget {
  const OrDivider({super.key});

  @override
  Widget build(BuildContext context) {
    const rule = Expanded(
      child: SizedBox(
          height: 1, child: ColoredBox(color: KiroTokens.outlineVariant)),
    );
    return const ExcludeSemantics(
      child: Row(
        children: [
          rule,
          SizedBox(width: 16),
          Text('or', style: kKiroCaption),
          SizedBox(width: 16),
          rule,
        ],
      ),
    );
  }
}

/// A link written as text: `Forgot password?`, `Create an account`.
///
/// It has no fill and no splash; it answers a press by brightening to
/// `text`. [padding] is part of what can be tapped, so a line of 13 px text
/// is still a target a thumb can hit.
class AuthTextLink extends StatelessWidget {
  const AuthTextLink({
    super.key,
    required this.label,
    required this.onPressed,
    this.color = KiroTokens.onSurfaceVariant,
    this.padding = const EdgeInsets.symmetric(horizontal: 4, vertical: 14),
  });

  final String label;
  final VoidCallback? onPressed;

  /// The colour at rest.
  final Color color;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      style: ButtonStyle(
        animationDuration: _stateChange(context),
        minimumSize: const WidgetStatePropertyAll(Size(0, 44)),
        padding: WidgetStatePropertyAll(padding),
        visualDensity: VisualDensity.standard,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: const WidgetStatePropertyAll(StadiumBorder()),
        textStyle: const WidgetStatePropertyAll(KiroText.labelMd),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return KiroTokens.outline;
          if (states.contains(WidgetState.pressed) ||
              states.contains(WidgetState.hovered) ||
              states.contains(WidgetState.focused)) {
            return KiroTokens.onSurface;
          }
          return color;
        }),
      ),
      child: Text(label),
    );
  }
}

/// The line at the foot of an entry form: a muted [prompt] and the [link]
/// that answers it (`New here?` `Create an account`).
class AuthFooter extends StatelessWidget {
  const AuthFooter({
    super.key,
    required this.prompt,
    required this.link,
    required this.onPressed,
  });

  final String prompt;
  final String link;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    // The design leaves 24 above this line and 8 below it. The link's tap
    // padding (13 a side) takes its share of the 24; the 8 falls inside it.
    return Padding(
      padding: const EdgeInsets.only(top: 11),
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            prompt,
            style: KiroText.bodyMd.copyWith(color: KiroTokens.onSurfaceVariant),
          ),
          AuthTextLink(
            label: link,
            onPressed: onPressed,
            color: KiroTokens.onSurface,
          ),
        ],
      ),
    );
  }
}
