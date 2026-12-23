import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/comment_service.dart';
import 'package:suraj_anime/app/model/watch_party.dart';
import 'package:suraj_anime/app/modules/watch-party/controllers/watch_party_controller.dart';
import 'package:suraj_anime/app/modules/watch-party/views/party_member_sheet.dart';
import 'package:suraj_anime/app/utils/party_blocked_users.dart';
import 'package:suraj_anime/app/utils/party_chat_view_rules.dart';
import 'package:suraj_anime/app/utils/watch_party_rules.dart';
import 'package:suraj_anime/app/views/views/comment_ban_sheet.dart';
import 'package:suraj_anime/app/views/views/profile_avatar.dart';
import 'package:suraj_anime/theme/app_color.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';

// The accent is kept for progress only: the send cooldown ring and the
// sending spinner. This body is also drawn over the video, on the overlay's
// scrim, where the same tokens read as well as they do on the panel.
const _accent = KiroTokens.primary;
// Same tone `VipBadge`/comments_sheet's private `_vipTag` use -- one gold
// across the app, or the tier reads as two different features.
const _gold = AppColors.gold;

/// Presence strip + reversed message list + composer -- the whole live-chat
/// surface, shared by [PartyChatPanel] (portrait, embedded) and
/// [PartyChatOverlay] (landscape/fullscreen, floating) so the two chrome-only
/// wrappers cannot drift on how a message actually renders, how blocking is
/// applied, or how the cooldown ring behaves.
///
/// Not one of the three files the brief named to create -- split out because
/// the panel and the overlay are genuinely the same chat, in two different
/// frames, and copy-pasting ~250 lines of list/composer logic between them
/// is exactly the kind of duplication that drifts on the next edit.
class PartyChatBody extends StatefulWidget {
  final WatchPartyController controller;

  const PartyChatBody({super.key, required this.controller});

  @override
  State<PartyChatBody> createState() => _PartyChatBodyState();
}

class _PartyChatBodyState extends State<PartyChatBody> {
  final ScrollController _scroll = ScrollController();
  final TextEditingController _input = TextEditingController();
  final FocusNode _inputFocus = FocusNode();

  bool _atBottom = true;
  bool _showNewMessagesChip = false;
  int _lastCount = -1;

