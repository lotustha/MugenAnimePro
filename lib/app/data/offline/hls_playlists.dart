/// HLS playlist parsing and rewriting for the offline download pipeline.
///
/// Everything here is string-in/string-out pure Dart — no network, no
/// Flutter — so the whole module is unit-tested (test/hls_playlists_test.dart)
/// against fixtures captured from the live fireplayer CDN.
///
/// Source shape (verified 2026-08-28): master carries video-only variants
/// plus up to seven `TYPE=AUDIO` renditions in one "audio" group; media
/// playlists list absolute segment URLs spread across several CDN hosts with
/// disguised extensions (.js/.css/.woff) that are really MPEG-TS.
library;

import 'package:suraj_anime/app/modules/watch-anime/playback/audio_track_picker.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/player_format.dart'
    show audioLanguageCode;

/// Thrown when a playlist uses a feature the offline pipeline cannot store
/// faithfully (encryption keys, for now). Surfaced to the user as "this
/// episode can't be downloaded" before any bytes are fetched.
class UnsupportedPlaylist implements Exception {
  final String reason;
  UnsupportedPlaylist(this.reason);
  @override
  String toString() => 'UnsupportedPlaylist: $reason';
}

class HlsVariant {
  final int bandwidth;
  final String? resolution;
  final String? name;
  final String? codecs;
  final Uri uri;
  const HlsVariant({
    required this.bandwidth,
    required this.uri,
    this.resolution,
    this.name,
    this.codecs,
  });
}

class HlsAudio {
  final String name;
  final String? lang;
  final Uri uri;
  const HlsAudio({required this.name, required this.uri, this.lang});
}

class HlsMaster {
  final List<HlsVariant> variants;
  final List<HlsAudio> audios;
  const HlsMaster({required this.variants, required this.audios});

  static HlsMaster parse(String text, Uri baseUri) {
    final variants = <HlsVariant>[];
    final audios = <HlsAudio>[];
    final lines = text.split('\n').map((l) => l.trim()).toList();
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (line.startsWith('#EXT-X-MEDIA:')) {
        final attrs = _attributes(line.substring('#EXT-X-MEDIA:'.length));
        if (attrs['TYPE'] != 'AUDIO') continue;
        final uri = attrs['URI'];
        if (uri == null || uri.isEmpty) continue;
        audios.add(HlsAudio(
          name: attrs['NAME'] ?? attrs['LANGUAGE'] ?? 'Audio',
          lang: attrs['LANGUAGE'],
          uri: baseUri.resolve(uri),
        ));
      } else if (line.startsWith('#EXT-X-STREAM-INF:')) {
        final attrs = _attributes(line.substring('#EXT-X-STREAM-INF:'.length));
        final uriLine = _uriLineAfter(lines, i);
        if (uriLine == null) continue;
        variants.add(HlsVariant(
          bandwidth: int.tryParse(attrs['BANDWIDTH'] ?? '') ?? 0,
          resolution: attrs['RESOLUTION'],
          name: attrs['NAME'],
          codecs: attrs['CODECS'],
          uri: baseUri.resolve(uriLine),
        ));
      }
    }
    return HlsMaster(variants: variants, audios: audios);
  }
}

/// A variant's URI: the next non-comment, non-empty line after its tag.
String? _uriLineAfter(List<String> lines, int tagIndex) {
  for (var j = tagIndex + 1; j < lines.length; j++) {
    if (lines[j].isEmpty || lines[j].startsWith('#')) continue;
    return lines[j];
  }
  return null;
}

/// The audio a download starts on: the app's one audio order
/// ([pickStartAudio]) -- the preferred language, the last hand pick
/// ([handPick]), English; Hindi first when no language was chosen -- else
/// whatever the master lists first.
HlsAudio? pickDefaultAudio(
  List<HlsAudio> audios, {
  String? preferredLanguage,
  AudioPick? handPick,
}) {
  if (audios.isEmpty) return null;
  final choices = [
    for (var i = 0; i < audios.length; i++)
      AudioChoice(
          id: '$i',
          label: audios[i].name,
          language: audioLanguageCode(audios[i].lang)),
  ];
  final want = pickStartAudio(choices,
      sessionPick: handPick,
      preferredLanguage: preferredLanguage,
      hindiFirst: hindiAudioFirst);
  return want == null ? audios.first : audios[int.parse(want.id)];
}

class HlsMedia {
  final List<Uri> segments;
  final List<double> durations;
  final int targetDuration;
  final bool hasEndList;
  const HlsMedia({
    required this.segments,
    required this.durations,
    required this.targetDuration,
    required this.hasEndList,
  });

  static HlsMedia parse(String text, Uri baseUri) {
    final segments = <Uri>[];
    final durations = <double>[];
    var targetDuration = 0;
    var hasEndList = false;
    double? pendingDuration;
    for (final raw in text.split('\n')) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#EXT-X-KEY:')) {
        throw UnsupportedPlaylist('encrypted playlist (EXT-X-KEY)');
      }
      if (line.startsWith('#EXT-X-MAP:')) {
        // fMP4 init segments never appear on this source today; storing them
        // needs dedicated handling, so refuse rather than corrupt.
        throw UnsupportedPlaylist('fMP4 playlist (EXT-X-MAP)');
      }
      if (line.startsWith('#EXT-X-TARGETDURATION:')) {
        targetDuration =
            int.tryParse(line.split(':').last.trim()) ?? targetDuration;
      } else if (line.startsWith('#EXTINF:')) {
        final v = line.substring('#EXTINF:'.length).split(',').first;
        pendingDuration = double.tryParse(v.trim());
      } else if (line == '#EXT-X-ENDLIST') {
        hasEndList = true;
      } else if (!line.startsWith('#')) {
        segments.add(baseUri.resolve(line));
        durations.add(pendingDuration ?? 0);
        pendingDuration = null;
      }
    }
    return HlsMedia(
      segments: segments,
      durations: durations,
      targetDuration: targetDuration,
      hasEndList: hasEndList,
    );
  }
}

