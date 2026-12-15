import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pull_to_refresh/pull_to_refresh.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_parts.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/ui/adaptive.dart';
import 'package:suraj_anime/widget/ui/kiro_scope.dart';
import 'package:suraj_anime/widget/ui/poster_card.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

// The shared pieces of every page restyled in the Kiro look (the anime
// home's language: lib/theme/kiro_tokens.dart, HiAnimeHome/views/kiro/).
//
// Most are drop-in twins of the older lib/widget/ui kit -- same constructor,
// Kiro tokens -- so a page moves over by swapping the class name and keeps
// its behaviour, keys and tooltips: [KiroPageAppBar] for PageAppBar,
// [KiroListRow] / [KiroListGroup] / [KiroSwitch] for AppListRow / AppListGroup
// / AppSwitch, [KiroSearchField] for AppSearchField, [KiroEmptyState] for
// EmptyState, [KiroPill] for FilterPill, [KiroPrimaryButton] /
// [KiroSecondaryButton] for PrimaryButton / SecondaryButton, [KiroSheet] for
// AppSheet and [KiroSurfaceCard] for SurfaceCard.

/// Status and navigation bars over a Kiro page: light icons, the navy page
/// colour under the gesture bar.
const SystemUiOverlayStyle kKiroSystemBars = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.light,
  statusBarBrightness: Brightness.dark,
  systemNavigationBarColor: KiroTokens.background,
  systemNavigationBarIconBrightness: Brightness.light,
);

/// The Material theme of a Kiro page, over the app's: the stray Material
/// pieces a page still draws (spinners, popup menus, text buttons, check
/// boxes, dividers, the text cursor) take the Kiro colours and faces.
///
/// The result is cached per base theme: a fresh ThemeData on every build
/// would compare unequal (its state resolvers are new closures) and rebuild
/// everything under the page that reads the theme -- a scroll view among
/// them, which then loses its place when the window turns.
ThemeData kiroPageTheme(ThemeData base) {
  return _kiroThemes[base] ??= _buildKiroPageTheme(base);
}

final Expando<ThemeData> _kiroThemes = Expando<ThemeData>('kiroPageTheme');

ThemeData _buildKiroPageTheme(ThemeData base) {
  return base.copyWith(
    // Text that names no face of its own reads in Instrument Sans.
    textTheme: base.textTheme.apply(fontFamily: KiroTokens.bodyFont),
    primaryTextTheme:
        base.primaryTextTheme.apply(fontFamily: KiroTokens.bodyFont),
    scaffoldBackgroundColor: KiroTokens.background,
    canvasColor: KiroTokens.background,
    dividerColor: KiroTokens.outlineVariant,
    colorScheme: base.colorScheme.copyWith(
      primary: KiroTokens.primary,
      onPrimary: KiroTokens.onPrimary,
      primaryContainer: KiroTokens.primaryContainer,
      onPrimaryContainer: KiroTokens.onPrimaryContainer,
      secondary: KiroTokens.secondary,
      onSecondary: KiroTokens.onSecondary,
      tertiary: KiroTokens.tertiary,
      onTertiary: KiroTokens.onTertiary,
      error: KiroTokens.error,
      onError: KiroTokens.onError,
      surface: KiroTokens.surface,
      onSurface: KiroTokens.onSurface,
      onSurfaceVariant: KiroTokens.onSurfaceVariant,
      surfaceContainerLowest: KiroTokens.surfaceContainerLowest,
      surfaceContainerLow: KiroTokens.surfaceContainerLow,
      surfaceContainer: KiroTokens.surfaceContainer,
      surfaceContainerHigh: KiroTokens.surfaceContainerHigh,
      surfaceContainerHighest: KiroTokens.surfaceContainerHighest,
      outline: KiroTokens.outline,
      outlineVariant: KiroTokens.outlineVariant,
    ),
    dividerTheme: const DividerThemeData(
        color: KiroTokens.outlineVariant, thickness: 1, space: 1),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: KiroTokens.primary,
      linearTrackColor: KiroTokens.surfaceContainerHigh,
      circularTrackColor: Colors.transparent,
    ),
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: KiroTokens.primary,
      selectionColor: Color(0x662563EB),
      selectionHandleColor: KiroTokens.primary,
    ),
    iconTheme: const IconThemeData(color: KiroTokens.onSurface),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: KiroTokens.primary,
        textStyle: KiroText.labelLg,
        minimumSize: const Size(44, 44),
        shape: const RoundedRectangleBorder(borderRadius: KiroTokens.borderSm),
      ),
    ),
    popupMenuTheme: const PopupMenuThemeData(
      color: KiroTokens.surfaceContainerHigh,
      textStyle: KiroText.bodyMd,
      shape: RoundedRectangleBorder(
        borderRadius: KiroTokens.borderMd,
        side: BorderSide(color: KiroTokens.outlineVariant),
      ),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected)
              ? KiroTokens.primaryContainer
              : Colors.transparent),
      checkColor: WidgetStateProperty.all(KiroTokens.onPrimaryContainer),
      side: const BorderSide(color: KiroTokens.outline, width: 1.5),
      shape: const RoundedRectangleBorder(borderRadius: KiroTokens.borderXs),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected)
              ? KiroTokens.primary
              : KiroTokens.outline),
    ),
    sliderTheme: base.sliderTheme.copyWith(
      activeTrackColor: KiroTokens.primary,
      inactiveTrackColor: KiroTokens.surfaceContainerHighest,
      thumbColor: KiroTokens.primary,
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: KiroTokens.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      shape: kKiroDialogShape,
      titleTextStyle: KiroText.headlineMd,
      contentTextStyle: KiroText.bodyMd,
    ),
  );
}

