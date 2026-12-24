import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/cast/cast_channel.dart';
import 'package:suraj_anime/app/data/cast/cast_service.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/playback_resolver.dart';

import 'support/storage_probe.dart';

// Loads that overlap (a second episode, server or quality picked before the
// first one reached the TV) and loads the TV refuses.

const _master = '''
#EXTM3U
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="Hindi",LANGUAGE="hi",DEFAULT=YES,URI="hi.m3u8"
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="Japanese",LANGUAGE="ja",URI="ja.m3u8"
#EXT-X-STREAM-INF:BANDWIDTH=800000,RESOLUTION=640x360,AUDIO="a"
360.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=2800000,RESOLUTION=1280x720,AUDIO="a"
720.m3u8
''';

class _Tv implements CastPlatform {
  final bus = StreamController<Map>.broadcast();
  final loads = <Map<String, Object?>>[];

  /// Answers each load in turn; past the end every load is accepted.
  final answers = <Future<void> Function()>[];

  @override
  Stream<Map> get events => bus.stream;
  @override
  Future<bool> init() async => true;
  @override
  Future<void> load(Map<String, Object?> media) {
    loads.add(media);
    return answers.isEmpty ? Future.value() : answers.removeAt(0)();
  }

  @override
  dynamic noSuchMethod(Invocation i) => Future<void>.value();
}

Future<void> _refuse() async => throw Exception('load_failed');

void main() {
  late HttpServer origin;
  late _Tv tv;
  late CastService cast;
  Completer<void>? lanGate;

  setUpAll(() async {
    useTempStorageDir('gs_cast_load');
    // The test binding answers every request with 400; these are real ones,
    // to this machine.
    HttpOverrides.global = null;
    await GetStorage.init();
    origin = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    origin.listen((r) async {
      r.response.headers.contentType =
          ContentType('application', 'vnd.apple.mpegurl');
      r.response.write(_master);
      await r.response.close();
    });
  });
  tearDownAll(() => origin.close(force: true));

  setUp(() async {
    lanGate = null;
    tv = _Tv();
    cast = CastService(
        platform: tv,
        lanAddress: () async {
          await lanGate?.future;
          return '127.0.0.1';
        });
    await cast.start();
    tv.bus.add({'type': 'session', 'state': 'connected', 'device': 'TV'});
    await pumpEventQueue();
  });
  tearDown(() => cast.onClose());

  CastMedia episode(int n) => CastMedia(
        plan: NativePlan('http://127.0.0.1:${origin.port}/ep$n/master.m3u8',
            const {}, const []),
        title: 'Episode $n',
        series: 'Show',
        episodeLabel: 'E$n',
        poster: '',
        episodeKey: '/episode/show-1x$n/',
      );

  test('overlapping loads: neither fails and the TV gets the last one',
      () async {
    await Future.wait([cast.load(episode(1)), cast.load(episode(2))]);
    expect(tv.loads, hasLength(1));
    expect(tv.loads.single['title'], 'E2');
    expect(cast.media.value?.episodeKey, '/episode/show-1x2/');
    expect(cast.qualities, hasLength(2));
    // Its proxy is up: the address the TV was given answers.
    final client = HttpClient();
    final res =
        await (await client.getUrl(Uri.parse(tv.loads.single['url'] as String)))
            .close();
    expect(res.statusCode, 200);
    client.close(force: true);
  });

  test('back to the first episode while the second is being prepared',
      () async {
    await cast.load(episode(1));
    await Future.wait([cast.load(episode(2)), cast.load(episode(1))]);
    expect(tv.loads.last['title'], 'E1');
    expect(cast.qualities, hasLength(2));
  });

  test('the session ending mid-load is not an error', () async {
    lanGate = Completer();
    final load = cast.load(episode(1));
    tv.bus.add({'type': 'session', 'state': 'none'});
    await pumpEventQueue();
    lanGate!.complete();
    await load;
    expect(tv.loads, isEmpty);
    expect(cast.media.value, isNull);
  });

  test('a load the TV drops for a newer one is not an error', () async {
    final dropped = Completer<void>();
    tv.answers.add(() => dropped.future);
    final first = cast.load(episode(1));
    while (tv.loads.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    final second = cast.load(episode(2));
    dropped.completeError(Exception('replaced'));
    await Future.wait([first, second]);
    expect(cast.media.value?.episodeKey, '/episode/show-1x2/');
  });

  test('a refused quality goes back to the one the TV was on', () async {
    await cast.load(episode(1));
    final before = tv.loads.single['url'];
    tv.answers.add(_refuse);
    await cast.setQuality(1);
    expect(cast.quality.value, isNull);
    expect(tv.loads, hasLength(3));
    expect(tv.loads.last['url'], before);
  });

  test('a refused audio goes back to the one the TV was on', () async {
    await cast.load(episode(1));
    final was = cast.audio.value;
    final other = cast.audios.firstWhere((a) => a != was);
    tv.answers.add(_refuse);
    await cast.setAudio(other);
    expect(cast.audio.value, was);
    expect(tv.loads.last['url'], tv.loads.first['url']);
  });

  test('a TV that refuses the way back too does not throw', () async {
    await cast.load(episode(1));
    tv.answers.addAll([_refuse, _refuse]);
    await cast.setQuality(1);
    expect(tv.loads, hasLength(3));
    expect(cast.loading.value, isFalse);
  });

  test('audio then quality in quick succession keeps both', () async {
    await cast.load(episode(1));
    final other = cast.audios.firstWhere((a) => a != cast.audio.value);
    await Future.wait([cast.setAudio(other), cast.setQuality(1)]);
    expect(cast.audio.value, other);
    expect(cast.quality.value, 1);
    final both = tv.loads.last['url'];
    await cast.setQuality(null);
    await cast.setQuality(1);
    expect(tv.loads.last['url'], both);
  });

  test('a quality tapped while another episode loads does not cancel it',
      () async {
    await cast.load(episode(1));
    await Future.wait([cast.load(episode(2)), cast.setQuality(1)]);
    expect(tv.loads.last['title'], 'E2');
    expect(cast.quality.value, isNull);
  });
}
