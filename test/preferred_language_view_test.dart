import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/modules/preferred_language/views/preferred_language_view.dart';
import 'package:suraj_anime/app/utils/preferred_language.dart';
import 'package:suraj_anime/app/views/views/preferred_language_widgets.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

PreferredLanguage memoryLanguage(Map<String, Object?> box) =>
    PreferredLanguage(
      read: (k) => box[k],
      write: (k, v) => box[k] = v,
      remove: box.remove,
    );

/// The language step after sign-in, the one-time sheet on Home and the
/// Settings row.
void main() {
  setUp(Get.reset);
  tearDown(Get.reset);

  Future<void> setSize(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Widget frame(Widget home, {double textScale = 1.0}) => MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: home,
      );

  group('the language page', () {
    Future<(PreferredLanguage, Map<String, Object?>, List<int>)> pumpPage(
      WidgetTester tester, {
      Size size = const Size(360, 800),
      double textScale = 1.0,
    }) async {
      await setSize(tester, size);
      final box = <String, Object?>{};
      final pref = memoryLanguage(box);
      final done = <int>[];
      await tester.pumpWidget(frame(
        PreferredLanguageView(language: pref, onDone: () => done.add(1)),
        textScale: textScale,
      ));
      await tester.pumpAndSettle();
      return (pref, box, done);
    }

    testWidgets('asks the question with every language visible at once',
        (tester) async {
      await pumpPage(tester);
      expect(find.text(kLanguageQuestion), findsOneWidget);
      expect(find.text(kLanguageExplainer), findsOneWidget);
      final screen = Offset.zero & const Size(360, 800);
      for (final l in kBuiltInLanguages) {
        final chip = find.byKey(LanguageChips.chipKey(l.code));
        expect(chip, findsOneWidget, reason: l.name);
        final rect = tester.getRect(chip);
        expect(screen.contains(rect.topLeft) && screen.contains(rect.bottomRight),
            isTrue,
            reason: '${l.name} is on screen without scrolling');
      }
      // Hindi first, as the server lists it.
      final hindi = tester.getTopLeft(find.byKey(LanguageChips.chipKey('hi')));
      final english =
          tester.getTopLeft(find.byKey(LanguageChips.chipKey('en')));
      expect(hindi.dx < english.dx || hindi.dy < english.dy, isTrue);
    });

    testWidgets('Continue waits for a pick; one tap selects and saves',
        (tester) async {
      final (pref, _, done) = await pumpPage(tester);
      final button = find.byKey(PreferredLanguageView.continueKey);
      expect(tester.widget<KiroPrimaryButton>(button).onPressed, isNull);

      await tester.tap(find.text('Tamil'));
      await tester.pump();
      expect(tester.widget<KiroPrimaryButton>(button).onPressed, isNotNull);
      expect(
          tester
              .widget<KiroPill>(find.byKey(LanguageChips.chipKey('ta')))
              .selected,
          isTrue);

      await tester.tap(button);
      await tester.pump();
      expect(pref.code, 'ta');
      // Tamil is only on the Hindi catalogue: Hindi stays shown.
      expect(pref.showHindi, isTrue);
      expect(pref.answered, isTrue);
      expect(done, [1]);
    });

    test('the notice says when Hindi titles were hidden, and where to undo it',
        () {
      expect(languageNoticeMessage('Tamil'),
          'Videos start in Tamil when it is available.');
      final hidden = languageNoticeMessage('English', hindiHidden: true);
      expect(hidden, contains('Hindi titles are now hidden'));
      expect(hidden, contains('Settings'));
      expect(hidden, isNot(contains('\u2014')));
    });

    testWidgets('picking English turns Hindi off', (tester) async {
      final (pref, _, done) = await pumpPage(tester);
      await tester.tap(find.text('English'));
      await tester.pump();
      await tester.tap(find.byKey(PreferredLanguageView.continueKey));
      await tester.pump();
      expect(pref.code, 'en');
      expect(pref.showHindi, isFalse);
      expect(done, [1]);
    });

    testWidgets('picking Hindi keeps Hindi on', (tester) async {
      final (pref, _, done) = await pumpPage(tester);
      await tester.tap(find.text('Hindi'));
      await tester.pump();
      await tester.tap(find.byKey(PreferredLanguageView.continueKey));
      await tester.pump();
      expect(pref.code, 'hi');
      expect(pref.showHindi, isTrue);
      expect(done, [1]);
    });

    testWidgets('Skip stores no language, keeps Hindi on, and is remembered',
        (tester) async {
      final (pref, box, done) = await pumpPage(tester);
      await tester.tap(find.byKey(PreferredLanguageView.skipKey));
      await tester.pump();
      expect(pref.answered, isTrue);
      expect(pref.code, isNull);
      expect(pref.showHindi, isTrue);
      expect(box.containsKey(kPreferredLanguageKey), isFalse);
      expect(done, [1]);
    });

    testWidgets('an answer from the account landing late moves on by itself',
        (tester) async {
      final (pref, _, done) = await pumpPage(tester);
      pref.adoptFromServer({'preferredLanguage': 'ja', 'showHindi': false});
      await tester.pump();
      expect(done, [1]);
      // A late tap does nothing more.
      await tester.tap(find.byKey(PreferredLanguageView.skipKey));
      await tester.pump();
      expect(done, [1]);
      expect(pref.code, 'ja');
    });

    // The test font draws every glyph as a full square, far wider than the
    // app's; these sizes still leave the longest name its own line.
    testWidgets('fits a short phone', (tester) async {
      await pumpPage(tester, size: const Size(320, 568));
      expect(tester.takeException(), isNull);
      expect(find.byKey(PreferredLanguageView.continueKey).hitTestable(),
          findsOneWidget);
    });

    testWidgets('fits a phone at a large text size', (tester) async {
      await pumpPage(tester, size: const Size(360, 640), textScale: 1.3);
      expect(tester.takeException(), isNull);
      expect(find.byKey(PreferredLanguageView.continueKey).hitTestable(),
          findsOneWidget);
    });
  });

  group('the one-time sheet on Home', () {
    Future<BuildContext> pumpHome(WidgetTester tester) async {
      await setSize(tester, const Size(360, 800));
      late BuildContext home;
      await tester.pumpWidget(frame(Builder(builder: (context) {
        home = context;
        return const Scaffold(body: SizedBox.expand());
      })));
      return home;
    }

    testWidgets('an answered question is never asked', (tester) async {
      final home = await pumpHome(tester);
      final pref = memoryLanguage({})..skip();
      await maybeAskLanguageOnce(home, language: pref);
      await tester.pumpAndSettle();
      expect(find.byType(PreferredLanguageSheet), findsNothing);
    });

    testWidgets('an account that already answered is taken, not asked',
        (tester) async {
      final home = await pumpHome(tester);
      final pref = memoryLanguage({});
      final asking = maybeAskLanguageOnce(home,
          language: pref, accountWait: const Duration(seconds: 1));
      pref.adoptFromServer({'preferredLanguage': 'en', 'showHindi': false});
      await asking;
      await tester.pumpAndSettle();
      expect(find.byType(PreferredLanguageSheet), findsNothing);
      expect(pref.code, 'en');
    });

    testWidgets('asks once with every language; a pick is saved',
        (tester) async {
      final home = await pumpHome(tester);
      final pref = memoryLanguage({})..markAccountRead();
      final asking = maybeAskLanguageOnce(home, language: pref);
      await tester.pumpAndSettle();
      expect(find.byType(PreferredLanguageSheet), findsOneWidget);
      expect(find.text(kLanguageQuestion), findsOneWidget);
      for (final l in kBuiltInLanguages) {
        expect(find.byKey(LanguageChips.chipKey(l.code)).hitTestable(),
            findsOneWidget,
            reason: l.name);
      }
      await tester.tap(find.text('English'));
      await tester.pump();
      await tester.tap(find.byKey(PreferredLanguageSheet.continueKey));
      await tester.pumpAndSettle();
      await asking;
      expect(find.byType(PreferredLanguageSheet), findsNothing);
      expect(pref.code, 'en');
      expect(pref.showHindi, isFalse);
      expect(pref.answered, isTrue);
    });

    testWidgets('Skip, or closing the sheet, counts as Skip', (tester) async {
      final home = await pumpHome(tester);
      final pref = memoryLanguage({})..markAccountRead();
      var asking = maybeAskLanguageOnce(home, language: pref);
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(180, 20)); // the barrier
      await tester.pumpAndSettle();
      await asking;
      expect(pref.answered, isTrue);
      expect(pref.code, isNull);
      expect(pref.showHindi, isTrue);

      final again = memoryLanguage({})..markAccountRead();
      asking = maybeAskLanguageOnce(home, language: again);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(PreferredLanguageSheet.skipKey));
      await tester.pumpAndSettle();
      await asking;
      expect(again.answered, isTrue);
      expect(again.code, isNull);
    });
  });

  group('sending the answer to the account', () {
    test('waits until the account was read, so its lists are not overwritten',
        () {
      final pref = memoryLanguage({});
      var pushes = 0;
      // Right after sign-in the account's favourites and history are not on
      // the phone yet: a push now would send empty lists over them.
      applyLanguagePick(const LanguagePick('ta'),
          language: pref, push: () => pushes++);
      expect(pushes, 0);
      expect(pref.code, 'ta');
      expect(pref.pendingChange, isNotNull);
      // The account lands: the phone's newer answer goes up with it.
      expect(pref.adoptFromServer({'showAds': 1}), isTrue);
      expect(pref.code, 'ta');

      // Once read, a change is sent at once.
      applyLanguagePick(const LanguagePick('en'),
          language: pref, push: () => pushes++);
      expect(pushes, 1);
      applyLanguagePick(const LanguagePick.skip(),
          language: pref, push: () => pushes++);
      expect(pushes, 2);
    });
  });

  group('the one-time sheet after launch messages', () {
    Future<BuildContext> pumpHome(WidgetTester tester) async {
      await setSize(tester, const Size(360, 800));
      late BuildContext home;
      await tester.pumpWidget(frame(Builder(builder: (context) {
        home = context;
        return const Scaffold(body: SizedBox.expand());
      })));
      return home;
    }

    testWidgets('waits for a launch message to close before asking',
        (tester) async {
      final home = await pumpHome(tester);
      final pref = memoryLanguage({})..markAccountRead();
      final messages = Completer<void>();
      final asking = maybeAskLanguageOnce(home,
          language: pref, launchMessages: messages.future);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      // The message is still being fetched (it may open over a sheet).
      expect(find.byType(PreferredLanguageSheet), findsNothing);
      messages.complete();
      await tester.pumpAndSettle();
      expect(find.byType(PreferredLanguageSheet), findsOneWidget);
      await tester.tap(find.byKey(PreferredLanguageSheet.skipKey));
      await tester.pumpAndSettle();
      await asking;
      expect(pref.answered, isTrue);
    });

    testWidgets('a message fetch that never ends or fails does not block it',
        (tester) async {
      final home = await pumpHome(tester);
      final pref = memoryLanguage({})..markAccountRead();
      final asking = maybeAskLanguageOnce(home,
          language: pref,
          launchMessages: Completer<void>().future,
          launchMessagesWait: const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.byType(PreferredLanguageSheet), findsOneWidget);
      await tester.tap(find.byKey(PreferredLanguageSheet.skipKey));
      await tester.pumpAndSettle();
      await asking;

      final again = memoryLanguage({})..markAccountRead();
      final asking2 = maybeAskLanguageOnce(home,
          language: again,
          launchMessages: Future<void>.error(StateError('no service')));
      await tester.pumpAndSettle();
      expect(find.byType(PreferredLanguageSheet), findsOneWidget);
      await tester.tap(find.byKey(PreferredLanguageSheet.skipKey));
      await tester.pumpAndSettle();
      await asking2;
    });
  });

  group('the chips at phone width', () {
    // A Kiro chip centres itself in the width it is given, which in a Wrap
    // is the whole line: the phone showed one chip per row.
    const phone = Size(411, 891);

    Map<double, int> rows(WidgetTester tester) {
      final out = <double, int>{};
      for (final l in kBuiltInLanguages) {
        final chip = find.byKey(LanguageChips.chipKey(l.code));
        expect(chip, findsOneWidget, reason: l.name);
        final dy = tester.getTopLeft(chip).dy;
        out[dy] = (out[dy] ?? 0) + 1;
      }
      return out;
    }

    // Every line of chips, the shorter last one too, is centred: the gap
    // on its left matches the gap on its right.
    void expectCentredRows(WidgetTester tester) {
      final area = tester.getRect(find.byType(LanguageChips));
      final lines = <double, List<Rect>>{};
      for (final l in kBuiltInLanguages) {
        final r = tester.getRect(find.byKey(LanguageChips.chipKey(l.code)));
        lines.putIfAbsent(r.top, () => []).add(r);
      }
      for (final line in lines.values) {
        final left = line.map((r) => r.left).reduce((a, b) => a < b ? a : b);
        final right =
            line.map((r) => r.right).reduce((a, b) => a > b ? a : b);
        final leftGap = left - area.left;
        final rightGap = area.right - right;
        expect((leftGap - rightGap).abs(), lessThanOrEqualTo(1.0),
            reason: 'line at ${line.first.top}: left gap $leftGap, '
                'right gap $rightGap');
      }
      // The chips span the content width, so centred in it is centred on
      // the screen (both sides have the same gutter).
      expect((area.center.dx - phone.width / 2).abs(), lessThanOrEqualTo(1.0),
          reason: 'chip area $area');
    }

    void expectSharedRows(WidgetTester tester) {
      final r = rows(tester);
      expect(r.values.any((n) => n >= 2), isTrue,
          reason: 'at least two chips share a row: $r');
      expect(r.length, lessThanOrEqualTo(5),
          reason: '9 chips take a few rows, not one each: $r');
      for (final l in kBuiltInLanguages) {
        final w = tester.getSize(find.byKey(LanguageChips.chipKey(l.code)));
        expect(w.width, lessThan(phone.width - 40),
            reason: '${l.name} hugs its label');
      }
      expectCentredRows(tester);
    }

    testWidgets('the sheet puts several chips on a row', (tester) async {
      await setSize(tester, phone);
      late BuildContext home;
      await tester.pumpWidget(frame(Builder(builder: (context) {
        home = context;
        return const Scaffold(body: SizedBox.expand());
      })));
      final pref = memoryLanguage({});
      unawaited(askPreferredLanguage(home, language: pref));
      await tester.pumpAndSettle();
      expect(find.byType(PreferredLanguageSheet), findsOneWidget);
      expectSharedRows(tester);
      // A chip still selects by a tap on its label.
      await tester.tap(find.text('Tamil'));
      await tester.pump();
      await tester.tap(find.byKey(PreferredLanguageSheet.continueKey));
      await tester.pumpAndSettle();
      expect(find.byType(PreferredLanguageSheet), findsNothing);
    });

    testWidgets('the page puts several chips on a row', (tester) async {
      await setSize(tester, phone);
      await tester.pumpWidget(frame(PreferredLanguageView(
          language: memoryLanguage({}), onDone: () {})));
      await tester.pumpAndSettle();
      expectSharedRows(tester);
    });
  });

  group('the one-time sheet behind long launch messages', () {
    Future<BuildContext> pumpHome(WidgetTester tester) async {
      await setSize(tester, const Size(360, 800));
      late BuildContext home;
      await tester.pumpWidget(frame(Builder(builder: (context) {
        home = context;
        return const Scaffold(body: SizedBox.expand());
      })));
      return home;
    }

    testWidgets('messages read for 30 seconds still get the question after',
        (tester) async {
      final home = await pumpHome(tester);
      final pref = memoryLanguage({})..markAccountRead();
      final messages = Completer<void>();
      final asking = maybeAskLanguageOnce(home,
          language: pref, launchMessages: messages.future);
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(find.byType(PreferredLanguageSheet), findsNothing);
      messages.complete();
      await tester.pumpAndSettle();
      expect(find.byType(PreferredLanguageSheet), findsOneWidget);
      await tester.tap(find.byKey(PreferredLanguageSheet.skipKey));
      await tester.pumpAndSettle();
      await asking;
      expect(pref.answered, isTrue);
    });

    testWidgets('a dialog still on top: waits and asks once it closes',
        (tester) async {
      final home = await pumpHome(tester);
      final pref = memoryLanguage({})..markAccountRead();
      unawaited(showDialog<void>(
          context: home,
          builder: (_) => const AlertDialog(content: Text('step 2'))));
      await tester.pumpAndSettle();
      final asking = maybeAskLanguageOnce(home,
          language: pref, launchMessages: Future<void>.value());
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(find.byType(PreferredLanguageSheet), findsNothing,
          reason: 'never stacked over the dialog');
      expect(pref.answered, isFalse, reason: 'not given up either');
      Navigator.of(tester.element(find.text('step 2'))).pop();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.byType(PreferredLanguageSheet), findsOneWidget);
      await tester.tap(find.text('Hindi'));
      await tester.pump();
      await tester.tap(find.byKey(PreferredLanguageSheet.continueKey));
      await tester.pumpAndSettle();
      await asking;
      expect(pref.code, 'hi');
    });

    testWidgets('a screen left on top past the cap: not asked this launch',
        (tester) async {
      final home = await pumpHome(tester);
      final pref = memoryLanguage({})..markAccountRead();
      unawaited(showDialog<void>(
          context: home,
          builder: (_) => const AlertDialog(content: Text('stuck'))));
      await tester.pumpAndSettle();
      final asking = maybeAskLanguageOnce(home,
          language: pref,
          launchMessages: Future<void>.value(),
          homeWait: const Duration(seconds: 5));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await asking;
      expect(find.byType(PreferredLanguageSheet), findsNothing);
      expect(pref.answered, isFalse, reason: 'asked again next launch');
    });

    test('the long caps are for a hang, not for reading', () {
      expect(kLanguageLaunchMessagesWait, greaterThanOrEqualTo(
          const Duration(minutes: 3)));
      expect(kLanguageHomeWait, greaterThanOrEqualTo(
          const Duration(minutes: 1)));
    });
  });

  group('the Settings row', () {
    testWidgets('shows the choice and changes it with the same chips',
        (tester) async {
      await setSize(tester, const Size(360, 800));
      final pref = memoryLanguage({});
      await tester.pumpWidget(frame(Scaffold(
        body: ListView(children: [PreferredLanguageRow(language: pref)]),
      )));
      expect(find.text(kLanguageRowTitle), findsOneWidget);
      expect(find.text(kLanguageNotChosen), findsOneWidget);

      await tester.tap(find.byKey(PreferredLanguageRow.rowKey));
      await tester.pumpAndSettle();
      expect(find.byType(PreferredLanguageSheet), findsOneWidget);
      // Saving, not asking: no Skip.
      expect(find.byKey(PreferredLanguageSheet.skipKey), findsNothing);
      expect(find.text(kLanguageSaveLabel), findsOneWidget);

      await tester.tap(find.text('Bengali'));
      await tester.pump();
      await tester.tap(find.byKey(PreferredLanguageSheet.continueKey));
      await tester.pumpAndSettle();
      expect(pref.code, 'bn');
      expect(pref.showHindi, isTrue);
      expect(find.text('Bengali'), findsOneWidget);
      expect(find.text(kLanguageNotChosen), findsNothing);

      // Opened again, the current choice is selected.
      await tester.tap(find.byKey(PreferredLanguageRow.rowKey));
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<KiroPill>(find.byKey(LanguageChips.chipKey('bn')))
              .selected,
          isTrue);
    });
  });
}