/// A dialog's frame: radius 12, a hairline.
const ShapeBorder kKiroDialogShape = RoundedRectangleBorder(
  borderRadius: KiroTokens.borderLg,
  side: BorderSide(color: KiroTokens.outlineVariant),
);

/// A whole page in the Kiro look: the shared poster and section pieces take
/// their redesigned faces under it ([KiroScope]), stray Material pieces take
/// [kiroPageTheme], and the system bars go light on navy.
class KiroPage extends StatelessWidget {
  const KiroPage({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: kKiroSystemBars,
      child: Theme(
        data: kiroPageTheme(Theme.of(context)),
        child: KiroScope(child: child),
      ),
    );
  }
}

// ─── App bar ───────────────────────────────────────────────────────────────

/// Scroll distance over which a transparent [KiroPageAppBar] goes solid.
const double kKiroHeaderFadeDistance = 120;

double _solidity(ScrollController scroll) {
  if (!scroll.hasClients || scroll.positions.length != 1) return 0;
  final offset = scroll.offset;
  if (!offset.isFinite) return 0;
  return (offset / kKiroHeaderFadeDistance).clamp(0.0, 1.0);
}

/// The page header of the Kiro home, for every other page: a
/// `surface-container-lowest/95` bar with a hairline under it, a 36 x 36
/// back button, the title in the headline face (headline-md), an optional
/// one-line caption (body-sm, `on-surface-variant`) and actions at the
/// right. 61 dp under the status bar, as the home's header is.
///
/// [transparentUntilScroll] makes it sit over the page's art (in a `Stack`)
/// and go from a dark scrim to solid as that controller scrolls.
class KiroPageAppBar extends StatelessWidget implements PreferredSizeWidget {
  const KiroPageAppBar({
    super.key,
    required this.title,
    this.actions = const [],
    this.leading,
    this.showBack,
    this.caption,
    this.transparentUntilScroll,
    this.onBack,
  });

  final String title;
  final List<Widget> actions;
  final Widget? leading;
  final bool? showBack;
  final String? caption;
  final ScrollController? transparentUntilScroll;

  /// Replaces `Navigator.maybePop` on the back button.
  final VoidCallback? onBack;

  /// 8 + 44 + 8 and the 1 px hairline: the home header's 61.
  static const double height = 61;

  /// The background layer (status strip plus bar), for tests.
  static const backgroundKey = ValueKey('kiroPageAppBarBackground');

  @override
  Size get preferredSize => const Size.fromHeight(height);

  @override
  Widget build(BuildContext context) {
    final canBack = showBack ?? (ModalRoute.of(context)?.canPop ?? false);
    final lead = leading ??
        (canBack
            ? KiroPageIconButton(
                icon: Icons.arrow_back_rounded,
                tooltip: 'Back',
                onPressed: onBack ?? () => Navigator.maybePop(context),
              )
            : null);
    final row = SizedBox(
      height: 44,
      child: Row(
        children: [
          if (lead != null) ...[
            lead,
            const SizedBox(width: KiroTokens.gutterSm - 4),
          ],
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: KiroText.headlineMd,
                  ),
                ),
                if (caption != null && caption!.isNotEmpty)
                  Text(
                    caption!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: KiroText.bodySm
                        .copyWith(color: KiroTokens.onSurfaceVariant),
                  ),
              ],
            ),
          ),
          IconButtonTheme(
            data: IconButtonThemeData(
              style: IconButton.styleFrom(
                foregroundColor: KiroTokens.onSurface,
                iconSize: 22,
                fixedSize: const Size(44, 44),
                minimumSize: const Size(44, 44),
                padding: EdgeInsets.zero,
              ),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: actions),
          ),
        ],
      ),
    );
    // Held at 1.3x: the bar is a fixed 61 tall.
    final content = MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
            lead != null ? KiroTokens.pageMargin - 4 : KiroTokens.pageMargin,
            MediaQuery.paddingOf(context).top + 8,
            KiroTokens.pageMargin - 4,
            8 + 1),
        child: row,
      ),
    );
    final scroll = transparentUntilScroll;
    final Widget body;
    if (scroll == null) {
      body = DecoratedBox(
        key: backgroundKey,
        decoration: const BoxDecoration(
          color: KiroTokens.surfaceContainerLowest95,
          border: Border(bottom: BorderSide(color: KiroTokens.outlineVariant)),
        ),
        child: content,
      );
    } else {
      body = AnimatedBuilder(
        animation: scroll,
        child: content,
        builder: (context, child) {
          final t = _solidity(scroll);
          return Stack(
            fit: StackFit.passthrough,
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: Opacity(
                    opacity: 1 - t,
                    child: const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x99000000), Color(0x00000000)],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    key: backgroundKey,
                    decoration: BoxDecoration(
                      color: KiroTokens.surfaceContainerLowest
                          .withValues(alpha: 0.95 * t),
                      border: Border(
                        bottom: BorderSide(
                            color:
                                KiroTokens.outlineVariant.withValues(alpha: t)),
                      ),
                    ),
                  ),
                ),
              ),
              child!,
            ],
          );
        },
      );
    }
    return AnnotatedRegion<SystemUiOverlayStyle>(
        value: kKiroSystemBars, child: body);
  }
}

