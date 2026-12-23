/// The decisions behind downloading a Sub/Dub (anikoto) episode. Pure Dart --
/// no Flutter, no network, no disk -- so all of it is unit-tested
/// (test/anikoto_download_test.dart).
///
/// What the servers are (seen with curl and node from a PC, 2026-12-14;
/// findings in the feat/subdub-download commit message):
///
/// - `/watch/{ep}?type=softsub|dub` lists megaplay embeds, and every server
///   of one group carries the SAME direct stream in `sources[0].file`: a
///   master playlist on a Cloudflare host. The embed variants (`?s=tcdn`,
///   `?s=bcdn`, `/videojs/`) only matter to the web player. So a download
///   needs no embed at all, and NooN's megaplay page resolver is not needed:
///   the API has already done that work.
/// - The master lists 1080p/720p/"480p" with NO audio renditions: the sound
///   is muxed into the video segments. Sub and dub are two masters.
/// - Segments are absolute URLs on ONE host, with extensions that lie
///   (.ico .jpg .html ...) and a required `?mod=1`. The bodies are plain
///   MPEG-TS, no EXT-X-KEY.
/// - Master, playlists, segments and the direct subtitle host answer 403
///   without `Referer: https://megaplay.buzz/` -- which is exactly what the
///   API's `headers` say.
/// - No tokens: URLs are content-addressed and cached for a year. The run
///   still asks `/watch` again every time it starts, and once on a 403.
library;

import 'dart:io' show InternetAddress, InternetAddressType;

import 'package:suraj_anime/app/data/offline/fireplayer_client.dart';
import 'package:suraj_anime/app/data/offline/hls_playlists.dart';
import 'package:suraj_anime/app/model/episode_info.dart';

/// `DownloadManifest.source` of a Sub/Dub download. Empty is the Hindi
/// (fireplayer) path that existed first.
const anikotoManifestSource = 'anikoto';

// ------------------------------------------------------------------- urls

/// Whether the app may fetch [url] for a stream: https, on a host out on the
/// internet.
///
/// Every address past the API -- the master, its variants, the segments, the
/// subtitles -- is whatever an answer from the network says. So it is held to
/// what a stream host is: https, and not this phone (`localhost`, 127/8,
/// ::1), its network (10/8, 172.16/12, 192.168/16, 100.64/10, fc00::/7) or a
/// link-local address (169.254/16 -- where cloud metadata lives -- and
/// fe80::/10). A host name has to look like one (a dot, and a last label
/// with a letter in it), because the resolver behind the HTTP client also
/// takes `127.1` and `2130706433` as loopback. What a real name resolves to
/// is not checked: that would take a DNS lookup of our own.
///
/// Ported from NooN's `megaplayUrlAllowed`.
bool streamUrlAllowed(Uri url) {
  if (url.scheme != 'https') return false;
  final host = url.host.toLowerCase();
  if (host.isEmpty) return false;
  final ip = InternetAddress.tryParse(host);
  if (ip != null) return _publicAddress(ip);
  final labels = host.split('.');
  if (labels.length < 2 || labels.any((l) => l.isEmpty)) return false;
  return labels.last.contains(RegExp('[a-z]')) && host != 'localhost';
}

bool _publicAddress(InternetAddress ip) {
  final b = ip.rawAddress;
  if (ip.type == InternetAddressType.IPv4) return _publicV4(b);
  // ::ffff:a.b.c.d is the IPv4 address it carries.
  final mapped = b.sublist(0, 10).every((x) => x == 0) &&
      b[10] == 0xff &&
      b[11] == 0xff;
  if (mapped) return _publicV4(b.sublist(12));
  if (b.every((x) => x == 0)) return false; // ::
  if (ip.isLoopback || ip.isLinkLocal) return false;
  if ((b[0] & 0xfe) == 0xfc) return false; // fc00::/7
  return true;
}

bool _publicV4(List<int> b) {
  if (b[0] == 0 || b[0] == 10 || b[0] == 127) return false;
  if (b[0] == 169 && b[1] == 254) return false;
  if (b[0] == 172 && b[1] >= 16 && b[1] <= 31) return false;
  if (b[0] == 192 && b[1] == 168) return false;
  if (b[0] == 100 && b[1] >= 64 && b[1] <= 127) return false;
  return true;
}

Uri? _allowed(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null || !streamUrlAllowed(uri)) return null;
  return uri;
}

// ---------------------------------------------------------------- servers

