import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// Ad and tracker hosts the player webview refuses to load.
///
/// The top ANRs in Play vitals are all the main thread stalled inside
/// libwebviewchromium on 2–4GB phones (vivo Y-series, budget Oppo/realme):
/// the embed page's popup/ad JS starves the renderer process, and the
/// compositor blocks the UI thread waiting on it. Every request one of these
/// hosts never makes is renderer CPU and memory returned to the video.
///
/// Domains only — never bare words like "ads" or "pop", which would also
/// match segment CDNs and player scripts. Subdomains are covered by the
/// pattern in [buildPlayerContentBlockers]; a domain appearing in another
/// URL's path or query does not match.
const List<String> playerAdHosts = [
  // Pop/redirect networks the embed hosts actually run.
  'popads.net',
  'popcash.net',
  'propellerads.com',
  'propu.sh',
  'monetag.com',
  'adsterra.com',
  'effectiveratecpm.com',
  'highperformanceformat.com',
  'profitableratecpm.com',
  'exoclick.com',
  'exosrv.com',
  'exdynsrv.com',
  'hilltopads.net',
  'clickadu.com',
  'juicyads.com',
  'trafficstars.com',
  'tsyndicate.com',
  'adcash.com',
  'acscdn.com',
  'mgid.com',
  // Google ad/analytics stack: pure overhead inside a video embed.
  'doubleclick.net',
  'googlesyndication.com',
  'googletagservices.com',
  'google-analytics.com',
  'googletagmanager.com',
];

/// Content blockers for the player webview only — the blog/manga/post
/// webviews are unaffected.
///
/// Android applies each urlFilter with Pattern.matches(), a FULL match of
/// the whole URL (see ContentBlockerHandler in flutter_inappwebview_android),
/// so the pattern must consume the entire URL: scheme, optional subdomains,
/// one of the listed hosts, then end-of-string or a `/ : ? #` delimiter and
/// anything after it.
List<ContentBlocker> buildPlayerContentBlockers() {
  final hosts = playerAdHosts.map(RegExp.escape).join('|');
  return [
    ContentBlocker(
      trigger: ContentBlockerTrigger(
        urlFilter: 'https?://([^/]+\\.)?(?:$hosts)(?:[/:?#].*)?',
      ),
      action: ContentBlockerAction(type: ContentBlockerActionType.BLOCK),
    ),
  ];
}
