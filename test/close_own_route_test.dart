import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/utils/close_own_route.dart';

// ignore: unused_field
enum _Choice { a }

/// Crashlytics 5b04f7dc / 59acd5e9 (14.11.10-14.11.13): the house promo and
/// the ads-blocked dialog closed themselves with `Navigator.pop` from a timer
/// or a late tap, after another dialog had been pushed on top. `pop` closed
/// that other dialog with the wrong result type ("type 'bool' is not a
/// subtype of type 'UnlockChoice?'"), and the promo's own caller never heard
/// back.
void main() {
  late BuildContext lowerContext;

  Future<NavigatorState> pumpHost(WidgetTester tester) async {
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: key,
      home: const Scaffold(body: SizedBox.shrink()),
    ));
    return key.currentState!;
  }

  Route<T> page<T>(String label, {bool capture = false}) =>
      MaterialPageRoute<T>(builder: (ctx) {
        if (capture) lowerContext = ctx;
        return Scaffold(body: Text(label));
      });

  testWidgets('closes its own route when it is on top', (tester) async {
    final nav = await pumpHost(tester);
    bool? result;
    nav.push<bool>(page('lower', capture: true)).then((v) => result = v);
    await tester.pumpAndSettle();

    expect(closeOwnRoute<bool>(lowerContext, true), isTrue);
    await tester.pumpAndSettle();

    expect(result, isTrue);
    expect(find.text('lower'), findsNothing);
  });

  testWidgets(
      'with another route on top, removes only its own and the top one stays',
      (tester) async {
    final nav = await pumpHost(tester);
    bool? lowerResult;
    var lowerDone = false;
    var upperDone = false;
    nav.push<bool>(page('lower', capture: true)).then((v) {
      lowerResult = v;
      lowerDone = true;
    });
    await tester.pumpAndSettle();
    nav.push<_Choice>(page('upper')).then((_) => upperDone = true);
    await tester.pumpAndSettle();

    expect(closeOwnRoute<bool>(lowerContext, true), isTrue);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(lowerDone, isTrue, reason: 'the promo caller must hear back');
    expect(lowerResult, isTrue);
    expect(upperDone, isFalse, reason: 'the dialog above is not touched');
    expect(find.text('upper'), findsOneWidget);
  });

  testWidgets('a second close is a no-op', (tester) async {
    final nav = await pumpHost(tester);
    nav.push<bool>(page('lower', capture: true));
    await tester.pumpAndSettle();

    expect(closeOwnRoute<bool>(lowerContext, true), isTrue);
    expect(closeOwnRoute<bool>(lowerContext, false), isFalse);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('home'), findsNothing);
    expect(nav.canPop(), isFalse, reason: 'home must not be popped');
  });
}