/// The home's 36 x 36 icon button (`button-icon`): radius 6,
/// `surface-container` with a hairline, a 20 px icon, in a 44 dp hit box.
/// A null [onPressed] draws it disabled.
class KiroPageIconButton extends StatelessWidget {
  const KiroPageIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.faceSize = 36,
    this.fill = KiroTokens.surfaceContainer,
    this.iconColor = KiroTokens.onSurface,
    this.toggled,
    this.selected,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final double faceSize;
  final Color fill;
  final Color iconColor;
  final bool? toggled;
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    final box = math.max(44.0, faceSize);
    final enabled = onPressed != null;
    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        enabled: enabled,
        toggled: toggled,
        selected: selected,
        label: tooltip,
        onTap: onPressed,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onPressed,
          child: SizedBox(
            width: box,
            height: box,
            child: Center(
              child: Material(
                color: fill,
                shape: const RoundedRectangleBorder(
                  borderRadius: KiroTokens.borderSm,
                  side: BorderSide(color: KiroTokens.outlineVariant),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: onPressed,
                  highlightColor: KiroTokens.surfaceContainerHigh,
                  splashColor: Colors.transparent,
                  child: SizedBox(
                    width: faceSize,
                    height: faceSize,
                    child: Icon(icon,
                        size: 20,
                        color: enabled ? iconColor : KiroTokens.outline),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ─── Chips ─────────────────────────────────────────────────────────────────

/// The home's filter chip, with FilterPill's constructor: label-md, 12 / 8
/// padding, radius 6, 34 dp in a 44 dp target. Selected it is
/// `inverse-surface` with `inverse-on-surface` text; at rest
/// `surface-container` with a hairline. A null [onTap] shows it only.
class KiroPill extends StatelessWidget {
  const KiroPill({
    super.key,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.trailing,
    this.leading,
    this.filled = false,
  });

  final String label;
  final VoidCallback? onTap;
  final bool selected;
  final IconData? trailing;
  final IconData? leading;

  /// Kept for FilterPill's callers; every Kiro chip at rest is filled.
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final fg =
        selected ? KiroTokens.inverseOnSurface : KiroTokens.onSurfaceVariant;
    final face = AnimatedContainer(
      duration: KiroTokens.stateChange,
      curve: KiroTokens.stateChangeCurve,
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: KiroTokens.gutterMd),
      decoration: BoxDecoration(
        color:
            selected ? KiroTokens.inverseSurface : KiroTokens.surfaceContainer,
        borderRadius: KiroTokens.borderSm,
        border: Border.all(
          color:
              selected ? KiroTokens.inverseSurface : KiroTokens.outlineVariant,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leading != null) ...[
            Icon(leading, size: 16, color: fg),
            const SizedBox(width: KiroTokens.gutterXs),
          ],
          MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.15,
            child: Text(label,
                maxLines: 1, style: KiroText.labelMd.copyWith(color: fg)),
          ),
          if (trailing != null) ...[
            const SizedBox(width: KiroTokens.gutterXs),
            Icon(trailing, size: 16, color: fg),
          ],
        ],
      ),
    );
    final slot = SizedBox(height: 44, child: Center(child: face));
    if (onTap == null) return slot;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: slot,
      ),
    );
  }
}

/// A horizontal row of [KiroPill]s, 44 tall, from the page gutter.
class KiroPillRow extends StatelessWidget {
  const KiroPillRow({super.key, required this.children, this.padding});
  final List<Widget> children;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding:
            padding ?? EdgeInsets.symmetric(horizontal: pageGutter(context)),
        itemCount: children.length,
        separatorBuilder: (_, __) => const SizedBox(width: KiroTokens.gutterSm),
        itemBuilder: (_, i) => children[i],
      ),
    );
  }
}

// ─── Search field ──────────────────────────────────────────────────────────

