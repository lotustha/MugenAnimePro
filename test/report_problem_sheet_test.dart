import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/modules/watch-anime/views/report_problem_sheet.dart';
import 'package:suraj_anime/app/utils/playback_report.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

/// The "Report a problem" sheet on the watch page, ported from NooN.
///
/// From the 628 playback reports studied on 2026-12-20 (NooN): the sheet
/// opened with "Video won't play" already chosen and Send live, so a note
/// typed without touching a chip was filed as not_playing whatever it said.
/// Nothing is chosen here when it opens, and Send waits for a reason.
Future<void> _open(WidgetTester tester, Widget sheet) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => Center(
          child: TextButton(
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              builder: (_) => sheet,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

/// Whether the chip that reads [label] is the chosen one.
bool _chipSelected(WidgetTester tester, String label) => tester
    .widget<KiroPill>(find.widgetWithText(KiroPill, label))
    .selected;

final _sendButton = find.byType(FilledButton);

bool _sendEnabled(WidgetTester tester) =>
    tester.widget<FilledButton>(_sendButton).onPressed != null;

void main() {
  late List<(PlaybackProblem, String)> sent;
  late bool accept;

  Widget sheet() => ReportProblemSheet(
        episodeLabel: 'Naruto · Episode 2',
        onSend: (problem, note) async {
          sent.add((problem, note));
          return accept;
        },
      );

  setUp(() {
    sent = [];
    accept = true;
  });

  testWidgets('every reason is on screen at once as a chip', (tester) async {
    await _open(tester, sheet());
    for (final p in PlaybackProblem.values) {
      expect(find.widgetWithText(KiroPill, p.label), findsOneWidget,
          reason: '$p');
    }
    expect(find.text('Report a problem'), findsOneWidget);
    expect(find.text('Naruto · Episode 2'), findsOneWidget);
  });

  testWidgets('opens with no reason chosen and nothing to send',
      (tester) async {
    await _open(tester, sheet());

    for (final p in PlaybackProblem.values) {
      expect(_chipSelected(tester, p.label), isFalse, reason: '$p');
    }
    expect(_sendEnabled(tester), isFalse);
    // The button says what is missing instead of looking broken.
    expect(find.text('Pick what went wrong'), findsOneWidget);
    expect(find.text('Send report'), findsNothing);
  });

  testWidgets('a note alone does not make a report', (tester) async {
    await _open(tester, sheet());

    await tester.enterText(find.byType(TextField), 'Tamil please');
    await tester.pump();
    expect(_sendEnabled(tester), isFalse);

    await tester.tap(_sendButton, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(sent, isEmpty);
    expect(find.text('Report a problem'), findsOneWidget);
  });

  testWidgets('picking a reason lights it and arms Send', (tester) async {
    await _open(tester, sheet());

    await tester.tap(find.text(PlaybackProblem.noAudio.label));
    await tester.pumpAndSettle();

    expect(_chipSelected(tester, PlaybackProblem.noAudio.label), isTrue);
    expect(_chipSelected(tester, PlaybackProblem.notPlaying.label), isFalse);
    expect(_sendEnabled(tester), isTrue);
    expect(find.text('Send report'), findsOneWidget);

    await tester.tap(_sendButton);
    await tester.pumpAndSettle();
    expect(sent, [(PlaybackProblem.noAudio, '')]);
    // Sent: the sheet closes.
    expect(find.text('Report a problem'), findsNothing);
  });

  testWidgets('one tap moves the choice to another reason', (tester) async {
    await _open(tester, sheet());

    await tester.tap(find.text(PlaybackProblem.wrongEpisode.label));
    await tester.pumpAndSettle();
    await tester.tap(find.text(PlaybackProblem.wrongLanguage.label));
    await tester.pumpAndSettle();

    expect(_chipSelected(tester, PlaybackProblem.wrongEpisode.label), isFalse);
    expect(_chipSelected(tester, PlaybackProblem.wrongLanguage.label), isTrue);
  });

  testWidgets('wrong language is its own reason, apart from wrong episode',
      (tester) async {
    await _open(tester, sheet());

    await tester.enterText(find.byType(TextField), 'Tamil please');
    await tester.tap(find.text('Wrong language / audio'));
    await tester.pumpAndSettle();
    await tester.tap(_sendButton);
    await tester.pumpAndSettle();

    expect(sent, [(PlaybackProblem.wrongLanguage, 'Tamil please')]);
    expect(sent.single.$1.wire, 'wrong_language');
  });

  testWidgets('a report that was not taken keeps the sheet, reason and note',
      (tester) async {
    accept = false;
    await _open(tester, sheet());

    await tester.enterText(find.byType(TextField), 'stops at 10:00');
    await tester.tap(find.text(PlaybackProblem.notPlaying.label));
    await tester.pumpAndSettle();
    await tester.tap(_sendButton);
    await tester.pumpAndSettle();

    expect(sent, hasLength(1));
    expect(find.text('Report a problem'), findsOneWidget);
    expect(find.text('stops at 10:00'), findsOneWidget);
    expect(_chipSelected(tester, PlaybackProblem.notPlaying.label), isTrue);
    expect(_sendEnabled(tester), isTrue);
  });

  testWidgets('fits a small phone with the keyboard up', (tester) async {
    tester.view.physicalSize = const Size(720, 1280);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    await _open(tester, sheet());
    await tester.showKeyboard(find.byType(TextField));
    tester.view.viewInsets = const FakeViewPadding(bottom: 600);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('the reasons sit side by side, each only as wide as its label',
      (tester) async {
    await _open(tester, sheet());
    final sheetWidth = tester.getSize(find.byType(ReportProblemSheet)).width;
    final chips = find.byType(KiroPill);
    expect(chips, findsNWidgets(PlaybackProblem.values.length));
    final rects = [
      for (var i = 0; i < PlaybackProblem.values.length; i++)
        tester.getRect(chips.at(i))
    ];
    for (final r in rects) {
      expect(r.width, lessThan(sheetWidth / 2),
          reason: 'a chip must not take the whole line');
    }
    expect(rects[1].top, rects[0].top,
        reason: 'the first two reasons share a line');
  });
}
