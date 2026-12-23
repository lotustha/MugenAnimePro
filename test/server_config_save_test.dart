import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/main.dart';

import 'support/storage_probe.dart';

/// The background refresh of `serverConfig` on every launch. The document
/// rarely changes; writing it back anyway was a flush of the whole default
/// box in the seconds when Home first paints.
void main() {
  late GetStorage box;
  late FlushProbe disk;

  Map<String, dynamic> config({String api = 'https://api.example.test'}) => {
        'hindiAnimeApi': api,
        'secureScreen': false,
        'watchPartyEnabled': true,
        'servers': [
          {'name': 'one', 'weight': 1},
          {'name': 'two', 'weight': 2},
        ],
        'limits': {'party': 20},
      };

  setUpAll(() async {
    useTempStorageDir('gs_server_config');
    await GetStorage.init();
    box = GetStorage();
  });

  setUp(() async {
    await emptyBox(box);
    disk = probeFlushes(box);
  });

  tearDown(() => stopProbing(box));

  test('a first launch stores the document', () async {
    await saveServerConfig(box, config());
    await disk.settled();
    expect(box.read('serverConfig'), config());
    expect(disk.flushes, 1);
  });

  test('the same document again is not written', () async {
    await saveServerConfig(box, config());
    await disk.settled();
    disk.flushes = 0;

    // A fresh map from Firestore with the same content, nested values too.
    await saveServerConfig(box, config());
    await disk.settled();
    expect(disk.flushes, 0);
    expect(box.read('serverConfig'), config());
  });

  test('the same document is recognised after a restart', () async {
    // What a cold start holds: the box file decoded.
    box.writeInMemory('serverConfig', jsonDecode(jsonEncode(config())));
    await saveServerConfig(box, config());
    await disk.settled();
    expect(disk.flushes, 0);
  });

  test('a changed field is written', () async {
    await saveServerConfig(box, config());
    await saveServerConfig(box, config(api: 'https://new.example.test'));
    await disk.settled();
    expect((box.read('serverConfig') as Map)['hindiAnimeApi'],
        'https://new.example.test');
  });

  test('a change deep inside the document is written', () async {
    await saveServerConfig(box, config());
    await disk.settled();
    disk.flushes = 0;

    final changed = config();
    (changed['servers'] as List)[1] = {'name': 'two', 'weight': 9};
    await saveServerConfig(box, changed);
    await disk.settled();
    expect(disk.flushes, 1);
    expect(((box.read('serverConfig') as Map)['servers'] as List)[1],
        {'name': 'two', 'weight': 9});
  });

  // Comparing is an optimisation; if it cannot be done the document is
  // stored, as it always was. (In memory only here: the box itself cannot
  // put a DateTime in its file.)
  test('a document that cannot be compared is stored', () async {
    final probe = probeFlushes(box, run: false);
    final odd = {...config(), 'updatedAt': DateTime.utc(2026, 12, 1)};
    await saveServerConfig(box, odd);
    await saveServerConfig(box, odd);
    await pumpEventQueue();
    expect(box.read('serverConfig'), same(odd));
    expect(probe.flushes, greaterThan(0));
  });
}
