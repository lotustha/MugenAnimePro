import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/watch_party_service.dart';
import 'package:suraj_anime/app/model/server_config.dart';
import 'package:suraj_anime/app/model/watch_party.dart';
import 'package:suraj_anime/app/utils/adult_lock.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/utils/adult_titles.dart';
import 'package:suraj_anime/app/utils/watch_party_rules.dart';

/// Drives the home-screen watch-party strip and the View-all page: the live
/// party list (public and private, never invite codes), fetched on mount
/// and re-fetchable on demand (pull-to-refresh, or right after this viewer
/// creates a party).
class WatchPartyListController extends GetxController {
  /// The list fetch, normally [WatchPartyService.listParties]; injectable so
  /// the retry behaviour can be tested without a service (whose constructor
  /// needs the whole storage/auth stack registered).
  WatchPartyListController({Future<List<WatchParty>> Function()? fetch})
      : _fetch = fetch;
  final Future<List<WatchParty>> Function()? _fetch;

  // Lazy, not a field initializer: with the flag off, `enabled` is the only
  // thing this controller ever touches (see `onInit`/`refreshParties`
  // below), so a disabled-flag instance must not require WatchPartyService
  // to be registered at all -- an eager `Get.find` here would throw before
  // construction even finishes in that case (and makes the flag-off path
  // impossible to unit-test in isolation).
  WatchPartyService get _service => Get.find<WatchPartyService>();

  final RxList<WatchParty> parties = <WatchParty>[].obs;
  final RxBool loading = false.obs;

  /// Whether a fetch has ever finished, answered or failed. Until then the
  /// home section is absent; after it, a refresh ([loading] again) keeps the
  /// section on screen even with nothing live, so the rows below never jump.
  bool get loadedOnce => _loadedOnce;
  bool _loadedOnce = false;

  /// View-all page search text; matched against title, anime and host.
  final RxString query = ''.obs;

  /// The live rooms this viewer is shown at all: [parties] without the
  /// rooms on a title known to be 18+ while 18+ mode is off. Read in an Obx
  /// it follows the mode and the known set, so the rooms come and go with
  /// the switch.
  List<WatchParty> get openParties {
    AdultMode.loaded?.enabled.value;
    AdultTitles.loaded?.revision.value;
    return partiesOpenTo(parties,
        locked: (detailUrl) => adultTitleLocked(path: detailUrl));
  }

  /// What the home strip shows: public rooms only, most viewers first.
  List<WatchParty> get stripParties => publicParties(openParties);

  /// What the View-all page shows: every live room (private ones badged),
  /// most viewers first, narrowed by [query].
  List<WatchParty> get visibleParties =>
      filterParties(sortPartiesByViewers(openParties), query.value);

  /// Read fresh off the cached `serverConfig` on every access rather than
  /// frozen once at `onInit` — same source `AdsService` reads (see
  /// `ads_service.dart:60-65`), just not cached, so a debug session that
  /// flips `watchPartyEnabled` in GetStorage and re-enters the home tab sees
  /// the shelf appear/disappear without a full app restart.
  bool get enabled {
    final raw = GetStorage().read('serverConfig');
    if (raw == null) return false;
    final config = ServerConfig.fromJson(Map<String, dynamic>.from(raw));
    return config.watchPartyEnabled;
  }

  @override
  void onInit() {
    super.onInit();
    if (enabled) refreshParties();
  }

  /// Refreshes the party list. Best-effort: a failed fetch is logged and
  /// leaves whatever list was already there (empty on first load) — the
  /// home section degrades to its "no live parties" card ("Join with a
  /// code" / "Browse parties") rather than spamming
  /// an [AppNotice] on a screen the viewer didn't take an action on.
  Future<void> refreshParties() async {
    if (!enabled) return;
    loading.value = true;
    try {
      final list = await (_fetch?.call() ?? _service.listParties());
      parties.assignAll(list);
    } catch (e) {
      Get.log('[watch-party] list failed: $e');
      _retryFirstLoadOnce();
    } finally {
      // Before `loading` flips, so the rebuild it triggers already sees it.
      _loadedOnce = true;
      loading.value = false;
    }
  }

  /// How long the one first-load retry waits. Injectable for tests.
  Duration firstLoadRetryDelay = const Duration(seconds: 4);
  bool _retriedFirstLoad = false;

  /// A fresh sign-in races the backend's `/user` row creation: the very
  /// first list request can be rejected (401 "unknown account") before the
  /// row exists, which left the strip empty until the next pull-to-refresh
  /// (seen on the emulator pass, 2026-09-01). One delayed retry, only while
  /// nothing is on screen yet — never a poll loop.
  void _retryFirstLoadOnce() {
    if (_retriedFirstLoad || parties.isNotEmpty) return;
    _retriedFirstLoad = true;
    Future.delayed(firstLoadRetryDelay, () {
      if (!isClosed) refreshParties();
    });
  }
}