/// [server]'s direct HLS master, or null when it has none the app may fetch.
Uri? anikotoHlsSource(Server server) {
  for (final s in server.sources) {
    if (s.type.toLowerCase() != 'hls') continue;
    final uri = _allowed(s.file);
    if (uri != null) return uri;
  }
  return null;
}

/// Whether a Sub/Dub server can be downloaded: it has a direct stream.
/// The watch page's Download tile asks this for the selected server.
bool anikotoServerDownloadable(Server server) =>
    anikotoHlsSource(server) != null;

/// The server of [info] to download from in the offline player's drawer:
/// the first with a direct stream in the group the viewer is already
/// downloading ([dub] or sub). Never the other group -- the drawer would
/// otherwise put a subbed episode in a dubbed run, and the ad is shown
/// before the sheet that would say so.
Server? anikotoDownloadServer(EpisodeInfo info, {required bool dub}) {
  for (final s in dub ? info.dubServers : info.subServers) {
    if (anikotoServerDownloadable(s)) return s;
  }
  return null;
}

/// The `/watch` type for a server group (`Server.type`).
String anikotoWatchType(String serverType) =>
    serverType == 'dub' ? 'dub' : 'softsub';

/// What the sheet and the Downloads row call a group's one audio track.
String anikotoAudioName(String serverType) =>
    serverType == 'dub' ? 'Dub' : 'Sub';

/// Every request of one stream is made with these: the server's Referer
/// (and Origin, when the API gives one) and a user agent. Nothing else the
/// API might put in `headers` is sent -- a Cookie or Host from the network
/// has no business on the CDN requests.
///
/// The CDN refuses any request without the Referer, so when the API ever
/// leaves it out, the embed's origin and a slash stands in: that is what it
/// has always been (`https://megaplay.buzz/`).
Map<String, String> anikotoMediaHeaders(Server server) {
  String? find(String name) {
    for (final e in server.headers.entries) {
      if (e.key.toLowerCase() == name && e.value.trim().isNotEmpty) {
        return e.value.trim();
      }
    }
    return null;
  }

  final out = <String, String>{};
  final referer = find('referer') ?? _embedOrigin(server.serverId);
  if (referer != null) out['Referer'] = referer;
  final origin = find('origin');
  if (origin != null) out['Origin'] = origin;
  out['User-Agent'] = find('user-agent') ?? fireplayerDesktopUa;
  return out;
}

String? _embedOrigin(String embedUrl) {
  final uri = Uri.tryParse(embedUrl);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
  return '${uri.origin}/';
}

/// The English track of a server's subtitles, or null.
///
/// Plain "English" over "English (Forced)" (signs only) and "English (SDH)";
/// a labelled one such as "English (HIDIVE English)" counts. The URL must be
/// one the app may fetch.
SubtitleTrack? englishSubtitle(List<SubtitleTrack> tracks) {
  bool english(SubtitleTrack t) {
    final l = t.lang.trim().toLowerCase();
    return l.startsWith('english') || l == 'en' || l == 'eng';
  }

  bool partial(SubtitleTrack t) {
    final l = t.lang.toLowerCase();
    return l.contains('forced') || l.contains('sdh');
  }

  final usable =
      tracks.where((t) => english(t) && _allowed(t.url) != null).toList();
  for (final t in usable) {
    if (!partial(t)) return t;
  }
  return usable.isEmpty ? null : usable.first;
}

/// The quality sheet's line for [server]: whether the download will carry
/// English subtitles. Only a Sub download keeps a subtitle file.
String? anikotoDownloadNote(Server server) =>
    server.type != 'dub' && englishSubtitle(server.subtitles) != null
        ? 'English subtitles included'
        : null;

/// One download's stream, as the API answered just now.
class AnikotoStream {
  final Uri master;
  final Map<String, String> headers;

  /// The English subtitle file to keep beside the video, for a Sub download.
  final Uri? subtitles;

  const AnikotoStream(
      {required this.master, required this.headers, this.subtitles});
}

/// The stream to download from a fresh `/watch` answer ([servers]): the
/// server the download was started from ([embedUrl]) when it is still
/// listed, else the first with a direct stream. (Every server of a group
/// carries the same master today, so the fallback is the same video.)
///
/// Throws [UnsupportedPlaylist] when there is none: the API answered, and
/// the episode is not there -- final, not a connection problem.
AnikotoStream anikotoStreamOf(List<Server> servers,
    {required String embedUrl, required bool wantSubtitles}) {
  Server? pick;
  for (final s in servers) {
    if (s.serverId == embedUrl && anikotoServerDownloadable(s)) {
      pick = s;
      break;
    }
  }
  pick ??= servers.where(anikotoServerDownloadable).firstOrNull;
  if (pick == null) {
    throw UnsupportedPlaylist('no direct stream for this episode');
  }
  final subtitle = wantSubtitles ? englishSubtitle(pick.subtitles) : null;
  return AnikotoStream(
    master: anikotoHlsSource(pick)!,
    headers: anikotoMediaHeaders(pick),
    subtitles: subtitle == null ? null : Uri.parse(subtitle.url.trim()),
  );
}

