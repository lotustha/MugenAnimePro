import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/notification_service_provider.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/utils/server_choice.dart';

import 'support/storage_probe.dart';

class _Notifications extends GetxController implements NotificationService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Where the two server picks of a title are kept, and that what an
/// installed build wrote is still read, and what this one writes is still
/// readable by it.
///
/// A build before this one kept one pick per title, the whole Server as JSON
/// under "<title>SelectedServerLabel", and wrote nothing else. That key keeps
/// its meaning and its format. The pick made on an episode with no Hindi goes
/// under a key of its own, and a marker says the first key was written by a
/// build that tells the two apart.
void main() {
  late GetStorage box;
  late LocalStorageService storage;

  final title = SmallAnimeDetail(
    title: 'Some Show',
    imageUrl: '',
    detailUrl: '/series/some-show/',
    subCount: 12,
    source: 'hindi',
  );
  const pickKey = 'Some ShowSelectedServerLabel';
  const stopgapKey = 'Some ShowSelectedServerNoHindi';
  const filedKey = 'Some ShowSelectedServerFiled';

  final hindi = Server(
      id: 'Server 2',
      serverId: 'https://abyssplayer.com/?v=K8R6OOjS7',
      label: 'Server 2 Hindi',
      type: 'iframe');
  final megaplayDub = Server(
      id: 'Server 2',
      serverId: 'https://megaplay.buzz/stream/s-2/141568/dub',
      label: 'Server 2 English (Dub)',
      type: 'iframe');

  setUpAll(() async {
    useTempStorageDir('gs_saved_server');
    await GetStorage.init();
    box = GetStorage();
  });

  setUp(() async {
    await emptyBox(box);
    Get.reset();
    Get.put<NotificationService>(_Notifications());
    storage = LocalStorageService();
  });

  tearDown(Get.reset);

  test('nothing saved: no pick, no stopgap, not filed', () {
    expect(storage.getSelectedServer(title), isNull);
    expect(storage.getStopgapServer(title), isNull);
    expect(storage.selectedServerIsFiled(title), isFalse);
  });

  test('an ordinary pick is written as it always was, and marked', () {
    storage.setSelectedServer(title, hindi);

    // The row an installed build reads: the whole Server as a JSON string.
    expect(box.read(pickKey), jsonEncode(hindi.toJson()));
    expect(storage.getSelectedServer(title)?.label, 'Server 2 Hindi');
    expect(storage.selectedServerIsFiled(title), isTrue);
    expect(storage.getStopgapServer(title), isNull);
  });

  test('a stopgap goes under its own key and leaves the pick alone', () {
    storage.setSelectedServer(title, hindi);

    storage.setStopgapServer(title, megaplayDub);

    expect(box.read(pickKey), jsonEncode(hindi.toJson()));
    expect(box.read(stopgapKey), jsonEncode(megaplayDub.toJson()));
    expect(storage.getSelectedServer(title)?.label, 'Server 2 Hindi');
    expect(storage.getStopgapServer(title)?.label, 'Server 2 English (Dub)');
  });

  test('a stopgap alone does not mark the pick as filed', () {
    // An old build's megaplay pick is still under the first key. A stopgap
    // tapped on this build must not make it read as an ordinary pick.
    box.write(pickKey, jsonEncode(megaplayDub.toJson()));

    storage.setStopgapServer(title, megaplayDub);

    expect(storage.selectedServerIsFiled(title), isFalse);
  });

  test('a row an installed build wrote is read, and is not filed', () {
    box.write(pickKey, jsonEncode(megaplayDub.toJson()));

    final saved = storage.getSelectedServer(title);
    expect(saved?.label, 'Server 2 English (Dub)');
    expect(saved?.serverId, megaplayDub.serverId);
    expect(storage.selectedServerIsFiled(title), isFalse);
    expect(box.read(filedKey), isNull, reason: 'reading writes nothing');
    expect(box.read(stopgapKey), isNull, reason: 'reading writes nothing');
  });

  test('read together: that old megaplay row is a stopgap, not the pick',
      () {
    box.write(pickKey, jsonEncode(megaplayDub.toJson()));
    final withHindi = EpisodeInfo(status: true, subServers: [], dubServers: [
      hindi,
      Server(
          id: 'Server 3',
          serverId: 'https://abyssplayer.com/?v=abc',
          label: 'Server 3 English',
          type: 'iframe'),
    ], rawServers: []);

    final opened = chooseServer(
      withHindi,
      storage.getSelectedServer(title),
      stopgap: storage.getStopgapServer(title),
      savedIsFiled: storage.selectedServerIsFiled(title),
      hindiCatalogue: true,
    );

    expect(opened?.label, 'Server 2 Hindi');
  });

  test('picks are kept per title', () {
    final other = SmallAnimeDetail(
      title: 'Other Show',
      imageUrl: '',
      detailUrl: '/series/other-show/',
      subCount: 1,
      source: 'hindi',
    );
    storage.setSelectedServer(title, hindi);
    storage.setStopgapServer(title, megaplayDub);

    expect(storage.getSelectedServer(other), isNull);
    expect(storage.getStopgapServer(other), isNull);
    expect(storage.selectedServerIsFiled(other), isFalse);
  });
}
