import 'package:flutter/widgets.dart';

/// An [IndexedStack] whose pages are built once and kept.
///
/// Each of [builders] is called at most once, and the widget it returned is
/// held in the state. A rebuild caused by a change of [index] therefore
/// hands Flutter the identical widgets, and a page that is already built is
/// not built again by a switch to another one.
///
/// A page whose position is in [lazy] is not built until [index] first
/// equals it; an empty box holds its place until then. The others are built
/// with the stack. Once built, every page stays in the tree, offstage, with
/// its state.
///
/// Because a builder runs only once, a page must take what it depends on
/// from its own `context`, not from the one its builder is given: a change
/// in something read through that one would not build the page again. For
/// the same reason a later change to [builders] is not picked up for a page
/// that is already built.
class LazyIndexedStack extends StatefulWidget {
  const LazyIndexedStack({
    super.key,
    required this.index,
    required this.builders,
    this.lazy = const {},
  });

  /// The page on screen.
  final int index;

  /// One builder for each page, in stack order.
  final List<WidgetBuilder> builders;

  /// The positions built on first show instead of with the stack.
  final Set<int> lazy;

  @override
  State<LazyIndexedStack> createState() => _LazyIndexedStackState();
}

class _LazyIndexedStackState extends State<LazyIndexedStack> {
  /// Position → the page built for it. A position with no entry is a lazy
  /// page that has not been shown yet.
  final Map<int, Widget> _built = {};

  @override
  Widget build(BuildContext context) {
    return IndexedStack(
      index: widget.index,
      children: [
        for (var i = 0; i < widget.builders.length; i++)
          if (i == widget.index ||
              _built.containsKey(i) ||
              !widget.lazy.contains(i))
            _built[i] ??= widget.builders[i](context)
          else
            const SizedBox.shrink(),
      ],
    );
  }
}