/// The Kiro search box, with AppSearchField's constructor:
/// `surface-container` with a hairline, radius 6, a `primary` border once
/// focused, body-md text, and a clear button while there is text.
class KiroSearchField extends StatefulWidget {
  const KiroSearchField({
    super.key,
    required this.controller,
    this.onChanged,
    this.hint = 'Search anime',
    this.autofocus = false,
    this.enabled = true,
    this.inputFormatters,
    this.height = 44,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final String hint;
  final bool autofocus;
  final bool enabled;
  final List<TextInputFormatter>? inputFormatters;
  final double height;

  @override
  State<KiroSearchField> createState() => _KiroSearchFieldState();
}

class _KiroSearchFieldState extends State<KiroSearchField> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onText);
  }

  @override
  void didUpdateWidget(KiroSearchField old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onText);
      widget.controller.addListener(_onText);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onText);
    super.dispose();
  }

  bool _empty = true;

  void _onText() {
    // Only the clear button depends on the text: rebuild when it comes or
    // goes, not on every keystroke.
    final empty = widget.controller.text.isEmpty;
    if (mounted && empty != _empty) setState(() => _empty = empty);
  }

  @override
  Widget build(BuildContext context) {
    _empty = widget.controller.text.isEmpty;
    OutlineInputBorder border(Color c) => OutlineInputBorder(
          borderRadius: KiroTokens.borderSm,
          borderSide: BorderSide(color: c),
        );
    return SizedBox(
      height: widget.height,
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.3,
        child: TextField(
          controller: widget.controller,
          autofocus: widget.autofocus,
          enabled: widget.enabled,
          inputFormatters: widget.inputFormatters,
          onChanged: widget.onChanged,
          onSubmitted: widget.onSubmitted,
          textInputAction: TextInputAction.search,
          cursorColor: KiroTokens.primary,
          style: KiroText.bodyMd,
          textAlignVertical: TextAlignVertical.center,
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: KiroTokens.surfaceContainer,
            hintText: widget.hint,
            hintStyle:
                KiroText.bodyMd.copyWith(color: KiroTokens.onSurfaceVariant),
            prefixIcon: const Icon(Icons.search_rounded,
                size: 20, color: KiroTokens.onSurfaceVariant),
            suffixIcon: _empty
                ? null
                : IconButton(
                    tooltip: 'Clear',
                    icon: const Icon(Icons.close_rounded,
                        size: 20, color: KiroTokens.onSurfaceVariant),
                    onPressed: () {
                      widget.controller.clear();
                      widget.onChanged?.call('');
                    },
                  ),
            border: border(KiroTokens.outlineVariant),
            enabledBorder: border(KiroTokens.outlineVariant),
            disabledBorder: border(KiroTokens.outlineVariant),
            focusedBorder: border(KiroTokens.primary),
            contentPadding: EdgeInsets.zero,
          ),
        ),
      ),
    );
  }
}

// ─── Rows and cards ────────────────────────────────────────────────────────

/// A list or settings row in the Kiro look, with AppListRow's constructor:
/// title-md over body-sm (`on-surface-variant`), a 22 px
/// `on-surface-variant` icon, 56 dp tall (64 with a subtitle).
class KiroListRow extends StatelessWidget {
  const KiroListRow({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.leading,
    this.trailing,
    this.chevron = false,
    this.onTap,
    this.titleColor,
    this.subtitleMaxLines = 1,
    this.titleMaxLines = 1,
    this.semanticLabel,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Widget? leading;
  final Widget? trailing;
  final bool chevron;
  final VoidCallback? onTap;
  final Color? titleColor;

  /// Lines the subtitle may use. Above 1 the row grows past its min height.
  final int subtitleMaxLines;
  final int titleMaxLines;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final lead = leading ??
        (icon == null
            ? null
            : Icon(icon,
                size: 22, color: titleColor ?? KiroTokens.onSurfaceVariant));
    final hasSub = subtitle != null && subtitle!.isNotEmpty;
    final minH = hasSub ? 64.0 : 56.0;
    final grow = subtitleMaxLines > 1 || titleMaxLines > 1;
    final row = ConstrainedBox(
      constraints: grow
          ? BoxConstraints(minHeight: minH)
          : BoxConstraints.tightFor(height: minH),
      child: Padding(
        padding: EdgeInsets.symmetric(
            horizontal: KiroTokens.gutterLg,
            vertical: grow ? KiroTokens.gutterSm : 0),
        child: Row(
          children: [
            if (lead != null) ...[
              lead,
              const SizedBox(width: KiroTokens.gutterMd),
            ],
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: titleMaxLines,
                    overflow: TextOverflow.ellipsis,
                    style: titleColor == null
                        ? KiroText.titleMd
                        : KiroText.titleMd.copyWith(color: titleColor),
                  ),
                  if (hasSub)
                    Text(
                      subtitle!,
                      maxLines: subtitleMaxLines,
                      overflow: TextOverflow.ellipsis,
                      style: KiroText.bodySm
                          .copyWith(color: KiroTokens.onSurfaceVariant),
                    ),
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: KiroTokens.gutterSm),
              trailing!,
            ],
            if (chevron) ...[
              const SizedBox(width: KiroTokens.gutterXs),
              const Icon(Icons.chevron_right_rounded,
                  size: 22, color: KiroTokens.onSurfaceVariant),
            ],
          ],
        ),
      ),
    );
    final Widget body = onTap == null
        ? row
        : InkWell(
            onTap: onTap,
            highlightColor: KiroTokens.surfaceContainerHigh,
            splashColor: Colors.transparent,
            child: row,
          );
    if (semanticLabel == null) return body;
    return Semantics(label: semanticLabel, child: body);
  }
}