  int _cooldownMs = 0;
  int? _cooldownStartId;
  Timer? _cooldownTimer;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _input.dispose();
    _inputFocus.dispose();
    _cooldownTimer?.cancel();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final atBottom = isAtChatBottom(_scroll.position.pixels);
    if (atBottom == _atBottom) return;
    setState(() {
      _atBottom = atBottom;
      if (atBottom) _showNewMessagesChip = false;
    });
  }

  void _scrollToBottom() {
    if (!_scroll.hasClients) {
      setState(() => _showNewMessagesChip = false);
      return;
    }
    _scroll.animateTo(0,
        duration: const Duration(milliseconds: 260), curve: Curves.easeOut);
    setState(() => _showNewMessagesChip = false);
  }

  /// Blocked users are filtered HERE, in the view's own message selector --
  /// never in [WatchPartyController]/[PartyRoomState], which keep every row
  /// so a host's kick/ban decision (which reads the same list) is never
  /// starved by one viewer's private block choice.
  ///
  /// Re-reads [PartyBlockedUsers] on every call rather than caching it once
  /// in `initState` -- this runs inside the `Obx` in [build], which already
  /// rebuilds on every poll tick, so a block made mid-party (via
  /// [PartyMemberSheet]) takes effect on the next rebuild instead of only
  /// after the chat remounts.
  List<PartyMessage> _visible(List<PartyMessage> all) {
    final myUid = FirebaseAuth.instance.currentUser?.uid ?? '';
    return visiblePartyMessages(all,
        blockedUids: PartyBlockedUsers.read(), myUid: myUid);
  }

  void _send() {
    final text = _input.text;
    if (text.trim().isEmpty) return;
    if (_cooldownMs > 0 || widget.controller.sending.value) return;
    widget.controller.send(text);
    _input.clear();
    _cooldownTimer?.cancel();
    setState(() {
      _cooldownMs = kSendCooldownMs;
      _cooldownStartId = DateTime.now().millisecondsSinceEpoch;
    });
    _cooldownTimer = Timer(const Duration(milliseconds: kSendCooldownMs), () {
      if (mounted) setState(() => _cooldownMs = 0);
    });
  }

  void _openSheet({required PartyMember member, PartyMessage? message}) {
    final myUid = FirebaseAuth.instance.currentUser?.uid;
    if (member.uid.isNotEmpty && member.uid == myUid) return;
    PartyMemberSheet.show(context,
        controller: widget.controller, member: member, message: message);
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final room = widget.controller.room.value;
      // Newest first: room.messages is chronological ascending (acked rows
      // sorted by id, pendings appended after), and the list below paints
      // with reverse: true, so index 0 has to be the newest message.
      final ordered = _visible(room.messages).reversed.toList();

      final count = ordered.length;
      if (_lastCount != -1 && count > _lastCount) {
        final stick = _atBottom;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (stick) {
            _scrollToBottom();
          } else {
            setState(() => _showNewMessagesChip = true);
          }
        });
      }
      _lastCount = count;

      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _PresenceStrip(
            members: room.onlineMembers,
            onLongPress: (m) => _openSheet(member: m),
          ),
          const Divider(height: 1, color: KiroTokens.outlineVariant),
          Expanded(
            child: Stack(
              children: [
                ordered.isEmpty
                    ? const Center(
                        child: Text(
                          'Say hi to start the party chat.',
                          style: TextStyle(
                              fontFamily: KiroTokens.bodyFont,
                              fontSize: 12,
                              fontWeight: FontWeight.w400,
                              color: KiroTokens.outline),
                        ),
                      )
                    : ListView.builder(
                        controller: _scroll,
                        reverse: true,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        itemCount: ordered.length,
                        itemBuilder: (_, i) {
                          final m = ordered[i];
                          return _MessageRow(
                            key: ValueKey(m.id),
                            message: m,
                            onLongPress: m.kind != 'user'
                                ? null
                                : () => _openSheet(
                                      member: PartyMember(
                                        uid: m.uid,
                                        displayName: m.displayName,
                                        photoUrl: m.photoUrl,
                                        isVip: m.isVip,
                                      ),
                                      message: m,
                                    ),
                          );
                        },
                      ),
                if (_showNewMessagesChip)
                  Positioned(
                    bottom: 8,
                    left: 0,
                    right: 0,
                    child:
                        Center(child: _NewMessagesChip(onTap: _scrollToBottom)),
                  ),
              ],
            ),
          ),
          if (widget.controller.reconnecting.value) const _ReconnectingPill(),
          // A comment ban covers party chat: the input is swapped for a
          // locked bar that explains why. Read inside this Obx, so a ban that
          // ends mid-party brings the input back on its own.
          if (widget.controller.activeCommentBan case final ban?)
            BannedComposerBar(
              ban: ban,
              onTap: widget.controller.showBanIfBanned,
              onEnded: () {
                if (Get.isRegistered<CommentService>()) {
                  Get.find<CommentService>().clearEndedBan();
                }
              },
              radius: KiroTokens.radiusSm,
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
              color: KiroTokens.surfaceContainer,
            )
          else
            _Composer(
              controller: _input,
              focusNode: _inputFocus,
              cooldownMs: _cooldownMs,
              cooldownStartId: _cooldownStartId,
              sending: widget.controller.sending.value,
              onSend: _send,
            ),
        ],
      );
    });
  }
}

String _mmss(int totalSeconds) {
  final s = totalSeconds < 0 ? 0 : totalSeconds;
  final m = s ~/ 60;
  final r = s % 60;
  return '$m:${r.toString().padLeft(2, '0')}';
}

/// Avatar row above the chat: who is here, where they are in the episode,
/// and a crown on the host. Long-press opens the same member sheet a chat
/// row's long-press does.
class _PresenceStrip extends StatelessWidget {
  final List<PartyMember> members;
  final void Function(PartyMember) onLongPress;

