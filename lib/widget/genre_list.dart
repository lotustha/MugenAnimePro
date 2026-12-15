import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/modules/search/bindings/search_binding.dart';
import 'package:suraj_anime/app/modules/search/views/search_view.dart';
import 'package:suraj_anime/theme/app_color.dart';

import '../app/model/genera.dart';

/// Genre (or producer) names as plain `textMuted` text joined by ` · `.
/// Each name stays tappable: it opens search for that name, as before.
/// [isManga] is kept for callers; it no longer changes the colour.
class GenreListWidget extends StatefulWidget {
  final List<Genres> genreList;

  const GenreListWidget({
    super.key,
    required this.genreList,
    this.isManga = false,
    this.maxLines = 1,
    this.onOpen,
    this.style,
  });

  /// Replaces the default muted Mulish style (the Kiro pages pass theirs).
  final TextStyle? style;

  final bool isManga;

  /// Null lets a long list wrap.
  final int? maxLines;

  /// What a tap on a name does. Defaults to opening search for that name;
  /// tests capture it.
  final ValueChanged<String?>? onOpen;

  static const separator = ' · ';

  @override
  State<GenreListWidget> createState() => _GenreListWidgetState();
}

class _GenreListWidgetState extends State<GenreListWidget> {
  List<TapGestureRecognizer> _recognizers = [];

  @override
  void initState() {
    super.initState();
    _build();
  }

  @override
  void didUpdateWidget(GenreListWidget old) {
    super.didUpdateWidget(old);
    final same = old.genreList.length == widget.genreList.length &&
        [
          for (var i = 0; i < widget.genreList.length; i++)
            old.genreList[i].name == widget.genreList[i].name,
        ].every((e) => e);
    if (!same) {
      _dispose();
      _build();
    }
  }

  void _build() {
    _recognizers = [
      for (final g in widget.genreList)
        TapGestureRecognizer()..onTap = () => _open(g.name),
    ];
  }

  void _dispose() {
    for (final r in _recognizers) {
      r.dispose();
    }
  }

  Future<void> _open(String? name) async {
    final onOpen = widget.onOpen;
    if (onOpen != null) {
      onOpen(name);
      return;
    }
    Get.back();
    await Future.delayed(const Duration(milliseconds: 500));
    Get.to(() => SearchViewPage(), binding: SearchBinding(), arguments: name);
  }

  @override
  void dispose() {
    _dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final list = widget.genreList;
    if (list.isEmpty) return const SizedBox.shrink();
    return Text.rich(
      TextSpan(
        children: [
          for (var i = 0; i < list.length; i++) ...[
            if (i > 0) const TextSpan(text: GenreListWidget.separator),
            TextSpan(text: list[i].name ?? '', recognizer: _recognizers[i]),
          ],
        ],
      ),
      maxLines: widget.maxLines,
      overflow: widget.maxLines == null ? null : TextOverflow.ellipsis,
      style: widget.style ??
          const TextStyle(
            fontFamily: 'Mulish',
            color: AppColors.textMuted,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
    );
  }
}