/// Rows in one `surface-container` card (radius 8, hairline) with hairline
/// dividers between them, as AppListGroup draws them.
class KiroListGroup extends StatelessWidget {
  const KiroListGroup({super.key, required this.children, this.indent = 50});

  final List<Widget> children;

  /// Where a divider starts: under the rows' titles, past their icons.
  final double indent;

  @override
  Widget build(BuildContext context) {
    return KiroSurfaceCard(
      padding: EdgeInsets.zero,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                thickness: 1,
                color: KiroTokens.outlineVariant,
                indent: indent,
              ),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// A `surface-container` card: radius 8, a hairline, no shadow.
class KiroSurfaceCard extends StatelessWidget {
  const KiroSurfaceCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(KiroTokens.gutterLg),
    this.color = KiroTokens.surfaceContainer,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final padded = Padding(padding: padding, child: child);
    return Material(
      color: color,
      shape: const RoundedRectangleBorder(
        borderRadius: KiroTokens.borderMd,
        side: BorderSide(color: KiroTokens.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: onTap == null
          ? padded
          : InkWell(
              onTap: onTap,
              highlightColor: KiroTokens.surfaceContainerHigh,
              splashColor: Colors.transparent,
              child: padded,
            ),
    );
  }
}

/// A group's caption above a [KiroListGroup]: label-md in
/// `on-surface-variant`, as the mock's small section labels.
class KiroGroupLabel extends StatelessWidget {
  const KiroGroupLabel(this.text, {super.key, this.padding});
  final String text;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding ??
          const EdgeInsets.fromLTRB(
              KiroTokens.gutterXs, KiroTokens.gutterXl, 0, KiroTokens.gutterSm),
      child: Semantics(
        header: true,
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: KiroText.labelMd.copyWith(color: KiroTokens.onSurfaceVariant),
        ),
      ),
    );
  }
}

/// The Kiro switch, with AppSwitch's constructor: a `primary-container`
/// track with an `on-primary-container` thumb when on, a
/// `surface-container-highest` track with an `outline` thumb when off.
class KiroSwitch extends StatelessWidget {
  const KiroSwitch({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Switch(
      value: value,
      onChanged: onChanged,
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? KiroTokens.primaryContainer
            : KiroTokens.surfaceContainerHighest,
      ),
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? KiroTokens.onPrimaryContainer
            : KiroTokens.outline,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? Colors.transparent
            : KiroTokens.outlineVariant,
      ),
    );
  }
}

// ─── Buttons ───────────────────────────────────────────────────────────────

ButtonStyle _buttonStyle({
  required Color bg,
  required Color fg,
  required bool expand,
  required bool compact,
  BorderSide side = BorderSide.none,
  double? height,
}) {
  final h = height ?? (compact ? 36.0 : 44.0);
  return FilledButton.styleFrom(
    backgroundColor: bg,
    foregroundColor: fg,
    disabledBackgroundColor: bg.withValues(alpha: 0.38),
    disabledForegroundColor: fg.withValues(alpha: 0.54),
    minimumSize: expand ? Size.fromHeight(h) : Size(0, h),
    padding: EdgeInsets.symmetric(
        horizontal: compact ? KiroTokens.gutterMd : KiroTokens.gutterLg),
    shape:
        RoundedRectangleBorder(borderRadius: KiroTokens.borderSm, side: side),
    textStyle: compact ? KiroText.labelMd : KiroText.labelLg,
    // A compact face keeps the 44 dp touch target around it.
    tapTargetSize: compact
        ? MaterialTapTargetSize.padded
        : MaterialTapTargetSize.shrinkWrap,
    elevation: 0,
  );
}

Widget _buttonLabel(String label) =>
    Text(label, maxLines: 1, overflow: TextOverflow.ellipsis);

Widget _kiroButton({
  required ButtonStyle style,
  required String label,
  required VoidCallback? onPressed,
  required IconData? icon,
  required double iconSize,
  required bool loading,
  required Color spinner,
}) {
  if (loading) {
    return FilledButton.icon(
      onPressed: null,
      style: style,
      icon: SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: spinner,
          backgroundColor: Colors.transparent,
        ),
      ),
      label: _buttonLabel(label),
    );
  }
  if (icon == null) {
    return FilledButton(
        onPressed: onPressed, style: style, child: _buttonLabel(label));
  }
  return FilledButton.icon(
    onPressed: onPressed,
    style: style,
    icon: Icon(icon, size: math.min(iconSize, 20)),
    label: _buttonLabel(label),
  );
}

/// The primary action of a page, with PrimaryButton's constructor:
/// `primary-container` with `on-primary-container` label-lg, radius 6,
/// 44 dp tall (36 compact). While [loading] it is disabled with a spinner.
class KiroPrimaryButton extends StatelessWidget {
  const KiroPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.iconSize = 20,
    this.expand = true,
    this.compact = false,
    this.loading = false,
    this.height,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final double iconSize;
  final bool expand;
  final bool compact;
  final bool loading;

