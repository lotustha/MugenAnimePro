import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/offline/hls_playlists.dart';
import 'package:suraj_anime/app/modules/watch-anime/views/download_picker_sheet.dart';

HlsVariant _v(String name, int bw) => HlsVariant(
    bandwidth: bw,
    name: name,
    resolution: null,
    uri: Uri.parse('https://h.example/$name.m3u8'));

/// A Sub/Dub master: three rungs, the sound muxed in, no audio renditions.
final _subDub = HlsMaster(variants: [
  _v('1080p', 5500000),
  _v('720p', 2800000),
  _v('480p', 800000),
], audios: const []);

Future<void> _open(WidgetTester tester, Widget sheet) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              builder: (_) => sheet),
          child: const Text('open'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a Sub/Dub sheet shows its one audio and the note', (t) async {
    HlsVariant? picked;
    HlsAudio? audio;
    await _open(
      t,
      DownloadPickerSheet(
        master: _subDub,
        durationSeconds: 1440,
        fixedAudio: 'Sub',
        note: 'English subtitles included',
        onConfirm: (v, a) {
          picked = v;
          audio = a;
        },
      ),
    );

    expect(find.text('AUDIO'), findsOneWidget);
    expect(find.text('Sub'), findsOneWidget);
    expect(find.text('English subtitles included'), findsOneWidget);
    // The audio is in the video: the estimate is the bitrate alone.
    // 2.8 Mbps x 1440 s / 8 = 504,000,000 B = ~481 MB.
    expect(find.text('720p · ~481 MB'), findsOneWidget);

    await t.tap(find.text('Download'));
    await t.pumpAndSettle();
    expect(picked?.name, '720p');
    expect(audio, isNull);
  });

  testWidgets('a Hindi sheet is unchanged: no audio row without renditions',
      (t) async {
    await _open(
      t,
      DownloadPickerSheet(
          master: _subDub, durationSeconds: 0, onConfirm: (_, __) {}),
    );
    expect(find.text('AUDIO'), findsNothing);
    expect(find.text('720p'), findsOneWidget);
  });
}
