import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/sources/home_filter.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_filter_chips.dart';
import 'package:suraj_anime/app/utils/preferred_language.dart';
import 'package:suraj_anime/app/views/views/hindi_switch_widgets.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

PreferredLanguage memoryLanguage(Map<String, Object?> box) => PreferredLanguage(
      read: (k) => box[k],
      write: (k, v) => box[k] = v,
      remove: box.remove,
    );

/// The Settings row, the Hindi chip's offer and the Home chips with Hindi
/// off.
void main() {
  var n = 0;
  late GetStorage box;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = Directory.systemTemp.createTempSync('gs_test').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir,
    );
  });

  setUp(() async {
    final name = 'hindi_switch_view_${n++}';
    await GetStorage.init(name);
    box = GetStorage(name);
    await box.erase();
    Get.reset();
    offerHindiOnOverride = null;
    // The audio question has its own group below; elsewhere it is waved off.
    askAudioOverride = (_) async => null;
  });

  tearDown(() {
    Get.reset();
    offerHindiOnOverride = null;
    askAudioOverride = null;
  });

  Widget frame(Widget body) => MaterialApp(home: Scaffold(body: body));

  group('sending the switch to the account', () {
    test('waits until the account was read, so its lists are not overwritten',
        () {
      final pref = memoryLanguage({});
      var pushes = 0;
      // Before the account's favourites and history are on the phone, the
      // `/user` POST would send empty lists over them.
      applyShowHindi(false, language: pref, push: () => pushes++);
      expect(pushes, 0);
      expect(pref.showHindi, isFalse);
      expect(pref.pendingChange, isNotNull);
      // The account lands: the phone's newer switch goes up with it.
      expect(pref.adoptFromServer({'showAds': 1}), isTrue);
      expect(pref.showHindi, isFalse);

      // Once read, a flip is sent at once; the same value sends nothing.
      applyShowHindi(true, language: pref, push: () => pushes++);
      expect(pushes, 1);
      applyShowHindi(true, language: pref, push: () => pushes++);
      expect(pushes, 1);
    });
  });

  group('the Settings row', () {
    testWidgets('shows the switch on by default and turns Hindi off and on',
        (tester) async {
      final pref = memoryLanguage({});
      await tester.pumpWidget(
          frame(ListView(children: [ShowHindiRow(language: pref)])));
      expect(find.text(kShowHindiRowTitle), findsOneWidget);
      expect(find.text(kShowHindiOnSummary), findsOneWidget);
      expect(tester.widget<KiroSwitch>(find.byType(KiroSwitch)).value, isTrue);

      await tester.tap(find.byType(KiroSwitch));
      await tester.pumpAndSettle();
      expect(pref.showHindi, isFalse);
      expect(pref.syncFields(), {'showHindi': false});
      expect(find.text(kShowHindiOffSummary), findsOneWidget);
      expect(tester.widget<KiroSwitch>(find.byType(KiroSwitch)).value, isFalse);

      // The whole row is a target too.
      await tester.tap(find.text(kShowHindiRowTitle));
      await tester.pumpAndSettle();
      expect(pref.showHindi, isTrue);
      expect(find.text(kShowHindiOnSummary), findsOneWidget);
    });

    testWidgets('follows a language picked elsewhere', (tester) async {
      final pref = memoryLanguage({});
      await tester.pumpWidget(
          frame(ListView(children: [ShowHindiRow(language: pref)])));
      pref.choose('en');
      await tester.pump();
      expect(tester.widget<KiroSwitch>(find.byType(KiroSwitch)).value, isFalse);
      // Tamil lives on the Hindi catalogue: it turns Hindi back on.
      pref.choose('ta');
      await tester.pump();
      expect(tester.widget<KiroSwitch>(find.byType(KiroSwitch)).value, isTrue);
    });
  });

  group('the Hindi chip offer', () {
    Future<List<LanguageFilter>> tapHindi(
        WidgetTester tester, PreferredLanguage pref) async {
      final picked = <LanguageFilter>[];
      await tester.pumpWidget(frame(Builder(
        builder: (context) => TextButton(
          onPressed: () => tapLanguageChip(context, LanguageFilter.hindi,
              hindiOn: pref.showHindi, select: picked.add, language: pref),
          child: const Text('Hindi'),
        ),
      )));
      await tester.tap(find.text('Hindi'));
      await tester.pumpAndSettle();
      return picked;
    }

    testWidgets('with Hindi on, the chip selects at once', (tester) async {
      final pref = memoryLanguage({});
      final picked = await tapHindi(tester, pref);
      expect(picked, [LanguageFilter.hindi]);
      expect(find.byType(HindiOffSheet), findsNothing);
    });

    testWidgets('with Hindi off, Not now leaves everything as it was',
        (tester) async {
      final pref = memoryLanguage({kShowHindiKey: false});
      final picked = await tapHindi(tester, pref);
      expect(find.text(kHindiOffTitle), findsOneWidget);
      expect(find.text(kHindiOffMessage), findsOneWidget);
      await tester.tap(find.byKey(HindiOffSheet.notNowKey));
      await tester.pumpAndSettle();
      expect(picked, isEmpty);
      expect(pref.showHindi, isFalse);
    });

    testWidgets('with Hindi off, Turn on brings Hindi back and selects it',
        (tester) async {
      final pref = memoryLanguage({kShowHindiKey: false});
      final picked = await tapHindi(tester, pref);
      await tester.tap(find.byKey(HindiOffSheet.turnOnKey));
      await tester.pumpAndSettle();
      expect(picked, [LanguageFilter.hindi]);
      expect(pref.showHindi, isTrue);
      expect(find.byType(HindiOffSheet), findsNothing);
    });

    testWidgets('dismissing the sheet counts as Not now', (tester) async {
      final pref = memoryLanguage({kShowHindiKey: false});
      final picked = await tapHindi(tester, pref);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(picked, isEmpty);
      expect(pref.showHindi, isFalse);
    });

    testWidgets('fits a phone at a large text size', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.6)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                offerHindiOn(context, language: memoryLanguage({})),
            child: const Text('open'),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(HindiOffSheet.turnOnKey), findsOneWidget);
    });
  });

  group('the Home chips', () {
    Future<(HomeFilter, PreferredLanguage)> pumpChips(
        WidgetTester tester, Map<String, Object?> store) async {
      final pref = memoryLanguage(store);
      final filter = HomeFilter(box: box, language: pref);
      Get.put<HomeFilter>(filter);
      await tester.pumpWidget(frame(const KiroFilterChips()));
      return (filter, pref);
    }

    bool selected(WidgetTester tester, String label) =>
        tester.widget<KiroChip>(find.widgetWithText(KiroChip, label)).selected;

    testWidgets('with Hindi on: as today', (tester) async {
      final (filter, _) = await pumpChips(tester, {});
      expect(find.text('Categories'), findsOneWidget);
      await tester.tap(find.text('Hindi'));
      await tester.pumpAndSettle();
      expect(filter.filter.value, LanguageFilter.hindi);
      expect(selected(tester, 'Hindi'), isTrue);
    });

    testWidgets('with Hindi off: the chips stay, Hindi offers to turn it on',
        (tester) async {
      final (filter, pref) = await pumpChips(tester, {kShowHindiKey: false});
      filter.set(LanguageFilter.hindi);
      await tester.pump();
      // A kept Hindi chip is drawn as All; Categories (Hindi genres) hides.
      expect(selected(tester, 'All'), isTrue);
      expect(selected(tester, 'Hindi'), isFalse);
      expect(find.text('Categories'), findsNothing);

      var offered = 0;
      offerHindiOnOverride = () async {
        offered++;
        return false;
      };
      await tester.tap(find.text('Hindi'));
      await tester.pumpAndSettle();
      expect(offered, 1);
      expect(selected(tester, 'Hindi'), isFalse);

      await tester.tap(find.text('Sub/Dub'));
      await tester.pumpAndSettle();
      expect(filter.filter.value, LanguageFilter.subDub);
      expect(selected(tester, 'Sub/Dub'), isTrue);

      offerHindiOnOverride = () async => true;
      await tester.tap(find.text('Hindi'));
      await tester.pumpAndSettle();
      expect(pref.showHindi, isTrue);
      expect(filter.effective, LanguageFilter.hindi);
      expect(selected(tester, 'Hindi'), isTrue);
      expect(find.text('Categories'), findsOneWidget);
    });
  });

  group('the audio question after the switch moves', () {
    test('which question each preferred language raises', () {
      // Off: only Japanese and English play on Sub/Dub titles.
      expect(audioAskAfterHindiSwitch(on: false, code: 'hi'),
          HindiAudioAsk.subDubAudio);
      expect(audioAskAfterHindiSwitch(on: false, code: null),
          HindiAudioAsk.subDubAudio);
      expect(audioAskAfterHindiSwitch(on: false, code: 'ta'),
          HindiAudioAsk.subDubAudio);
      expect(audioAskAfterHindiSwitch(on: false, code: 'ja'), isNull);
      expect(audioAskAfterHindiSwitch(on: false, code: 'en'), isNull);
      // On: offer Hindi unless it is already the choice, or none was made
      // (none already starts on Hindi).
      expect(audioAskAfterHindiSwitch(on: true, code: 'ja'),
          HindiAudioAsk.hindiAudio);
      expect(audioAskAfterHindiSwitch(on: true, code: 'ta'),
          HindiAudioAsk.hindiAudio);
      expect(audioAskAfterHindiSwitch(on: true, code: 'hi'), isNull);
      expect(audioAskAfterHindiSwitch(on: true, code: null), isNull);
    });

    Future<void> pumpRow(WidgetTester tester, PreferredLanguage pref) => tester
        .pumpWidget(frame(ListView(children: [ShowHindiRow(language: pref)])));

    testWidgets('Hindi audio, Hindi off: asks, and the pick is stored',
        (tester) async {
      final pref = memoryLanguage({});
      pref.choose('hi');
      final asked = <HindiAudioAsk>[];
      askAudioOverride = (ask) async {
        asked.add(ask);
        return 'ja';
      };
      await pumpRow(tester, pref);
      await tester.tap(find.byType(KiroSwitch));
      await tester.pumpAndSettle();
      expect(asked, [HindiAudioAsk.subDubAudio]);
      expect(pref.code, 'ja');
      expect(pref.showHindi, isFalse);
    });

    testWidgets('Not now keeps the language, and Hindi stays off',
        (tester) async {
      final pref = memoryLanguage({});
      pref.choose('hi');
      await pumpRow(tester, pref);
      await tester.tap(find.byType(KiroSwitch));
      await tester.pumpAndSettle();
      expect(pref.code, 'hi');
      expect(pref.showHindi, isFalse);
    });

    testWidgets('English already chosen: Hindi on asks, off again does not',
        (tester) async {
      final pref = memoryLanguage({});
      pref.choose('en'); // turns Hindi off with it
      final asked = <HindiAudioAsk>[];
      askAudioOverride = (ask) async {
        asked.add(ask);
        return null; // Keep English
      };
      await pumpRow(tester, pref);
      await tester.tap(find.byType(KiroSwitch));
      await tester.pumpAndSettle();
      expect(asked, [HindiAudioAsk.hindiAudio]);
      expect(pref.showHindi, isTrue);
      expect(pref.code, 'en');

      await tester.tap(find.byType(KiroSwitch));
      await tester.pumpAndSettle();
      expect(asked, [HindiAudioAsk.hindiAudio], reason: 'English fits Sub/Dub');
      expect(pref.showHindi, isFalse);
    });

    testWidgets('Hindi on with Use Hindi makes Hindi the audio',
        (tester) async {
      final pref = memoryLanguage({});
      pref.choose('ja');
      askAudioOverride = (_) async => 'hi';
      await pumpRow(tester, pref);
      await tester.tap(find.byType(KiroSwitch));
      await tester.pumpAndSettle();
      expect(pref.code, 'hi');
      expect(pref.showHindi, isTrue);
    });

    testWidgets('the Turn on Hindi offer asks about Hindi audio too',
        (tester) async {
      final pref = memoryLanguage({});
      pref.choose('en');
      offerHindiOnOverride = () async => true;
      askAudioOverride = (_) async => 'hi';
      late BuildContext ctx;
      await tester.pumpWidget(frame(Builder(builder: (c) {
        ctx = c;
        return const SizedBox();
      })));
      expect(await offerHindiOn(ctx, language: pref), isTrue);
      await tester.pumpAndSettle();
      expect(pref.showHindi, isTrue);
      expect(pref.code, 'hi');
    });

    testWidgets('the real sheets: English dub, then Keep', (tester) async {
      askAudioOverride = null;
      final pref = memoryLanguage({});
      pref.choose('hi');
      await pumpRow(tester, pref);
      await tester.tap(find.byType(KiroSwitch));
      await tester.pumpAndSettle();
      expect(find.text(kSubDubAudioTitle), findsOneWidget);
      expect(find.text(kJapaneseSubLabel), findsOneWidget);
      await tester.tap(find.byKey(SubDubAudioSheet.englishKey));
      await tester.pumpAndSettle();
      expect(pref.code, 'en');
      expect(pref.showHindi, isFalse);

      await tester.tap(find.byType(KiroSwitch));
      await tester.pumpAndSettle();
      expect(find.text(kHindiAudioTitle), findsOneWidget);
      expect(find.text('Keep English'), findsOneWidget);
      await tester.tap(find.byKey(HindiAudioSheet.keepKey));
      await tester.pumpAndSettle();
      expect(pref.code, 'en');
      expect(pref.showHindi, isTrue);
    });
  });
}
