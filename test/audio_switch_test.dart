import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/modules/watch-anime/views/watch_page_parts.dart';
import 'package:suraj_anime/app/utils/server_choice.dart';

/// The page's Sub/Dub switch: two named sides, the playing one lit.
void main() {
  Future<List<SubDubAudio>> pump(WidgetTester t, SubDubAudio? selected,
      {double width = 360, double textScale = 1}) async {
    final picked = <SubDubAudio>[];
    t.view.physicalSize = Size(width, 200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
            size: Size(width, 200),
            textScaler: TextScaler.linear(textScale)),
        child: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: AudioSwitch(selected: selected, onSelected: picked.add),
          ),
        ),
      ),
    ));
    return picked;
  }

  testWidgets('both languages are named, with their tag', (t) async {
    await pump(t, SubDubAudio.sub);
    expect(find.text('Japanese'), findsOneWidget);
    expect(find.text('SUB'), findsOneWidget);
    expect(find.text('English'), findsOneWidget);
    expect(find.text('DUB'), findsOneWidget);
  });

  testWidgets('tapping the other side picks it; the lit side does nothing',
      (t) async {
    final picked = await pump(t, SubDubAudio.sub);
    await t.tap(find.byKey(AudioSwitch.keyOf(SubDubAudio.sub)));
    await t.tap(find.byKey(AudioSwitch.keyOf(SubDubAudio.dub)));
    await t.pumpAndSettle();
    expect(picked, [SubDubAudio.dub]);
  });

  testWidgets('announced as a selected button', (t) async {
    final handle = t.ensureSemantics();
    await pump(t, SubDubAudio.dub);
    expect(
        t.getSemantics(find.byKey(AudioSwitch.keyOf(SubDubAudio.dub))),
        isSemantics(
            label: 'English audio, dubbed',
            isButton: true,
            isSelected: true,
            hasSelectedState: true));
    handle.dispose();
  });

  testWidgets('narrow and large text: no overflow', (t) async {
    await pump(t, SubDubAudio.sub, width: 280, textScale: 1.6);
    expect(t.takeException(), isNull);
  });

  testWidgets('a raw server lights neither side', (t) async {
    final picked = await pump(t, null);
    await t.tap(find.byKey(AudioSwitch.keyOf(SubDubAudio.sub)));
    await t.pumpAndSettle();
    expect(picked, [SubDubAudio.sub]);
  });
}
