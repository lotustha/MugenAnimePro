import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/utils/scroll_safety.dart';

/// Attaches [count] scroll views to [controller], the way two anime-detail
/// pages sharing one fenix controller do.
Future<void> _pumpAttached(
  WidgetTester tester,
  ScrollController controller,
  int count,
) async {
  await tester.pumpWidget(MaterialApp(
    home: Column(
      children: [
        for (var i = 0; i < count; i++)
          Expanded(
            child: ListView(
              controller: controller,
              children: [SizedBox(height: 2000, child: Text('list $i'))],
            ),
          ),
      ],
    ),
  ));
}

void main() {
  group('visibleScrollOffset', () {
    testWidgets('is null while nothing is attached', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      expect(visibleScrollOffset(controller), isNull);
    });

    testWidgets('is the offset of the single attached view', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await _pumpAttached(tester, controller, 1);

      controller.jumpTo(120);
      await tester.pump();

      expect(visibleScrollOffset(controller), 120);
    });

    testWidgets('reads the topmost view when two share the controller',
        (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await _pumpAttached(tester, controller, 2);

      // What the crash did. In a debug build the assert in
      // ScrollController.position fires first; in the release build users run,
      // asserts are stripped and the `positions.single` underneath throws the
      // StateError Crashlytics filed as "Bad state: Too many elements".
      expect(() => controller.offset, throwsAssertionError);
      // What the app should see instead.
      final positions = controller.positions.toList();
      positions.last.jumpTo(75);
      await tester.pump();

      expect(visibleScrollOffset(controller), 75);
    });
  });

  // Where a list starts inside a longer scroll view, read from the slivers
  // rather than from where a box is on screen: the watch page asks while the
  // list is leaving the tree, when a box can no longer be asked.
  group('scrollExtentThrough', () {
    Widget page({
      required GlobalKey anchor,
      ScrollController? controller,
      double first = 120,
    }) =>
        MaterialApp(
          home: CustomScrollView(
            controller: controller,
            slivers: [
              SliverToBoxAdapter(child: SizedBox(height: first)),
              SliverToBoxAdapter(
                child: KeyedSubtree(
                  key: anchor,
                  child: const Padding(
                    padding: EdgeInsets.all(8),
                    child: SizedBox(height: 64),
                  ),
                ),
              ),
              SliverFixedExtentList(
                itemExtent: 68,
                delegate: SliverChildBuilderDelegate(
                  (_, i) => Text('row $i'),
                  childCount: 200,
                ),
              ),
            ],
          ),
        );

    testWidgets('is every sliver before the one holding the context, plus it',
        (tester) async {
      final anchor = GlobalKey();
      await tester.pumpWidget(page(anchor: anchor));

      expect(scrollExtentThrough(anchor.currentContext), 120 + 80);
    });

    testWidgets('does not depend on how far the view is scrolled',
        (tester) async {
      final anchor = GlobalKey();
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(page(anchor: anchor, controller: controller));

      // Far enough that the anchor is well outside the cache extent.
      controller.jumpTo(5000);
      await tester.pump();

      expect(scrollExtentThrough(anchor.currentContext), 120 + 80);
    });

    testWidgets('follows the content above it', (tester) async {
      final anchor = GlobalKey();
      await tester.pumpWidget(page(anchor: anchor));
      await tester.pumpWidget(page(anchor: anchor, first: 300));

      expect(scrollExtentThrough(anchor.currentContext), 300 + 80);
    });

    testWidgets('can be read while the scroll view is leaving the tree',
        (tester) async {
      final anchor = GlobalKey();
      double? seen;
      await tester.pumpWidget(_ReadsOnLeaving(
        onLeaving: () => seen = scrollExtentThrough(anchor.currentContext),
        child: page(anchor: anchor),
      ));
      expect(seen, isNull);

      await tester.pumpWidget(const SizedBox());

      expect(seen, 120 + 80);
    });

    testWidgets('null without a context, or outside a sliver', (tester) async {
      final loose = GlobalKey();
      await tester.pumpWidget(MaterialApp(
        home: SizedBox(key: loose, height: 10),
      ));

      expect(scrollExtentThrough(null), isNull);
      expect(scrollExtentThrough(loose.currentContext), isNull);
    });
  });
}

/// Calls [onLeaving] from `deactivate`, the moment the watch page's list
/// layouts record where they were.
class _ReadsOnLeaving extends StatefulWidget {
  final VoidCallback onLeaving;
  final Widget child;
  const _ReadsOnLeaving({required this.onLeaving, required this.child});

  @override
  State<_ReadsOnLeaving> createState() => _ReadsOnLeavingState();
}

class _ReadsOnLeavingState extends State<_ReadsOnLeaving> {
  @override
  void deactivate() {
    widget.onLeaving();
    super.deactivate();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
