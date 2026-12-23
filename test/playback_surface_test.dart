import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/playback_surface.dart';

class _FakeSurface implements PlaybackSurface {
  final calls = <String>[];
  @override
  int? playheadSeconds = 17;
  @override
  bool paused = true;
  @override
  bool canSeek = true;
  @override
  Future<void> play() async => calls.add('play');
  @override
  Future<void> pause() async => calls.add('pause');
  @override
  Future<void> seekTo(int s) async => calls.add('seekTo($s)');
}

class _Driver with PlaybackSurfaceDriver {
  @override
  PlaybackSurface? activeSurface;
}

void main() {
  test('controller drives the active surface', () async {
    final c = _Driver();
    final s = _FakeSurface();
    c.activeSurface = s;
    await c.pause();
    await c.play();
    await c.seekTo(42);
    expect(s.calls, ['pause', 'play', 'seekTo(42)']);
    expect(c.canSeek, isTrue);
    expect(c.paused, isTrue);
    expect(c.playheadSeconds, 17);
  });

  test('with no surface the calls are no-ops', () async {
    final c = _Driver();
    c.activeSurface = null;
    await c.pause();
    await c.play();
    await c.seekTo(3);
    expect(c.canSeek, isFalse);
    expect(c.paused, isFalse);
    expect(c.playheadSeconds, isNull);
  });
}
