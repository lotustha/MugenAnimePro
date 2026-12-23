/// How a rewarded or interstitial ad attempt ended, classified exactly as the
/// server does (backend-admin/ADBLOCK_API.md, section 1), so the app can route
/// the viewer without asking the server first.
library;

enum AdFailureClass { ok, blocked, noFill, other }

/// The Private DNS providers the server knows, by label.
const List<String> kKnownDnsProviders = [
  'adguard',
  'adguard_unfiltered',
  'nextdns',
  'controld',
  'mullvad',
  'ahadns',
  'rethinkdns',
  'blokada',
  'cloudflare',
  'google',
  'quad9',
  'opendns',
];

/// Providers whose default resolver filters ads.
const Set<String> _kBlockingDnsProviders = {
  'adguard',
  'nextdns',
  'controld',
  'mullvad',
  'ahadns',
  'rethinkdns',
  'blokada',
};

/// The same patterns as the server's `adb_dns_providers()`, in its order.
final List<(String, RegExp)> _providerPatterns = [
  ('adguard', RegExp(r'(^|\.)adguard(-dns)?\.(com|io)$|(^|\.)adguard-dns\.com$')),
  ('nextdns', RegExp(r'(^|\.)nextdns\.io$')),
  ('controld', RegExp(r'(^|\.)controld\.(com|net)$')),
  ('mullvad', RegExp(r'(^|\.)dns\.mullvad\.net$')),
  ('ahadns', RegExp(r'(^|\.)ahadns\.(net|com)$')),
  ('rethinkdns', RegExp(r'(^|\.)rethinkdns\.com$|(^|\.)bravedns\.com$')),
  ('blokada', RegExp(r'(^|\.)blokada\.org$')),
  (
    'cloudflare',
    RegExp(r'(^|\.)cloudflare-dns\.com$|^one\.one\.one\.one$|^1dot1dot1dot1\.')
  ),
  ('google', RegExp(r'^dns\.google$|(^|\.)dns\.google\.com$')),
  ('quad9', RegExp(r'(^|\.)quad9\.net$')),
  ('opendns', RegExp(r'(^|\.)opendns\.com$|(^|\.)umbrella\.com$')),
];

/// Reduces a Private DNS hostname to a provider label, on the device: one of
/// [kKnownDnsProviders], or `other`. Null when there is no host.
///
/// The hostname itself never leaves the phone: a NextDNS host carries the
/// person's own config id, and an unknown one can be a home server.
String? dnsProviderOf(String? host) {
  var h = (host ?? '').trim().toLowerCase();
  h = h.replaceFirst(RegExp(r'^[a-z]+://'), '');
  h = h.split('/').first;
  while (h.endsWith('.')) {
    h = h.substring(0, h.length - 1);
  }
  if (h.isEmpty) return null;
  for (final (name, re) in _providerPatterns) {
    if (re.hasMatch(h)) {
      if (name == 'adguard' && h.contains('unfiltered')) {
        return 'adguard_unfiltered';
      }
      return name;
    }
  }
  return 'other';
}

/// The provider's own public hostname, sent as `privateDnsHost` in place of
/// the one on the phone, so the server's mapping (which keys on hosts) still
/// lands on the right label. Null for `other`: nothing is sent.
String? publicDnsHostFor(String? provider) => switch (provider) {
      'adguard' => 'dns.adguard-dns.com',
      'adguard_unfiltered' => 'unfiltered.adguard-dns.com',
      'nextdns' => 'dns.nextdns.io',
      'controld' => 'freedns.controld.com',
      'mullvad' => 'adblock.dns.mullvad.net',
      'ahadns' => 'dns.ahadns.net',
      'rethinkdns' => 'sky.rethinkdns.com',
      'blokada' => 'dns.blokada.org',
      'cloudflare' => 'one.one.one.one',
      'google' => 'dns.google',
      'quad9' => 'dns.quad9.net',
      'opendns' => 'doh.opendns.com',
      _ => null,
    };

bool dnsProviderBlocksAds(String? provider) =>
    provider != null && _kBlockingDnsProviders.contains(provider);

final RegExp _dnsLikeMessage = RegExp(
  r'resolve host|unknownhost|name_not_resolved|err_name|no address associated|'
  r'nodename nor servname|dns|failed to connect|connection refused|'
  r'err_connection|err_blocked|net::err|ssl|timeout|timed out',
  caseSensitive: false,
);

/// The server's `adb_classify`, word for word.
///
/// [result] is `loaded | failed | shown | earned | show_failed`.
/// [networkType] is `wifi | cellular | ethernet | vpn | none | other`.
AdFailureClass classifyAdOutcome({
  required String result,
  int? errorCode,
  String? errorMessage,
  String? dnsProvider,
  String networkType = 'other',
  bool internetOk = true,
}) {
  if (result == 'loaded' || result == 'shown' || result == 'earned') {
    return AdFailureClass.ok;
  }
  if (dnsProviderBlocksAds(dnsProvider)) return AdFailureClass.blocked;
  if (errorCode == 3) return AdFailureClass.noFill;
  final online = internetOk && networkType != 'none';
  if (online && errorCode == 2) return AdFailureClass.blocked;
  if (online &&
      errorCode == 0 &&
      _dnsLikeMessage.hasMatch(errorMessage ?? '')) {
    return AdFailureClass.blocked;
  }
  return AdFailureClass.other;
}

/// Where a rewarded ad that could not be shown sends the viewer.
enum AdFailureRoute {
  /// "Ads are blocked": DNS advice, Open settings, the promo, VIP, Retry.
  blockedScreen,

  /// No fill: no DNS advice; the promo straight away, then VIP or Retry.
  houseFirst,

  /// Anything else: the old Retry / VIP choice. No promo.
  plain;

  bool get showsDnsAdvice => this == blockedScreen;
  bool get mayUseHouseAd => this != plain;
}

AdFailureRoute routeAdFailure(AdFailureClass? cls) => switch (cls) {
      AdFailureClass.blocked => AdFailureRoute.blockedScreen,
      AdFailureClass.noFill => AdFailureRoute.houseFirst,
      _ => AdFailureRoute.plain,
    };

/// The last failed ad load, as the AdMob SDK described it.
class AdLoadFailure {
  const AdLoadFailure({required this.code, this.domain = '', this.message = ''});
  final int code;
  final String domain;
  final String message;
}
