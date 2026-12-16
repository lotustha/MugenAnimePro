import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/controllers/ads_service.dart';
import 'package:suraj_anime/app/model/watch_party.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/party_passes.dart';
import 'package:suraj_anime/app/utils/rewarded_ad_runner.dart';
import 'package:suraj_anime/app/utils/watch_party_rules.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';

/// The ad plumbing the gate needs, so tests can drive it without AdMob.
abstract class PartyJoinAds {
  bool get adsEnabled;

  /// "Watch a short video or go VIP" — the same choice sheet the episode
  /// unlock uses, with party copy.
  Future<UnlockChoice> choose(WatchParty party);

  /// Runs the rewarded ad. `true` earned, `false` declined/closed early,
  /// `null` no ad could be fetched.
  Future<bool?> rewarded();

  /// The "could not load an ad" sheet. Part of the plumbing so a stricter
  /// gate could loop on it; today's gate grants on `null` instead (see
  /// [passPartyJoinGate]) and never shows it.
  Future<UnlockChoice> unavailable(WatchParty party);

  Future<void> goVip();
}

class _LiveAds implements PartyJoinAds {
  AdsService get _ads => Get.find<AdsService>();

  @override
  bool get adsEnabled => _ads.adsEnabled;

  @override
  Future<UnlockChoice> choose(WatchParty p) => _ads.showUnlockChoice(
        title: 'Join this watch party',
        message: 'Watch a short video to join, or go VIP to join every party '
            'with no ads.',
        posterUrl: p.posterUrl,
        animeTitle: p.animeTitle,
        episodeLabel: partyEpisodeLabel(p),
      );

  /// Shows the shared loading dialog around the ad so the screen is never a
  /// dead spot while AdMob polls for inventory. Backing out of that dialog is
  /// a decline (`false`), never `null`: only "no ad could be fetched" earns the
  /// gate's leniency.
  @override
  Future<bool?> rewarded() async {
    final outcome = await runRewardedAdWithLoading(
      show: () => _ads.showRewardedAd(optIn: false),
      loadingText: 'Loading ad to join the party...',
    );
    switch (outcome) {
      case RewardedAdOutcome.earned:
        return true;
      case RewardedAdOutcome.unavailable:
        return null;
      case RewardedAdOutcome.cancelled:
        AppNotice.show(
          title: 'No reward earned',
          message: 'You cancelled before the video finished, so you have not '
              'joined the party. Watch the full video to join.',
          icon: Icons.groups_rounded,
        );
        return false;
      case RewardedAdOutcome.skipped:
        AppNotice.show(
          title: 'No reward earned',
          message: 'The video was closed early, so you have not joined the '
              'party. Watch it all the way through to join.',
          icon: Icons.groups_rounded,
        );
        return false;
    }
  }

  @override
  Future<UnlockChoice> unavailable(WatchParty p) => _ads.showAdUnavailable(
        posterUrl: p.posterUrl,
        animeTitle: p.animeTitle,
        episodeLabel: partyEpisodeLabel(p),
      );

  @override
  Future<void> goVip() async {
    await Get.toNamed(Routes.VIP_PAGE);
  }
}

/// Runs before any join. Returns true when the viewer may join: ads are off
/// (VIP / global switch), they already hold this party's pass, or they just
/// earned it.
///
/// A `null` reward (no ad could be fetched) is granted: a party is a live,
/// social moment and making someone fight an ad blocker to reach their
/// friends costs more than the impression is worth. This is looser than the
/// episode unlock on purpose. Never throws.
///
/// Re-entrant per party: a second call while one is already running (a viewer
/// tapping the party strip again during the choice sheet or the ad load) joins
/// the first run's future instead of stacking a second sheet and a second
/// concurrent ad load.
Future<bool> passPartyJoinGate(WatchParty party, {PartyJoinAds? ads}) {
  final running = _inFlight[party.id];
  if (running != null) return running;
  final run = _runPartyJoinGate(party, ads ?? _LiveAds());
  _inFlight[party.id] = run;
  return run.whenComplete(() => _inFlight.remove(party.id));
}

/// Gate runs currently awaiting a sheet or an ad, by party id.
final Map<int, Future<bool>> _inFlight = {};

Future<bool> _runPartyJoinGate(WatchParty party, PartyJoinAds a) async {
  if (!a.adsEnabled) return true;
  if (PartyPasses.has(party.id)) return true;

  final choice = await a.choose(party);
  switch (choice) {
    case UnlockChoice.dismissed:
      return false;

    case UnlockChoice.goVip:
      await a.goVip();
      // A verified purchase re-pulls /user, which flips adsEnabled. If they
      // bought, let them straight in; VIP needs no pass, so none is recorded.
      return !a.adsEnabled;

    case UnlockChoice.promoEarned:
      PartyPasses.grant(party.id);
      return true;

    case UnlockChoice.watchAd:
    case UnlockChoice.retry:
      final reward = await a.rewarded();
      if (reward == true || reward == null) {
        PartyPasses.grant(party.id);
        return true;
      }
      return false;
  }
}
