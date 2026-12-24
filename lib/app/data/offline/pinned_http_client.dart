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

import 'dart:async';
import 'dart:io';

/// [InternetAddress.lookup], replaceable in tests.
typedef HostLookup = Future<List<InternetAddress>> Function(String host,
    {InternetAddressType type});

/// The addresses [host] is reached at, best first: its IPv4 addresses, or
/// with none its first address of any family. An address literal is used as
/// is.
///
/// Throws [SocketException] when [host] does not resolve at all.
Future<List<InternetAddress>> pinnedAddresses(String host,
    {HostLookup lookup = InternetAddress.lookup}) async {
  final literal = InternetAddress.tryParse(host);
  if (literal != null) return [literal];
  try {
    final v4 = await lookup(host, type: InternetAddressType.IPv4);
    if (v4.isNotEmpty) return v4;
  } on SocketException {
    // No IPv4 address for this host, or none on this network.
  }
  final any = await lookup(host, type: InternetAddressType.any);
  if (any.isEmpty) throw SocketException('Failed host lookup: $host');
  // One only: a second could be of the other family.
  return [any.first];
}

/// Opens one connection, ready to use: for https, TLS included.
typedef SocketOpener = Future<ConnectionTask<Socket>> Function(
    Uri uri, InternetAddress address);

Future<ConnectionTask<Socket>> _open(Uri uri, InternetAddress address) async {
  final task = await Socket.startConnect(address, uri.port);
  if (!uri.isScheme('https')) return task;
  return ConnectionTask.fromSocket<Socket>(
    task.socket.then<Socket>(
        (socket) => SecureSocket.secure(socket, host: uri.host)),
    task.cancel,
  );
}

/// How long one attempt to connect has to itself before another is made
/// beside it, and how many are made in all.
const kConnectStagger = Duration(seconds: 2);
const _kConnectAttempts = 3;

/// Connects to [uri]'s host at one of its [pinnedAddresses].
///
/// A connection attempt that gets lost says nothing until it times out, and
/// the video stands still meanwhile (measured 2026-12-24: 1 of 236 requests
/// of a stream hung for the whole 8 s, the others took 0.15). So an attempt
/// not through within [stagger] gets company: the next address, or the same
/// one again, up to three in all. The first through is used, the others are
/// dropped. One that fails outright is followed by the next at once.
///
/// With a `connectionFactory` the [HttpClient] uses the socket it is handed
/// as it is, so for https the TLS session is made here: a plain socket to
/// the address, then [SecureSocket.secure] with the HOST NAME. That name is
/// what the handshake sends (SNI) and what the certificate is checked
/// against, exactly as when the client connects by name itself; no
/// `onBadCertificate` is given, so a certificate that does not match fails
/// the connection.
Future<ConnectionTask<Socket>> pinnedConnect(Uri uri,
    {HostLookup lookup = InternetAddress.lookup,
    SocketOpener open = _open,
    Duration stagger = kConnectStagger}) async {
  final addresses = await pinnedAddresses(uri.host, lookup: lookup);
  final won = Completer<Socket>();
  final tasks = <ConnectionTask<Socket>>[];
  Timer? next;
  var started = 0;
  var running = 0;

  void attempt() {
    next?.cancel();
    if (won.isCompleted || started >= _kConnectAttempts) return;
    final address = addresses[started % addresses.length];
    started++;
    running++;
    if (started < _kConnectAttempts) next = Timer(stagger, attempt);
    ConnectionTask<Socket>? mine;
    Future.sync(() => open(uri, address)).then((task) {
      mine = task;
      tasks.add(task);
      // Decided while this one was being set up.
      if (won.isCompleted) task.cancel();
      return task.socket;
    }).then((socket) {
      running--;
      if (won.isCompleted) {
        socket.destroy();
        return;
      }
      next?.cancel();
      won.complete(socket);
      for (final other in tasks) {
        if (!identical(other, mine)) other.cancel();
      }
    }, onError: (Object e, StackTrace s) {
      running--;
      if (won.isCompleted) return;
      if (started < _kConnectAttempts) {
        attempt();
      } else if (running == 0) {
        won.completeError(e, s);
      }
    });
  }

  attempt();
  return ConnectionTask.fromSocket<Socket>(won.future, () {
    next?.cancel();
    if (!won.isCompleted) {
      won.completeError(
          SocketException('Connection attempt cancelled, host: ${uri.host}'));
    }
    for (final task in tasks) {
      task.cancel();
    }
  });
}

/// A client whose every connection goes through [pinnedConnect]. Never
/// through an HTTP proxy: the signed link is for this device's own address.
HttpClient newPinnedHttpClient({HostLookup lookup = InternetAddress.lookup}) =>
    HttpClient()
      ..findProxy = ((_) => 'DIRECT')
      ..connectionFactory =
          ((uri, proxyHost, proxyPort) => pinnedConnect(uri, lookup: lookup));
