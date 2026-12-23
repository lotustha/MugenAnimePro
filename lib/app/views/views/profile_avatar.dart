import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

/// The built-in avatar palettes.
///
/// Generated rather than shipped as images: nothing to download, nothing that
/// can 404, no storage bill, and no moderation surface. An uploaded photo shown
/// beside every comment would be user-generated content in the Play sense — the
/// same obligations as the comments themselves, but far harder to review.
///
/// These colours are content, not chrome: each pair is a picture a user chose
/// for themselves, so none of them follows the app palette. The rose of the
/// second pair is written out for that reason; it used to borrow the party
/// accent and must not turn blue with it.
const List<List<Color>> kAvatarPalettes = [
  [Color(0xFF00BCD4), Color(0xFF006064)],
  [Color(0xFFFF4D6D), Color(0xFF7A1F45)],
  [Color(0xFF8455EF), Color(0xFF2D0F6B)],
  [Color(0xFFFD761A), Color(0xFF6B2D00)],
  [Color(0xFF00CBA9), Color(0xFF00453A)],
  [Color(0xFFFFB300), Color(0xFF5E3800)],
  [Color(0xFF61C2FF), Color(0xFF0D4F7A)],
  [Color(0xFFE040AB), Color(0xFF5C0038)],
];

/// Sentinel stored in the Firebase photoURL for a chosen palette.
///
/// photoURL is the natural home: it already syncs across devices and is the
/// field comments read for an author's picture. A Google sign-in fills it with
/// a real URL, so the two forms have to coexist in one field.
String avatarValueFor(int paletteIndex) => 'avatar:$paletteIndex';

/// Which palette a stored value refers to, falling back to a stable choice
/// derived from the uid so two people rarely collide and one person's avatar
/// never changes between launches.
int paletteIndexFor({String? photoUrl, String? uid}) {
  if (photoUrl != null && photoUrl.startsWith('avatar:')) {
    final n = int.tryParse(photoUrl.substring(7));
    if (n != null && n >= 0 && n < kAvatarPalettes.length) return n;
  }
  final seed = (uid == null || uid.isEmpty)
      ? 0
      : uid.codeUnits.fold<int>(0, (a, b) => a + b);
  return seed % kAvatarPalettes.length;
}

/// A user's picture: their Google photo when there is one, otherwise a
/// generated tile carrying their initial.
class ProfileAvatar extends StatelessWidget {
  final String? photoUrl;
  final String? displayName;
  final String? uid;
  final double size;

  const ProfileAvatar({
    super.key,
    this.photoUrl,
    this.displayName,
    this.uid,
    this.size = 40,
  });

  bool get _isNetwork => (photoUrl ?? '').startsWith('http');

  String get _initial {
    final name = displayName?.trim() ?? '';
    if (name.isEmpty) return '?';
    return name.characters.first.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    if (_isNetwork) {
      return ClipOval(
        child: CachedNetworkImage(
          imageUrl: photoUrl!,
          width: size,
          height: size,
          fit: BoxFit.cover,
          // Decoded to the slot rather than the source's native size; these are
          // small circles and a full-resolution decode per avatar is wasted
          // memory on a budget device.
          memCacheWidth:
              (size * MediaQuery.devicePixelRatioOf(context)).round(),
          placeholder: (_, __) => _generated(),
          // A dead photo URL must not leave a hole in the layout.
          errorWidget: (_, __, ___) => _generated(),
        ),
      );
    }
    return _generated();
  }

  Widget _generated() {
    final palette =
        kAvatarPalettes[paletteIndexFor(photoUrl: photoUrl, uid: uid)];
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          colors: palette,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        _initial,
        style: TextStyle(
          // White on the generated picture, whatever its palette.
          color: Colors.white,
          fontWeight: FontWeight.bold,
          fontSize: size * 0.42,
        ),
      ),
    );
  }
}
