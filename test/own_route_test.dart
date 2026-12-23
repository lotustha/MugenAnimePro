import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/utils/close_own_route.dart';

// A page hands its controller the route it sits in. Asked for in the page's
// own build, that made the whole page a dependent of the route: opening a
// sheet over the player rebuilt the player page from the root, and again on
// close. OwnRoute takes the dependency on itself.

class _Page extends StatelessWidget {
  const _Page({required this.onRoute, required this.onBuild, this.direct = false});

  final void Function(ModalRoute<dynamic>? route) onRoute;
  final VoidCallback onBuild;

  /// Ask for the route in this build, the way the pages used to.
  final bool direct;

  @override
  Widget build(BuildContext context) {
    onBuild();
    if (direct) onRoute(ModalRoute.of(context));
    final page = Scaffold(body: _Body(onBuild: onBuild));
    return direct ? page : OwnRoute(onRoute: onRoute, child: page);
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.onBuild});

  final VoidCallback onBuild;

  @override
  Widget build(BuildContext context) {
    onBuild();
    return const Text('page');
  }
}

void main() {
  Future<int> buildsWhileASheetOpensAndCloses(
    WidgetTester tester, {
    required bool direct,
    required List<ModalRoute<dynamic>?> routes,
  }) async {
    var builds = 0;
    await tester.pumpWidget(MaterialApp(
      home: _Page(
          onRoute: routes.add, onBuild: () => builds++, direct: direct),
    ));
    final first = builds;
    showModalBottomSheet<void>(
      context: tester.element(find.text('page')),
      builder: (_) => const SizedBox(height: 100, child: Text('sheet')),
    );
    await tester.pumpAndSettle();
    expect(find.text('sheet'), findsOneWidget);
    Navigator.of(tester.element(find.text('sheet'))).pop();
    await tester.pumpAndSettle();
    expect(find.text('sheet'), findsNothing);
    return builds - first;
  }

  testWidgets(
      'the page gets its route, and a sheet opening and closing over it '
      'rebuilds nothing of the page', (tester) async {
    final routes = <ModalRoute<dynamic>?>[];
    final rebuilt = await buildsWhileASheetOpensAndCloses(tester,
        direct: false, routes: routes);

    expect(rebuilt, 0);
    expect(routes.first, isNotNull);
    expect(routes.first!.isFirst, isTrue);
    expect(routes.toSet(), hasLength(1), reason: 'always the page\'s own');
    expect(routes.length, greaterThan(1),
        reason: 'told again when the sheet covers it and when it is gone');
  });

  testWidgets('asked for in the page\'s own build, the page is rebuilt',
      (tester) async {
    final rebuilt = await buildsWhileASheetOpensAndCloses(tester,
        direct: true, routes: []);
    expect(rebuilt, greaterThan(0),
        reason: 'what OwnRoute is there to prevent');
  });

  test('the player pages take their route through OwnRoute', () {
    for (final path in [
      'lib/app/modules/watch-anime/views/watch_anime_view.dart',
      'lib/app/modules/watch-party/views/party_room_view.dart',
      'lib/app/modules/offline-player/views/offline_player_view.dart',
    ]) {
      final source = File(path).readAsStringSync();
      expect(source, contains('OwnRoute(onRoute: controller.attachRoute'),
          reason: path);
      expect(source, isNot(contains('attachRoute(ModalRoute.of(context))')),
          reason: '$path would be rebuilt whole under every sheet');
    }
  });
}
