import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:share_plus/share_plus.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/data/watch_party_service.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/model/watch_party.dart';
import 'package:suraj_anime/app/modules/watch-party/controllers/watch_party_list_controller.dart';
import 'package:suraj_anime/app/modules/watch-party/views/watch_party_navigation.dart';
import 'package:suraj_anime/app/utils/app_identity.dart';
import 'package:suraj_anime/app/utils/watch_party_rules.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

// The accent here is only the ring around the picked episode.
const _accent = KiroTokens.primary;
const _surface = KiroTokens.surfaceContainer;

/// A just-created party opens on the watch page as its host: the creator
/// owns the room, so the members-only party page (and its join gate) is not
/// for them.
void _openAsHost(WatchParty party) => openWatchParty(party, asHost: true);

/// The text shared to invite someone to a private party: what is playing and
/// the code that lets them in.
String partyInviteText({required String animeTitle, required String code}) =>
    'Join my watch party for $animeTitle on $kAppName — code $code';

/// One "what to party on" option in the episode picker: an anime the viewer
/// has watched, paired with the last episode they actually played on it.
class _RecentEpisodePick {
  final SmallAnimeDetail anime;
  final Episode episode;
  const _RecentEpisodePick({required this.anime, required this.episode});
}

/// Builds the picker's options from watch history.
///
/// `myWatchedHistoryList` is already most-recent-anime-first
/// (`updateMyWatchedHistoryList` inserts at index 0 on every episode start),
/// and `getThisAnimeWatchedEpisodeList`'s own [0] is the most recently
/// *played* episode for that title (`setWatchedEpisode` inserts at index 0
/// too) — so pairing the two, per anime, is exactly "what was I just
/// watching" without any new storage.
List<_RecentEpisodePick> _recentEpisodePicks(LocalStorageService storage) {
  final picks = <_RecentEpisodePick>[];
  for (final anime in storage.myWatchedHistoryList.take(20)) {
    final episodes = storage.getThisAnimeWatchedEpisodeList(anime);
    if (episodes.isNotEmpty) {
      picks.add(_RecentEpisodePick(anime: anime, episode: episodes.first));
    }
  }
  return picks;
}

/// Bottom sheet to start a watch party.
///
/// Always opened from the home shelf today, so there is no episode already
/// in hand — the picker below is built from watch history. Nothing here
/// assumes home is the only caller; a future entry point that already knows
/// the episode (starting a party from the watch page itself) can extend this
/// with a preset instead of showing the picker.
class CreatePartySheet extends StatefulWidget {
  const CreatePartySheet(
      {super.key, this.presetAnime, this.presetEpisode, this.onCreated});

  /// When set (with [presetEpisode]), the sheet is locked to that episode:
  /// no history picker — the watch page opens it for what's on screen.
  final SmallAnimeDetail? presetAnime;
  final Episode? presetEpisode;

  /// Where the created party goes. Defaults to [openWatchParty] as host
  /// (navigate to the watch page); the watch page passes `attachParty`
  /// instead so the room mounts in place, without reloading the episode.
  final void Function(WatchParty party)? onCreated;

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const CreatePartySheet(),
    );
  }

  /// The watch page's entry point: party for [episode] of [anime], handed
  /// back through [onCreated] instead of navigation.
  static Future<void> showForEpisode(
    BuildContext context, {
    required SmallAnimeDetail anime,
    required Episode episode,
    required void Function(WatchParty party) onCreated,
  }) {
    return showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => CreatePartySheet(
        presetAnime: anime,
        presetEpisode: episode,
        onCreated: onCreated,
      ),
    );
  }

  @override
  State<CreatePartySheet> createState() => _CreatePartySheetState();
}

class _CreatePartySheetState extends State<CreatePartySheet> {
  final _nameController = TextEditingController();
  final _service = Get.find<WatchPartyService>();

  List<_RecentEpisodePick> _recents = const [];
  _RecentEpisodePick? _selected;
  bool _isPrivate = false;
  bool _creating = false;
  WatchParty? _created;