  /// A taller face for a form whose fields are taller (48 on the sign-in
  /// pages); 44 (36 compact) when null.
  final double? height;

  @override
  Widget build(BuildContext context) {
    return _kiroButton(
      style: _buttonStyle(
        bg: KiroTokens.primaryContainer,
        fg: KiroTokens.onPrimaryContainer,
        expand: expand,
        compact: compact,
        height: height,
      ),
      label: label,
      onPressed: onPressed,
      icon: icon,
      iconSize: iconSize,
      loading: loading,
      spinner: KiroTokens.onPrimaryContainer,
    );
  }
}

/// The secondary action, with SecondaryButton's constructor:
/// `surface-container-high` with a hairline and `on-surface` text.
class KiroSecondaryButton extends StatelessWidget {
  const KiroSecondaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.iconSize = 20,
    this.expand = true,
    this.compact = false,
    this.loading = false,
    this.height,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final double iconSize;
  final bool expand;
  final bool compact;
  final bool loading;

  /// A taller face for a form whose fields are taller (48 on the sign-in
  /// pages); 44 (36 compact) when null.
  final double? height;

  @override
  Widget build(BuildContext context) {
    return _kiroButton(
      style: _buttonStyle(
        bg: KiroTokens.surfaceContainerHigh,
        fg: KiroTokens.onSurface,
        expand: expand,
        compact: compact,
        height: height,
        side: const BorderSide(color: KiroTokens.outlineVariant),
      ),
      label: label,
      onPressed: onPressed,
      icon: icon,
      iconSize: iconSize,
      loading: loading,
      spinner: KiroTokens.onSurface,
    );
  }
}

/// A text action in a header or a row ("Clear all", "Edit"): label-md in
/// `primary`, in a 44 dp target.
class KiroTextAction extends StatelessWidget {
  const KiroTextAction({
    super.key,
    required this.label,
    required this.onPressed,
    this.color = KiroTokens.primary,
  });
  final String label;
  final VoidCallback? onPressed;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: color,
        minimumSize: const Size(44, 44),
        padding: const EdgeInsets.symmetric(horizontal: KiroTokens.gutterMd),
        shape: const RoundedRectangleBorder(borderRadius: KiroTokens.borderSm),
      ),
      child: Text(label,
          maxLines: 1, style: KiroText.labelMd.copyWith(color: color)),
    );
  }
}

// ─── States ────────────────────────────────────────────────────────────────

/// An empty page or list, with EmptyState's constructor: the icon on a
/// `surface-container` square (radius 12, hairline), the title in the
/// headline face, a body in `on-surface-variant`, and an optional action
/// ([primaryAction] makes it the primary button). Scrolls rather than
/// overflowing in a short window.
class KiroEmptyState extends StatelessWidget {
  const KiroEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.body,
    this.actionLabel,
    this.onAction,
    this.actionIcon,
    this.primaryAction = false,
  });

  final IconData icon;
  final String title;
  final String? body;
  final String? actionLabel;
  final VoidCallback? onAction;
  final IconData? actionIcon;
  final bool primaryAction;

  @override
  Widget build(BuildContext context) {
    final column = Padding(
      padding: const EdgeInsets.symmetric(
          horizontal: KiroTokens.gutterXl, vertical: KiroTokens.gutterXl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: KiroTokens.surfaceContainer,
              borderRadius: KiroTokens.borderLg,
              border: Border.all(color: KiroTokens.outlineVariant),
            ),
            child: SizedBox(
              width: 64,
              height: 64,
              child: Icon(icon, size: 30, color: KiroTokens.onSurfaceVariant),
            ),
          ),
          const SizedBox(height: KiroTokens.gutterLg),
          Text(title, textAlign: TextAlign.center, style: KiroText.headlineMd),
          if (body != null) ...[
            const SizedBox(height: KiroTokens.gutterSm),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Text(
                body!,
                textAlign: TextAlign.center,
                style: KiroText.bodyMd
                    .copyWith(color: KiroTokens.onSurfaceVariant),
              ),
            ),
          ],
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: KiroTokens.gutterXl - 4),
            primaryAction
                ? KiroPrimaryButton(
                    label: actionLabel!,
                    icon: actionIcon,
                    onPressed: onAction,
                    expand: false,
                  )
                : KiroSecondaryButton(
                    label: actionLabel!,
                    icon: actionIcon,
                    onPressed: onAction,
                    expand: false,
                  ),
          ],
        ],
      ),
    );
    // Scrolls when the window is shorter than the message. No
    // LayoutBuilder: the state is laid out inside slivers that ask for its
    // intrinsic size.
    return Center(child: SingleChildScrollView(child: column));
  }
}

/// A list that failed to load: [KiroEmptyState] with the wifi-off icon and
/// Retry as the primary button.
class KiroErrorState extends StatelessWidget {
  const KiroErrorState({
    super.key,
    required this.onRetry,
    this.title = "Couldn't load this",
    this.body = 'Check your connection and try again.',
    this.icon = Icons.wifi_off_rounded,
  });
  final VoidCallback onRetry;
  final String title;
  final String body;
  final IconData icon;

