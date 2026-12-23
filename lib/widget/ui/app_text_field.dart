import 'package:flutter/material.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';

/// The one form field: its label above it, then a `surface` box of radius 12
/// with a `border` outline that turns `text` while the field has focus.
///
/// A password field passes [obscure] and [onToggleObscure]; it then carries
/// an eye that says what a tap will do (`Show password` / `Hide password`).
/// The owner keeps the hidden-or-shown state, as it keeps [controller].
class AppTextField extends StatelessWidget {
  const AppTextField({
    super.key,
    required this.label,
    required this.controller,
    this.hint,
    this.obscure = false,
    this.onToggleObscure,
    this.keyboardType,
    this.textInputAction,
    this.onSubmitted,
    this.enabled = true,
    this.autofillHints,
  });

  final String label;
  final TextEditingController controller;
  final String? hint;

  /// Whether the text is hidden behind dots.
  final bool obscure;

  /// Called by the eye. Null leaves the eye out.
  final VoidCallback? onToggleObscure;

  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  final bool enabled;
  final Iterable<String>? autofillHints;

  static OutlineInputBorder _outline(Color color, [double width = 1]) {
    return OutlineInputBorder(
      borderRadius: KiroTokens.borderSm,
      borderSide: BorderSide(color: color, width: width),
    );
  }

  @override
  Widget build(BuildContext context) {
    final toggle = onToggleObscure;
    // Only plain words are corrected and suggested: never a password (shown
    // or hidden), an email address or a name.
    final plainWords = !obscure &&
        toggle == null &&
        (keyboardType == null || keyboardType == TextInputType.text);
    final resting = _outline(KiroTokens.outlineVariant);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Read out as the field's own label, below; not a second time here.
        ExcludeSemantics(child: Text(label, style: KiroText.labelMd)),
        const SizedBox(height: 8),
        Semantics(
          label: label,
          child: TextField(
            controller: controller,
            enabled: enabled,
            obscureText: obscure,
            keyboardType: keyboardType,
            textInputAction: textInputAction,
            onSubmitted: onSubmitted,
            // Null would switch autofill off; no hints leaves it to the system.
            autofillHints: autofillHints ?? const <String>[],
            textCapitalization: keyboardType == TextInputType.name
                ? TextCapitalization.words
                : TextCapitalization.none,
            autocorrect: plainWords,
            enableSuggestions: plainWords,
            cursorColor: KiroTokens.primary,
            // No tracking, as the design's body text has none: left unset, a
            // field takes Material's 0.5.
            style: KiroText.bodyMd.copyWith(
              color:
                  enabled ? KiroTokens.onSurface : KiroTokens.onSurfaceVariant,
              letterSpacing: 0,
            ),
            decoration: InputDecoration(
              isDense: true,
              hintText: hint,
              hintStyle: KiroText.bodyMd
                  .copyWith(color: KiroTokens.outline, letterSpacing: 0),
              filled: true,
              fillColor: KiroTokens.surfaceContainer,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              border: resting,
              enabledBorder: resting,
              disabledBorder: resting,
              focusedBorder: _outline(KiroTokens.primary, 1.5),
              suffixIcon: toggle == null
                  ? null
                  : Padding(
                      padding: const EdgeInsetsDirectional.only(end: 4),
                      child: IconButton(
                        onPressed: toggle,
                        tooltip: obscure ? 'Show password' : 'Hide password',
                        iconSize: 20,
                        color: KiroTokens.onSurfaceVariant,
                        icon: Icon(obscure
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined),
                      ),
                    ),
            ),
          ),
        ),
      ],
    );
  }
}
