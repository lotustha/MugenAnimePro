import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/offline/pinned_http_client.dart';

// Phone and PC, 2026-12-03: a fireplayer `securedLink` is signed for the
// requester's IP, and IPv4 and IPv6 count as two requesters (link asked for
// over IPv4: the playlist is 200 over IPv4 and 403 over IPv6, and the other
// way round). Every request for one stream has to leave over one family.

final _v4 = InternetAddress('93.184.216.34');
final _v6 = InternetAddress('2606:2800:220:1:248:1893:25c8:1946');

/// A resolver that knows [records] per family, and what it was asked.
class _Dns {
  _Dns(this.records);

  final Map<InternetAddressType, List<InternetAddress>> records;
  final asked = <(String, InternetAddressType)>[];

  /// When true a family with no record throws, as the platform resolver
  /// does; otherwise it answers with an empty list.
  var throwsWhenEmpty = true;

  Future<List<InternetAddress>> lookup(String host,
      {InternetAddressType type = InternetAddressType.any}) async {
    asked.add((host, type));
    final found = type == InternetAddressType.any
        ? [...?records[InternetAddressType.IPv6], ...?records[InternetAddressType.IPv4]]
        : records[type] ?? const <InternetAddress>[];
    if (found.isEmpty && throwsWhenEmpty) {
      throw SocketException('Failed host lookup: $host');
    }
    return found;
  }
}

void main() {
  group('pinnedAddresses', () {
    test('IPv4 when the host has both families', () async {
      final dns = _Dns({
        InternetAddressType.IPv4: [_v4],
        InternetAddressType.IPv6: [_v6],
      });
      expect(await pinnedAddresses('ravok.buzz', lookup: dns.lookup), [_v4]);
      expect(dns.asked, [('ravok.buzz', InternetAddressType.IPv4)]);
    });

    test('whatever there is when the IPv4 lookup fails', () async {
      final dns = _Dns({
        InternetAddressType.IPv6: [_v6],
      });
      expect(await pinnedAddresses('ravok.buzz', lookup: dns.lookup), [_v6]);
      expect(dns.asked, [
        ('ravok.buzz', InternetAddressType.IPv4),
        ('ravok.buzz', InternetAddressType.any),
      ]);
    });

    test('whatever there is when the IPv4 lookup comes back empty', () async {
      final dns = _Dns({
        InternetAddressType.IPv6: [_v6],
      })
        ..throwsWhenEmpty = false;
      expect(await pinnedAddresses('ravok.buzz', lookup: dns.lookup), [_v6]);
    });

    test('a host that does not resolve at all is a SocketException', () async {
      final dns = _Dns({});
      await expectLater(pinnedAddresses('nowhere.invalid', lookup: dns.lookup),
          throwsA(isA<SocketException>()));
      dns.throwsWhenEmpty = false;
      await expectLater(pinnedAddresses('nowhere.invalid', lookup: dns.lookup),
          throwsA(isA<SocketException>()));
    });

    test('an address is used as it is, without a lookup', () async {
      final dns = _Dns({});
      Future<String> of(String host) async =>
          (await pinnedAddresses(host, lookup: dns.lookup)).single.address;
      expect(await of('127.0.0.1'), '127.0.0.1');
      expect(await of('::1'), '::1');
      expect(dns.asked, isEmpty);
    });
  });

  group('pinnedConnect', () {
    final a = InternetAddress('10.0.0.1');
    final b = InternetAddress('10.0.0.2');
    late ServerSocket server;
    late List<String> tried;
    late List<String> dropped;

    setUp(() async {
      server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((s) => s.listen(null));
      tried = [];
      dropped = [];
    });
    tearDown(() => server.close());

    /// Opens to the local server, or per address never answers or fails.
    SocketOpener opener({Set<int> hang = const {}, Set<int> fail = const {}}) =>
        (uri, address) async {
          final n = tried.length;
          tried.add(address.address);
          if (fail.contains(n)) throw const SocketException('refused');
          final socket = hang.contains(n)
              ? Completer<Socket>().future
              : Socket.connect(InternetAddress.loopbackIPv4, server.port);
          return ConnectionTask.fromSocket<Socket>(
              socket, () => dropped.add(address.address));
        };

    Future<ConnectionTask<Socket>> connect(SocketOpener open,
            [List<InternetAddress>? to]) =>
        pinnedConnect(Uri.parse('https://cdn.example/x'),
            lookup: _Dns({InternetAddressType.IPv4: to ?? [a, b]}).lookup,
            open: open,
            stagger: const Duration(milliseconds: 40));

    test('one attempt when it is answered in time', () async {
      (await (await connect(opener())).socket).destroy();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(tried, ['10.0.0.1']);
      expect(dropped, isEmpty);
    });

    test('a lost attempt is overtaken by the next address', () async {
      (await (await connect(opener(hang: {0}))).socket).destroy();
      expect(tried, ['10.0.0.1', '10.0.0.2']);
      expect(dropped, ['10.0.0.1']);
    });

    test('with one address, it is tried again', () async {
      (await (await connect(opener(hang: {0, 1}), [a])).socket).destroy();
      expect(tried, ['10.0.0.1', '10.0.0.1', '10.0.0.1']);
    });

    test('a refused one is followed at once; all refused is an error',
        () async {
      (await (await connect(opener(fail: {0}))).socket).destroy();
      expect(tried, ['10.0.0.1', '10.0.0.2']);
      tried.clear();
      await expectLater((await connect(opener(fail: {0, 1, 2}))).socket,
          throwsA(isA<SocketException>()));
      expect(tried, hasLength(3));
    });

    test('cancelled: every attempt is dropped and none is added', () async {
      final task = await connect(opener(hang: {0, 1, 2}));
      final ended = expectLater(task.socket, throwsA(isA<SocketException>()));
      await Future<void>.delayed(const Duration(milliseconds: 60));
      task.cancel();
      await ended;
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(tried, hasLength(2));
      expect(dropped, hasLength(2));
    });
  });

  group('newPinnedHttpClient', () {
    late HttpServer server;
    late List<String> hosts;

    setUp(() async {
      hosts = [];
      // IPv4 loopback only: nothing answers on ::1 for this port.
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        hosts.add(request.headers.value(HttpHeaders.hostHeader) ?? '');
        request.response.write('ok');
        await request.response.close();
      });
    });

    tearDown(() => server.close(force: true));

    test('connects to the address the IPv4 lookup gave, under the host name',
        () async {
      final dns = _Dns({
        InternetAddressType.IPv4: [InternetAddress.loopbackIPv4],
        InternetAddressType.IPv6: [InternetAddress.loopbackIPv6],
      });
      final client = newPinnedHttpClient(lookup: dns.lookup);
      addTearDown(() => client.close(force: true));

      final request = await client
          .getUrl(Uri.parse('http://stream.invalid:${server.port}/x'));
      final response = await request.close();
      final body = await utf8.decodeStream(response);

      expect(response.statusCode, 200);
      expect(body, 'ok');
      expect(hosts, ['stream.invalid:${server.port}']);
      expect(dns.asked, [('stream.invalid', InternetAddressType.IPv4)]);
    });

    test('a host that cannot be resolved fails the request', () async {
      final client = newPinnedHttpClient(lookup: _Dns({}).lookup);
      addTearDown(() => client.close(force: true));
      await expectLater(
          client
              .getUrl(Uri.parse('http://nowhere.invalid:${server.port}/'))
              .then((r) => r.close()),
          throwsA(isA<SocketException>()));
      expect(hosts, isEmpty);
    });
  });
}