  @override
  Widget build(BuildContext context) => KiroEmptyState(
        icon: icon,
        title: title,
        body: body,
        actionLabel: 'Retry',
        actionIcon: Icons.refresh_rounded,
        onAction: onRetry,
        primaryAction: true,
      );
}

/// A page-sized spinner in `primary`.
class KiroLoading extends StatelessWidget {
  const KiroLoading({super.key, this.label});
  final String? label;

  @override
  Widget build(BuildContext context) {
    const spinner = SizedBox(
      width: 28,
      height: 28,
      child: CircularProgressIndicator(
        strokeWidth: 2.5,
        color: KiroTokens.primary,
        backgroundColor: Colors.transparent,
      ),
    );
    if (label == null) {
      return Center(child: Semantics(label: 'Loading', child: spinner));
    }
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          spinner,
          const SizedBox(height: KiroTokens.gutterMd),
          Text(label!,
              textAlign: TextAlign.center,
              style:
                  KiroText.bodyMd.copyWith(color: KiroTokens.onSurfaceVariant)),
        ],
      ),
    );
  }
}

/// The pull-to-refresh disc: `primary-container` with its spinner.
const WaterDropMaterialHeader kKiroRefreshHeader = WaterDropMaterialHeader(
  backgroundColor: KiroTokens.primaryContainer,
  color: KiroTokens.onPrimaryContainer,
);

/// Loading stand-in in a poster grid's shape (PosterGrid's columns, gaps and
/// padding): [KiroSkeleton] posters with a title bar under each.
class KiroPosterGridSkeleton extends StatelessWidget {
  const KiroPosterGridSkeleton({super.key, this.count = 12, this.padding});

  final int count;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    final side = context.isTabletUi ? kPageGutterTablet : kPageGutter;
    final pad = padding ?? EdgeInsets.fromLTRB(side, 8, side, 16);
    return LayoutBuilder(builder: (context, c) {
      final content = c.maxWidth - pad.horizontal;
      final cols = context.isTabletUi
          ? columnsForWidth(content,
              maxTile: kTabletPosterMaxTile, gap: kPosterGap, min: 4)
          : posterGridColumns(context);
      final tile = math.max(0.0, content - kPosterGap * (cols - 1)) / cols;
      return GridView.builder(
        key: const ValueKey('kiro-poster-skeleton'),
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: pad,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: cols,
          crossAxisSpacing: kPosterGap,
          mainAxisSpacing: 16,
          mainAxisExtent: tile / kPosterAspect + kPosterCaptionHeight,
        ),
        itemCount: count,
        itemBuilder: (_, __) => const Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: KiroSkeleton()),
            SizedBox(height: KiroTokens.gutterXs),
            KiroTextSkeleton(lineHeight: 20, widthFactor: 0.8),
          ],
        ),
      );
    });
  }
}

/// Loading stand-in for a list of rows: a [KiroSkeleton] thumbnail and two
/// text bars per row.
class KiroListSkeleton extends StatelessWidget {
  const KiroListSkeleton({
    super.key,
    this.count = 8,
    this.thumbSize = const Size(48, 68),
    this.padding = const EdgeInsets.all(KiroTokens.gutterLg),
  });

