import 'package:flutter/material.dart';
import 'package:suraj_anime/app/modules/watch-party/controllers/watch_party_controller.dart';
import 'package:suraj_anime/app/modules/watch-party/views/party_chat_body.dart';

/// Right-side, toggleable party chat for landscape and app-driven
/// fullscreen playback.
///
/// Portrait hosts [PartyChatPanel] inline where the comment ticker sits, but
/// landscape and fullscreen have no scrolling page under the player for
/// that -- so this floats over the right edge of the video instead, behind
/// a >= `Colors.black54` scrim so the chat text stays legible over any
/// video content, and only ever occupies that edge so the embed's own
/// centred/bottom controls stay reachable underneath.
///
/// Mounted as a `Positioned.fill` layer above `_PhoneBody` in
/// `WatchAnimeView`, not inside the player's own `Stack` -- that keeps it
/// outside the player's fixed-height box, so the composer can rise above
/// the keyboard along with the rest of the page instead of being clipped by
/// a box sized for video, not text input.
class PartyChatOverlay extends StatefulWidget {
  final WatchPartyController controller;

  const PartyChatOverlay({super.key, required this.controller});

  @override
  State<PartyChatOverlay> createState() => _PartyChatOverlayState();
}

class _PartyChatOverlayState extends State<PartyChatOverlay> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final width = (constraints.maxWidth * 0.62).clamp(240.0, 340.0);
      return Stack(
        children: [
          Positioned(
            top: 12,
            right: 12,
            child: _ToggleButton(
              open: _open,
              onTap: () => setState(() => _open = !_open),
            ),
          ),
          AnimatedPositioned(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
            top: 0,
            bottom: 0,
            right: _open ? 0 : -width,
            width: width,
            child: IgnorePointer(
              ignoring: !_open,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 220),
                opacity: _open ? 1 : 0,
                child: Container(
                  // The brief's floor, restated: text over video needs at
                  // least this much scrim behind it to stay legible.
                  color: Colors.black.withValues(alpha: 0.78),
                  child: SafeArea(
                    left: false,
                    right: false,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 52),
                      child: PartyChatBody(controller: widget.controller),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    });
  }
}

class _ToggleButton extends StatelessWidget {
  final bool open;
  final VoidCallback onTap;

  const _ToggleButton({required this.open, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: open ? 'Hide party chat' : 'Show party chat',
      child: SizedBox(
        width: 44,
        height: 44,
        child: Material(
          // Over the video: a black scrim disc and a white glyph, not chrome.
          color: Colors.black.withValues(alpha: 0.55),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: Icon(
              open ? Icons.close_rounded : Icons.chat_bubble_rounded,
              color: Colors.white,
              size: 20,
            ),
          ),
        ),
      ),
    );
  }
}
