/// An [HttpClient] that reaches every host over one IP family.
///
/// A fireplayer `securedLink` is signed for the requester's IP, and the host
/// counts IPv4 and IPv6 as two requesters (measured 2026-12-03: a link asked
/// for over IPv4 answers 200 over IPv4 and 403 over IPv6, and the other way
/// round). On a phone with both, a plain client is free to pick either family
/// per connection, so the lookup and the media could disagree. This client
/// always takes IPv4 when the host has an IPv4 address, and only otherwise
/// (an IPv6-only network) whatever the resolver offers.
///
/// Only `dart:io`, so it can be used from any layer.
library;

import 'dart:io';

/// [InternetAddress.lookup], replaceable in tests.
typedef HostLookup = Future<List<InternetAddress>> Function(String host,
    {InternetAddressType type});

/// The one address [host] is reached at: its first IPv4 address, or with
/// none its first address of any family. An address literal is used as is.
///
/// Throws [SocketException] when [host] does not resolve at all.
Future<InternetAddress> pinnedAddress(String host,
    {HostLookup lookup = InternetAddress.lookup}) async {
  final literal = InternetAddress.tryParse(host);
  if (literal != null) return literal;
  try {
    final v4 = await lookup(host, type: InternetAddressType.IPv4);
    if (v4.isNotEmpty) return v4.first;
  } on SocketException {
    // No IPv4 address for this host, or none on this network.
  }
  final any = await lookup(host, type: InternetAddressType.any);
  if (any.isEmpty) throw SocketException('Failed host lookup: $host');
  return any.first;
}

/// Connects to [uri]'s host at its [pinnedAddress].
///
/// With a `connectionFactory` the [HttpClient] uses the socket it is handed
/// as it is, so for https the TLS session is made here: a plain socket to
/// the address, then [SecureSocket.secure] with the HOST NAME. That name is
/// what the handshake sends (SNI) and what the certificate is checked
/// against, exactly as when the client connects by name itself; no
/// `onBadCertificate` is given, so a certificate that does not match fails
/// the connection.
Future<ConnectionTask<Socket>> pinnedConnect(Uri uri,
    {HostLookup lookup = InternetAddress.lookup}) async {
  final address = await pinnedAddress(uri.host, lookup: lookup);
  final task = await Socket.startConnect(address, uri.port);
  if (!uri.isScheme('https')) return task;
  return ConnectionTask.fromSocket<Socket>(
    task.socket.then<Socket>(
        (socket) => SecureSocket.secure(socket, host: uri.host)),
    task.cancel,
  );
}

/// A client whose every connection goes through [pinnedConnect]. Never
/// through an HTTP proxy: the signed link is for this device's own address.
HttpClient newPinnedHttpClient({HostLookup lookup = InternetAddress.lookup}) =>
    HttpClient()
      ..findProxy = ((_) => 'DIRECT')
      ..connectionFactory =
          ((uri, proxyHost, proxyPort) => pinnedConnect(uri, lookup: lookup));