  const _PresenceStrip({required this.members, required this.onLongPress});

  @override
  Widget build(BuildContext context) {
    if (members.isEmpty) return const SizedBox(height: 6);
    return SizedBox(
      height: 58,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        itemCount: members.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (_, i) {
          final m = members[i];
          return GestureDetector(
            onLongPress: () => onLongPress(m),
            behavior: HitTestBehavior.opaque,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    ProfileAvatar(
                      photoUrl: m.photoUrl,
                      displayName: m.displayName,
                      uid: m.uid,
                      size: 32,
                    ),
                    // "Crown" -- the same workspace_premium glyph the app
                    // already uses for a party host's badge on the home
                    // shelf card (home_party_shelf.dart), gold, small.
                    if (m.isHost)
                      const Positioned(
                        top: -3,
                        right: -3,
                        child: Icon(Icons.workspace_premium_rounded,
                            size: 14, color: _gold),
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                if (m.playheadSeconds != null)
                  Text(
                    _mmss(m.playheadSeconds!),
                    style: const TextStyle(
                        fontFamily: KiroTokens.bodyFont,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w400,
                        color: KiroTokens.outline),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// One chat row: a system announcement (muted, centered), or a user message
/// with avatar, name, VIP tag and body.
class _MessageRow extends StatelessWidget {
  final PartyMessage message;
  final VoidCallback? onLongPress;

  const _MessageRow({super.key, required this.message, this.onLongPress});

  @override
  Widget build(BuildContext context) {
    if (message.kind != 'user') {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Center(
          child: Text(
            message.body,
            textAlign: TextAlign.center,
            style: const TextStyle(
                fontFamily: KiroTokens.bodyFont,
                fontSize: 11,
                fontWeight: FontWeight.w400,
                color: KiroTokens.outline,
                fontStyle: FontStyle.italic),
          ),
        ),
      );
    }
    return Opacity(
      // Pending rows -- sent but not yet acked by a poll -- at 60% opacity.
      opacity: message.pending ? 0.6 : 1.0,
      child: GestureDetector(
        onLongPress: onLongPress,
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ProfileAvatar(
                photoUrl: message.photoUrl,
                displayName: message.displayName,
                uid: message.uid,
                size: 26,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            message.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              // A VIP's name takes the VIP gold of the tag
                              // beside it.
                              color: message.isVip
                                  ? _gold
                                  : KiroTokens.onSurfaceVariant,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (message.isVip) _vipTag(),
                      ],
                    ),
                    Text(
                      message.body,
                      style: const TextStyle(
                          fontFamily: KiroTokens.bodyFont,
                          fontSize: 14,
                          fontWeight: FontWeight.w400,
                          color: KiroTokens.onSurface),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Deliberately not the shared `VipBadge` widget -- same reason
/// comments_sheet.dart avoids it: that one renders the signed-in VIEWER's
/// status, and this states the AUTHOR's tier. Mirrors comments_sheet's own
/// private `_vipTag` pill (same gold, same glyph) since that one is not
/// exported for reuse across files.
Widget _vipTag() => Container(
      margin: const EdgeInsets.only(left: 6),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: _gold.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: _gold.withValues(alpha: 0.45)),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.workspace_premium, size: 10, color: _gold),
          SizedBox(width: 2),
          Text(
            'VIP',
            style: TextStyle(
                fontFamily: KiroTokens.bodyFont,
                fontSize: 9.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.4,
                color: _gold),
          ),
        ],
      ),
    );

class _NewMessagesChip extends StatelessWidget {
  final VoidCallback onTap;
  const _NewMessagesChip({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: KiroTokens.primaryContainer,
      borderRadius: BorderRadius.circular(999),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.arrow_downward_rounded,
                  size: 14, color: KiroTokens.onPrimaryContainer),
              SizedBox(width: 5),
              Text('New messages',
                  style: TextStyle(
                      fontFamily: KiroTokens.bodyFont,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: KiroTokens.onPrimaryContainer)),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReconnectingPill extends StatelessWidget {
  const _ReconnectingPill();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: AppColors.warning.withValues(alpha: 0.12),
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: const Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            width: 11,
            height: 11,
            child: CircularProgressIndicator(
                strokeWidth: 1.6, color: AppColors.warning),
          ),
          SizedBox(width: 7),
          Text('Reconnecting…',
              style: TextStyle(
                  fontFamily: KiroTokens.bodyFont,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppColors.warning)),
        ],
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final int cooldownMs;
  final int? cooldownStartId;
  final bool sending;
  final VoidCallback onSend;

  const _Composer({
    required this.controller,
    required this.focusNode,
    required this.cooldownMs,
    required this.cooldownStartId,
    required this.sending,
    required this.onSend,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: controller,
              builder: (_, value, __) {
                final remaining = kPartyMessageMaxLength - value.text.length;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: controller,
                      focusNode: focusNode,
                      maxLength: kPartyMessageMaxLength,
                      maxLines: 3,
                      minLines: 1,
                      style: const TextStyle(
                          fontFamily: KiroTokens.bodyFont,
                          fontSize: 14,
                          fontWeight: FontWeight.w400,
                          color: KiroTokens.onSurface),
                      decoration: const InputDecoration(
                        hintText: 'Message the party…',
                        hintStyle: TextStyle(color: KiroTokens.outline),
                        counterText: '',
                        isDense: true,
                        border: InputBorder.none,
                      ),
                      onSubmitted: (_) => onSend(),
                    ),
                    // Char counter only near the cap -- a live "0/500" on
                    // every keystroke is noise for the other 450 characters.
                    if (remaining <= 50)
                      Padding(
                        padding: const EdgeInsets.only(right: 4, top: 2),
                        child: Text(
                          '$remaining left',
                          style: TextStyle(
                              fontFamily: KiroTokens.bodyFont,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w400,
                              color: remaining <= 0
                                  ? KiroTokens.error
                                  : KiroTokens.outline),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(width: 6),
          _CooldownSendButton(
            cooldownMs: cooldownMs,
            cooldownStartId: cooldownStartId,
            sending: sending,
            onSend: onSend,
          ),
        ],
      ),
    );
  }
}

/// Send button with a cooldown ring around it, driven by [kSendCooldownMs].
///
/// [cooldownStartId] is a fresh id per send (not the cooldown length, which
/// never changes) -- `TweenAnimationBuilder` only restarts when the widget
/// identity or its tween/duration change, and reusing a constant duration
/// across two consecutive sends would leave the ring stuck at rest on the
/// second tap.
class _CooldownSendButton extends StatelessWidget {
  final int cooldownMs;
  final int? cooldownStartId;
  final bool sending;
  final VoidCallback onSend;

  const _CooldownSendButton({
    required this.cooldownMs,
    required this.cooldownStartId,
    required this.sending,
    required this.onSend,
  });

  @override
  Widget build(BuildContext context) {
    final onCooldown = cooldownMs > 0;
    final disabled = onCooldown || sending;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return SizedBox(
      width: 40,
      height: 40,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (onCooldown)
            reduceMotion
                ? const SizedBox(
                    width: 34,
                    height: 34,
                    child: CircularProgressIndicator(
                        strokeWidth: 2.4, value: 1, color: KiroTokens.outline),
                  )
                : TweenAnimationBuilder<double>(
                    key: ValueKey(cooldownStartId),
                    tween: Tween(begin: 1.0, end: 0.0),
                    duration: const Duration(milliseconds: kSendCooldownMs),
                    curve: Curves.linear,
                    builder: (_, value, __) => SizedBox(
                      width: 34,
                      height: 34,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        value: value,
                        color: _accent.withValues(alpha: 0.75),
                        backgroundColor: KiroTokens.outlineVariant,
                      ),
                    ),
                  ),
          IconButton(
            padding: EdgeInsets.zero,
            tooltip: 'Send',
            icon: sending
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: _accent),
                  )
                : Icon(Icons.send_rounded,
                    color: disabled ? KiroTokens.outline : KiroTokens.onSurface,
                    size: 20),
            onPressed: disabled ? null : onSend,
          ),
        ],
      ),
    );
  }
}