  @override
  void initState() {
    super.initState();
    final anime = widget.presetAnime;
    final episode = widget.presetEpisode;
    if (anime != null && episode != null) {
      // Locked to the episode on screen: the picker renders this single
      // pre-selected card and nothing else.
      _recents = [_RecentEpisodePick(anime: anime, episode: episode)];
      _select(_recents.first);
      return;
    }
    if (Get.isRegistered<LocalStorageService>()) {
      _recents = _recentEpisodePicks(Get.find<LocalStorageService>());
      if (_recents.isNotEmpty) _select(_recents.first);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _select(_RecentEpisodePick pick) {
    setState(() {
      _selected = pick;
      _nameController.text = 'Watching ${pick.anime.title}';
    });
  }

  Future<void> _create() async {
    final pick = _selected;
    if (pick == null || _creating) return;
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      AppNotice.show(
        title: 'Watch party',
        message: 'Give your party a name.',
        icon: Icons.edit_outlined,
      );
      return;
    }

    setState(() => _creating = true);
    try {
      final party = await _service.createParty(
        title: name,
        animeTitle: pick.anime.title,
        detailUrl: pick.anime.detailUrl,
        episodePath: (pick.episode.episodeLink ?? '').toSiteRelativePath(),
        posterUrl: pick.anime.imageUrl,
        isPrivate: _isPrivate,
      );
      if (!mounted) return;
      // Best-effort: the new party should show up on the shelf right away
      // rather than waiting for its own next refresh cycle.
      if (Get.isRegistered<WatchPartyListController>()) {
        unawaited(Get.find<WatchPartyListController>().refreshParties());
      }
      if (party.isPrivate) {
        setState(() {
          _creating = false;
          _created = party;
        });
      } else {
        Navigator.pop(context);
        (widget.onCreated ?? _openAsHost)(party);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _creating = false);
      AppNotice.show(
        title: 'Could not start party',
        message: e is WatchPartyException
            ? friendlyPartyErrorMessage(e.message)
            : 'Something went wrong. Try again.',
        icon: Icons.error_outline_rounded,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final created = _created;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: Container(
          decoration: const BoxDecoration(
            color: _surface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
          ),
          child: created != null
              ? _SuccessView(party: created, onCreated: widget.onCreated)
              : _buildForm(context),
        ),
      ),
    );
  }

  Widget _buildForm(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: KiroTokens.outline,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const Text('Start a watch party',
              style: TextStyle(
                  fontFamily: KiroTokens.displayFont,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: KiroTokens.onSurface)),
          const SizedBox(height: 16),
          if (_recents.isEmpty) ...[
            const Text(
              "Watch an episode first — a party needs one to watch together.",
              style: kKiroDialogBody,
            ),
          ] else ...[
            const Text('Episode',
                style: TextStyle(
                    fontFamily: KiroTokens.bodyFont,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: KiroTokens.onSurfaceVariant)),
            const SizedBox(height: 8),
            _episodePicker(),
          ],
          const SizedBox(height: 18),
          const Text('Party name',
              style: TextStyle(
                  fontFamily: KiroTokens.bodyFont,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: KiroTokens.onSurfaceVariant)),
          const SizedBox(height: 8),
          TextField(
            controller: _nameController,
            maxLength: 80,
            style: const TextStyle(color: KiroTokens.onSurface),
            decoration: InputDecoration(
              filled: true,
              fillColor: KiroTokens.surfaceContainerHigh,
              counterStyle: const TextStyle(color: KiroTokens.outline),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide.none,
              ),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            ),
          ),
          const SizedBox(height: 12),
          const Text('Who can join',
              style: TextStyle(
                  fontFamily: KiroTokens.bodyFont,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: KiroTokens.onSurfaceVariant)),
          const SizedBox(height: 8),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(
                value: false,
                label: Text('Public'),
                icon: Icon(Icons.public_rounded, size: 16),
              ),
              ButtonSegment(
                value: true,
                label: Text('Private'),
                icon: Icon(Icons.lock_outline_rounded, size: 16),
              ),
            ],
            selected: {_isPrivate},
            onSelectionChanged: (s) => setState(() => _isPrivate = s.first),
            // The picked side is the off-white pill, as every selected pill is.
            style: SegmentedButton.styleFrom(
              backgroundColor: KiroTokens.surfaceContainerHigh,
              selectedBackgroundColor: KiroTokens.primaryContainer,
              selectedForegroundColor: KiroTokens.onPrimaryContainer,
              foregroundColor: KiroTokens.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _isPrivate
                ? 'Only people with the invite code can join.'
                : 'Listed on the home shelf for anyone to join.',
            style: const TextStyle(
                fontFamily: KiroTokens.bodyFont,
                fontSize: 11,
                fontWeight: FontWeight.w400,
                color: KiroTokens.outline),
          ),
          const SizedBox(height: 22),
          KiroPrimaryButton(
            label: 'Create party',
            onPressed: _selected == null ? null : _create,
            loading: _creating,
          ),
        ],
      ),
    );
  }

  Widget _episodePicker() {
    return SizedBox(
      height: 78,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _recents.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final pick = _recents[i];
          final selected = identical(pick, _selected);
          return GestureDetector(
            onTap: () => _select(pick),
            child: Container(
              width: 130,
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: KiroTokens.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                    color: selected ? _accent : KiroTokens.outlineVariant,
                    width: selected ? 1.6 : 1),
              ),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: CachedNetworkImage(
                      imageUrl: pick.anime.imageUrl,
                      width: 34,
                      height: 48,
                      fit: BoxFit.cover,
                      memCacheWidth: 100,
                      errorWidget: (_, __, ___) => Container(
                          width: 34,
                          height: 48,
                          color: KiroTokens.surfaceContainer),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(pick.anime.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontFamily: KiroTokens.bodyFont,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: KiroTokens.onSurface)),
                        const SizedBox(height: 2),
                        Text('Ep ${pick.episode.order ?? ''}',
                            style: const TextStyle(
                                fontFamily: KiroTokens.bodyFont,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w400,
                                color: KiroTokens.onSurfaceVariant)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Shown in place of the form once a private party is created — the invite
/// code, copyable and shareable, before this viewer enters their own party.
class _SuccessView extends StatelessWidget {
  final WatchParty party;
  final void Function(WatchParty party)? onCreated;
  const _SuccessView({required this.party, this.onCreated});

  @override
  Widget build(BuildContext context) {
    final code = party.inviteCode ?? '';
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: const BoxDecoration(
                color: KiroTokens.surfaceContainerHigh, shape: BoxShape.circle),
            child: const Icon(Icons.check_rounded,
                color: KiroTokens.onSurface, size: 30),
          ),
          const SizedBox(height: 14),
          const Text('Party created',
              style: TextStyle(
                  fontFamily: KiroTokens.displayFont,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: KiroTokens.onSurface)),
          const SizedBox(height: 6),
          const Text('Share this code so people can join',
              style: TextStyle(
                  fontFamily: KiroTokens.bodyFont,
                  fontSize: 12,
                  fontWeight: FontWeight.w400,
                  color: KiroTokens.onSurfaceVariant),
              textAlign: TextAlign.center),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 14),
            width: double.infinity,
            decoration: BoxDecoration(
              color: KiroTokens.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: KiroTokens.outlineVariant),
            ),
            child: Text(
              code,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontFamily: KiroTokens.displayFont,
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 6,
                  color: KiroTokens.onSurface),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: code));
                    AppNotice.show(
                      title: 'Copied',
                      message: 'Invite code copied to clipboard.',
                      icon: Icons.copy_rounded,
                    );
                  },
                  icon: const Icon(Icons.copy_rounded,
                      size: 16, color: KiroTokens.onSurface),
                  label: const Text('Copy',
                      style: TextStyle(color: KiroTokens.onSurface)),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: KiroTokens.outlineVariant),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    SharePlus.instance.share(ShareParams(
                      text: partyInviteText(
                          animeTitle: party.animeTitle, code: code),
                    ));
                  },
                  icon: const Icon(Icons.share_rounded,
                      size: 16, color: KiroTokens.onSurface),
                  label: const Text('Share',
                      style: TextStyle(color: KiroTokens.onSurface)),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: KiroTokens.outlineVariant),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          KiroPrimaryButton(
            label: 'Enter party',
            onPressed: () {
              Navigator.pop(context);
              (onCreated ?? _openAsHost)(party);
            },
          ),
        ],
      ),
    );
  }
}
