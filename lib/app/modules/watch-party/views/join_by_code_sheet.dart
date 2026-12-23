import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/watch_party_service.dart';
import 'package:suraj_anime/app/modules/watch-party/views/watch_party_navigation.dart';
import 'package:suraj_anime/app/utils/watch_party_rules.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

const _surface = KiroTokens.surfaceContainer;

/// Uppercases every keystroke live, so the field always shows what the code
/// alphabet actually uses (`kInviteCodeAlphabet` is upper-only) instead of
/// silently lowercasing what someone typed and validating something else.
class _UpperCaseTextFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    return newValue.copyWith(
      text: newValue.text.toUpperCase(),
      selection: newValue.selection,
    );
  }
}

/// Bottom sheet to join a private watch party by its 6-character invite
/// code.
class JoinByCodeSheet extends StatefulWidget {
  const JoinByCodeSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const JoinByCodeSheet(),
    );
  }

  @override
  State<JoinByCodeSheet> createState() => _JoinByCodeSheetState();
}

class _JoinByCodeSheetState extends State<JoinByCodeSheet> {
  final _controller = TextEditingController();
  String? _formatError;
  bool _joining = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_joining) return;
    final code = normalizeInviteCode(_controller.text);
    if (code == null) {
      setState(() => _formatError = 'Enter the 6-character invite code');
      return;
    }
    setState(() {
      _formatError = null;
      _joining = true;
    });
    // The code is on its way, so the keyboard goes: every answer from here
    // that is not the room itself is a notice at the bottom of the screen
    // (the title is 18+, the party is full or over), exactly where the
    // keyboard stands. Behind it, all the viewer saw was the button stop
    // spinning.
    FocusManager.instance.primaryFocus?.unfocus();
    try {
      final service = Get.find<WatchPartyService>();
      final party = await service.joinByCode(code);
      // The gate runs *after* the join, unlike `joinAndOpenParty`: the code
      // is all we have until the server resolves it into a party, and the
      // gate needs the party (id for the pass, poster/title for the sheet).
      // A server-side join is cheap and leave is immediate, so declining
      // just undoes it -- the member never sees the room.
      //
      // The host is excluded before the gate, not just for the "no pass
      // needed" rule: a host's `leave` ENDS the party server-side, so a
      // host re-entering their own private room by code and dismissing the
      // ad sheet would have kicked everyone out. With the host skipped,
      // the leave below can only ever remove a plain member row.
      //
      // Before the gate, the title: a party on an 18+ title with 18+ mode
      // off is refused with no ad shown, and so is one whose title cannot
      // be fetched. [admitJoinedByCode] does all three in that order and
      // undoes the join (members only) on every way out but "admitted".
      final host = isPartyHost(party);
      // Refused for the lock, the member is out of the room again:
      // unlocking from the notice sends the same code once more.
      final (admission, title) = await admitJoinedByCode(party, onUnlocked: () {
        if (mounted) _submit();
      });
      if (admission != PartyAdmission.admitted) {
        if (mounted) setState(() => _joining = false);
        return;
      }
      if (!mounted) return;
      Navigator.pop(context);
      openWatchParty(party, asHost: host, title: title);
    } catch (e) {
      if (!mounted) return;
      setState(() => _joining = false);
      // A rejection (banned/full/ended) or a network failure — not a format
      // problem, so it goes to AppNotice rather than the inline error, which
      // is reserved for "that isn't a code".
      AppNotice.show(
        title: 'Could not join',
        message: e is WatchPartyException
            ? friendlyPartyErrorMessage(e.message)
            : 'Something went wrong. Try again.',
        icon: Icons.groups_rounded,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          decoration: const BoxDecoration(
            color: _surface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
          ),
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
              const Text('Join with a code',
                  style: TextStyle(
                      fontFamily: KiroTokens.displayFont,
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: KiroTokens.onSurface)),
              const SizedBox(height: 6),
              const Text('Ask the host for their 6-character invite code.',
                  style: TextStyle(
                      fontFamily: KiroTokens.bodyFont,
                      fontSize: 12,
                      fontWeight: FontWeight.w400,
                      color: KiroTokens.onSurfaceVariant)),
              const SizedBox(height: 18),
              TextField(
                controller: _controller,
                autofocus: true,
                textAlign: TextAlign.center,
                textCapitalization: TextCapitalization.characters,
                maxLength: 6,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
                  _UpperCaseTextFormatter(),
                ],
                onChanged: (_) {
                  if (_formatError != null) setState(() => _formatError = null);
                },
                onSubmitted: (_) => _submit(),
                style: const TextStyle(
                    fontFamily: KiroTokens.displayFont,
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 6,
                    color: KiroTokens.onSurface),
                decoration: InputDecoration(
                  counterText: '',
                  filled: true,
                  fillColor: KiroTokens.surfaceContainerHigh,
                  errorText: _formatError,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide.none,
                  ),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                ),
              ),
              const SizedBox(height: 20),
              KiroPrimaryButton(
                label: 'Join party',
                onPressed: _submit,
                loading: _joining,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