// --------------------------------------------------------------- qualities

final _heightInLabel = RegExp(r'^\s*(\d{3,4})p\s*$', caseSensitive: false);
final _resolution = RegExp(r'^\s*\d+\s*x\s*(\d+)\s*$', caseSensitive: false);

/// How a variant is named on a chip and on the Downloads row: its NAME
/// ("720p"), else the height in RESOLUTION, else its bitrate.
String variantLabel(HlsVariant v) {
  final name = v.name?.trim() ?? '';
  if (name.isNotEmpty) return name;
  final m = _resolution.firstMatch(v.resolution ?? '');
  if (m != null) return '${m.group(1)}p';
  return '${v.bandwidth ~/ 1000} kbps';
}

int? _height(HlsVariant v) {
  final named = _heightInLabel.firstMatch(variantLabel(v));
  if (named != null) return int.parse(named.group(1)!);
  final m = _resolution.firstMatch(v.resolution ?? '');
  return m == null ? null : int.parse(m.group(1)!);
}

/// The variant to download when [wanted] was picked on the sheet.
///
/// That rung when the master still lists it. Otherwise (the master changed
/// between the sheet and a later run) the tallest rung not above it -- never
/// a quiet trade up to a bigger file -- and with nothing under it, the
/// smallest. [variants] must not be empty.
HlsVariant pickVariantByLabel(List<HlsVariant> variants, String wanted) {
  for (final v in variants) {
    if (variantLabel(v) == wanted) return v;
  }
  int rank(HlsVariant v) => _height(v) ?? 0;
  final byHeight = [...variants]..sort((a, b) {
      final h = rank(a).compareTo(rank(b));
      return h != 0 ? h : a.bandwidth.compareTo(b.bandwidth);
    });
  final cap = _heightInLabel.firstMatch(wanted);
  if (cap != null) {
    final limit = int.parse(cap.group(1)!);
    final under = byHeight.where((v) => rank(v) > 0 && rank(v) <= limit);
    if (under.isNotEmpty) return under.last;
  }
  return byHeight.first;
}

// ---------------------------------------------------------------- segments

/// A segment answered 200 with something that is not video (a block page).
class NotVideoSegment implements Exception {
  final String detail;
  const NotVideoSegment(this.detail);
  @override
  String toString() => 'NotVideoSegment: $detail';
}

/// Where MPEG-TS starts in [bytes], or -1 when it does not look like TS.
///
/// A segment's name and content type say nothing here (`.png`, served as
/// `text/vnd.trolltech.linguist`), so the bytes are asked: a TS packet is
/// 188 bytes and starts with 0x47. Five in a row are wanted -- 0x47 is also
/// the letter G, and a page of text must not pass for video because it has a
/// G in the right two places. Fewer are accepted only from a body that is
/// nothing but whole packets from its first byte. More than 0 when the host
/// wraps the segment in an image header (megaplay's other CDN prefixes 252
/// bytes of PNG); the caller drops what comes before.
///
/// Ported from NooN's megaplay_download.dart.
int tsSyncOffset(List<int> bytes, {int searchLimit = 4096}) {
  const packet = 188;
  const sync = 0x47;
  const run = 5;
  final last = bytes.length - packet;
  for (var at = 0; at <= last && at <= searchLimit; at++) {
    var inSync = true;
    for (var n = 0; n < run && inSync; n++) {
      final i = at + n * packet;
      if (i >= bytes.length) {
        inSync = at == 0 && bytes.length % packet == 0;
        break;
      }
      inSync = bytes[i] == sync;
    }
    if (inSync) return at;
  }
  return -1;
}

/// Whether [text] is a WebVTT file -- the one subtitle format the offline
/// player reads. (A byte-order mark may come first.)
bool isWebVtt(String text) {
  var start = 0;
  if (text.isNotEmpty && text.codeUnitAt(0) == 0xFEFF) start = 1;
  return text.startsWith('WEBVTT', start);
}