/// Local master naming the chosen variant + audio. Attribute set matches what
/// the source publishes so ExoPlayer keeps its codec/bandwidth context.
String rewriteMaster(HlsVariant v, HlsAudio? a) {
  final b = StringBuffer('#EXTM3U\n#EXT-X-VERSION:3\n');
  if (a != null) {
    b.write('#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio"');
    if (a.lang != null) b.write(',LANGUAGE="${a.lang}"');
    b.write(',NAME="${a.name}",DEFAULT=YES,AUTOSELECT=YES,URI="audio.m3u8"\n');
  }
  b.write('#EXT-X-STREAM-INF:PROGRAM-ID=1,BANDWIDTH=${v.bandwidth}');
  if (v.resolution != null) b.write(',RESOLUTION=${v.resolution}');
  if (v.name != null) b.write(',NAME="${v.name}"');
  if (v.codecs != null) b.write(',CODECS="${v.codecs}"');
  if (a != null) b.write(',AUDIO="audio"');
  b.write('\nvideo.m3u8\n');
  return b.toString();
}

/// A `URI="..."` attribute with something in it. An empty one is a rendition
/// with no playlist of its own (its sound is in the variant) and stays empty.
final _uriAttribute = RegExp(r'(?<![A-Z-])URI="([^"]+)"');

/// [masterText] cut down to the one variant at [variantUri], for playing a
/// fixed quality of a master whose audio is in separate renditions. Such a
/// variant's own playlist is video only; this still names the audio group, so
/// the stream keeps its sound and its choice of languages.
///
/// Every other variant goes, with the trick-play streams that belong to them;
/// every other line stays as written. All URIs become absolute against
/// [baseUri], so the result plays from anywhere -- the native player hands it
/// to ExoPlayer inline.
///
/// Null when the master does not list [variantUri].
String? singleVariantMaster(String masterText, Uri baseUri, Uri variantUri) {
  final lines = masterText.split('\n').map((l) => l.trim()).toList();
  final out = StringBuffer();
  var kept = false;
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    // A bare line is a variant's URI; the kept one is written with its tag.
    if (line.isEmpty || !line.startsWith('#')) continue;
    if (line.startsWith('#EXT-X-I-FRAME-STREAM-INF:')) continue;
    if (line.startsWith('#EXT-X-STREAM-INF:')) {
      if (kept) continue;
      final uriLine = _uriLineAfter(lines, i);
      if (uriLine == null || baseUri.resolve(uriLine) != variantUri) continue;
      kept = true;
      out
        ..writeln(line)
        ..writeln(variantUri);
      continue;
    }
    out.writeln(line.replaceAllMapped(
        _uriAttribute, (m) => 'URI="${baseUri.resolve(m[1]!)}"'));
  }
  return kept ? out.toString() : null;
}

/// Local media playlist: same timing tags, URIs replaced with the local
/// `<prefix>_%05d.ts` names the downloader writes.
String rewriteMedia(HlsMedia m, String prefix) {
  final b = StringBuffer('#EXTM3U\n#EXT-X-VERSION:3\n');
  b.write('#EXT-X-TARGETDURATION:${m.targetDuration}\n');
  b.write('#EXT-X-MEDIA-SEQUENCE:0\n');
  for (var i = 0; i < m.segments.length; i++) {
    b.write('#EXTINF:${_formatDuration(m.durations[i])},\n');
    b.write('${segmentName(prefix, i)}\n');
  }
  b.write('#EXT-X-ENDLIST\n');
  return b.toString();
}

String segmentName(String prefix, int i) =>
    '${prefix}_${i.toString().padLeft(5, '0')}.ts';

/// Overall progress across both renditions, weighted by segment count.
double progressOf(int doneV, int totalV, int doneA, int totalA) {
  final total = totalV + totalA;
  if (total == 0) return 0;
  return (doneV + doneA) / total;
}

String _formatDuration(double d) {
  var s = d.toStringAsFixed(6);
  s = s.replaceAll(RegExp(r'0+$'), '');
  if (s.endsWith('.')) s = s.substring(0, s.length - 1);
  return s;
}

/// Splits an HLS attribute list, honouring quoted values that contain commas
/// (CODECS="avc1...,mp4a..." is the usual offender).
Map<String, String> _attributes(String text) {
  final out = <String, String>{};
  var i = 0;
  while (i < text.length) {
    final eq = text.indexOf('=', i);
    if (eq < 0) break;
    final key = text.substring(i, eq).trim();
    String value;
    var next = eq + 1;
    if (next < text.length && text[next] == '"') {
      final close = text.indexOf('"', next + 1);
      value = close < 0
          ? text.substring(next + 1)
          : text.substring(next + 1, close);
      next = close < 0 ? text.length : close + 1;
      if (next < text.length && text[next] == ',') next++;
    } else {
      var comma = text.indexOf(',', next);
      if (comma < 0) comma = text.length;
      value = text.substring(next, comma).trim();
      next = comma + 1;
    }
    if (key.isNotEmpty) out[key] = value;
    i = next;
  }
  return out;
}