  final int count;
  final Size thumbSize;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      key: const ValueKey('kiro-list-skeleton'),
      physics: const NeverScrollableScrollPhysics(),
      padding: padding,
      itemCount: count,
      separatorBuilder: (_, __) => const SizedBox(height: KiroTokens.gutterMd),
      itemBuilder: (_, __) => Row(
        children: [
          KiroSkeleton(width: thumbSize.width, height: thumbSize.height),
          const SizedBox(width: KiroTokens.gutterMd),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                KiroTextSkeleton(lineHeight: 20, widthFactor: 0.7),
                SizedBox(height: KiroTokens.gutterXs),
                KiroTextSkeleton(lineHeight: 16, widthFactor: 0.4),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A small thumbnail in a list row: radius 6 with a hairline, decoded at
/// its own size from the image cache.
class KiroThumb extends StatelessWidget {
  const KiroThumb({
    super.key,
    required this.imageUrl,
    this.width = 48,
    this.height = 68,
    this.child,
  });
  final String imageUrl;
  final double width;
  final double height;

  /// Drawn over the image (a progress bar, a badge).
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: KiroTokens.borderSm,
          border: Border.all(color: KiroTokens.outlineVariant),
        ),
        child: ClipRRect(
          borderRadius: KiroTokens.borderSm,
          child: Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: KiroTokens.surfaceContainer),
              if (imageUrl.isNotEmpty)
                Image(
                  image: posterImage(imageUrl,
                      width: context.cacheWidthFor(width)),
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                ),
              if (child != null) child!,
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Sheets ────────────────────────────────────────────────────────────────

/// The 36 x 4 drag handle of a Kiro sheet, in `outline`.
class KiroSheetHandle extends StatelessWidget {
  const KiroSheetHandle({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 36,
        height: 4,
        margin: const EdgeInsets.symmetric(vertical: KiroTokens.gutterSm),
        decoration: BoxDecoration(
          color: KiroTokens.outline,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}

/// A bottom sheet's shape: radius 12 at the top, a hairline.
const ShapeBorder kKiroSheetShape = RoundedRectangleBorder(
  borderRadius:
      BorderRadius.vertical(top: Radius.circular(KiroTokens.radiusLg)),
  side: BorderSide(color: KiroTokens.outlineVariant),
);

/// The Kiro bottom sheet, with AppSheet's `show`: `surface-container-low`,
/// radius 12 at the top with a hairline, the handle, an optional title in
/// the section face.
class KiroSheet {
  const KiroSheet._();

  static Future<T?> show<T>(
    BuildContext context, {
    String? title,
    required Widget child,
  }) {
    return showModalBottomSheet<T>(
      context: context,
      backgroundColor: KiroTokens.surfaceContainerLow,
      isScrollControlled: true,
      showDragHandle: false,
      shape: kKiroSheetShape,
      clipBehavior: Clip.antiAlias,
      builder: (context) => Theme(
        data: kiroPageTheme(Theme.of(context)),
        child: KiroScope(
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const KiroSheetHandle(),
                if (title != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                        KiroTokens.gutterLg,
                        KiroTokens.gutterSm,
                        KiroTokens.gutterSm,
                        KiroTokens.gutterMd),
                    child: Semantics(
                      header: true,
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: KiroText.sectionTitle,
                      ),
                    ),
                  ),
                Flexible(child: child),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A thin progress bar: `primary` on `surface-container-highest`, radius 2.
class KiroProgressBar extends StatelessWidget {
  const KiroProgressBar({super.key, required this.value, this.height = 3});
  final double? value;
  final double height;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: LinearProgressIndicator(
        value: value,
        minHeight: height,
        color: KiroTokens.primary,
        backgroundColor: KiroTokens.surfaceContainerHighest,
      ),
    );
  }
}

/// Largest text scale a Kiro poster's one-line caption takes: title-md's
/// 20 dp line at 1.2x and the 4 dp gap fill the 28 dp kept under a poster.
const double kKiroPosterTextScale = 1.2;

/// Holds the poster grid under it at [kKiroPosterTextScale], so its
/// captions never overflow their fixed slot however large the system text.
class KiroPosterTextClamp extends StatelessWidget {
  const KiroPosterTextClamp({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
      maxScaleFactor: kKiroPosterTextScale, child: child);
}

// ─── Text and colour constants ─────────────────────────────────────────────

/// `primary` at 12%: the tint behind a selected or accented row.
const Color kKiroPrimarySoft = Color(0x1FB4C5FF);

/// A row's second line: body-sm in `on-surface-variant`.
const TextStyle kKiroRowSubtitle = TextStyle(
  fontFamily: KiroTokens.bodyFont,
  fontSize: 12,
  height: 16 / 12,
  letterSpacing: 0.1,
  fontWeight: FontWeight.w400,
  color: KiroTokens.onSurfaceVariant,
);

/// A caption under or beside something: body-sm in `on-surface-variant`.
const TextStyle kKiroCaption = kKiroRowSubtitle;

/// A group's caption: label-md in `on-surface-variant`.
const TextStyle kKiroGroupCaption = TextStyle(
  fontFamily: KiroTokens.bodyFont,
  fontSize: 12,
  height: 16 / 12,
  letterSpacing: 0.2,
  fontWeight: FontWeight.w600,
  color: KiroTokens.onSurfaceVariant,
);

/// A dialog's body: body-md in `on-surface-variant`.
const TextStyle kKiroDialogBody = TextStyle(
  fontFamily: KiroTokens.bodyFont,
  fontSize: 14,
  height: 20 / 14,
  fontWeight: FontWeight.w400,
  color: KiroTokens.onSurfaceVariant,
);

/// A dialog's dismissing action: label-lg in `on-surface-variant`.
const TextStyle kKiroDialogAction = TextStyle(
  fontFamily: KiroTokens.bodyFont,
  fontSize: 14,
  height: 18 / 14,
  letterSpacing: 0.1,
  fontWeight: FontWeight.w600,
  color: KiroTokens.onSurfaceVariant,
);

/// A dialog's confirming action: label-lg in `primary`.
const TextStyle kKiroDialogConfirm = TextStyle(
  fontFamily: KiroTokens.bodyFont,
  fontSize: 14,
  height: 18 / 14,
  letterSpacing: 0.1,
  fontWeight: FontWeight.w600,
  color: KiroTokens.primary,
);

/// A dialog's destructive action: label-lg in `error`.
const TextStyle kKiroDialogDanger = TextStyle(
  fontFamily: KiroTokens.bodyFont,
  fontSize: 14,
  height: 18 / 14,
  letterSpacing: 0.1,
  fontWeight: FontWeight.w600,
  color: KiroTokens.error,
);
