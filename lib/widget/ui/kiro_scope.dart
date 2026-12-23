import 'package:flutter/widgets.dart';

/// Marks a subtree as drawn in the Kiro redesign's look (lib/theme/
/// kiro_tokens.dart).
///
/// The shared pieces that pages outside the redesign still use
/// ([SectionHeader], [PosterCard], [PosterBadge]) ask [KiroScope.of] and take
/// the redesign's type, colours and borders under it, so a redesigned page
/// restyles the shelves it reuses without changing them anywhere else.
class KiroScope extends InheritedWidget {
  const KiroScope({super.key, required super.child});

  /// Whether [context] is inside a [KiroScope].
  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<KiroScope>() != null;

  @override
  bool updateShouldNotify(KiroScope oldWidget) => false;
}
