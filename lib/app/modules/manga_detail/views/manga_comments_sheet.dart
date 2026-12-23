import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/comment_service.dart';
import 'package:suraj_anime/app/data/manga/manga_adult.dart';
import 'package:suraj_anime/app/data/manga/manga_api.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/controllers/anime_detail_controller.dart'
    show kReplyThreadFailedMessage, kReplyThreadFailedTitle;
import 'package:suraj_anime/app/modules/manga_detail/controllers/manga_detail_controller.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/views/views/adult_lock_guard.dart';
import 'package:suraj_anime/app/views/views/adult_mode_widgets.dart'
    show kCommentsLockedNoticeMessage;
import 'package:suraj_anime/app/views/views/app_notice.dart';
import 'package:suraj_anime/app/views/views/comments_sheet.dart';

/// Comment target type for a manga title; the server files the thread under
/// (`manga`, slug).
const mangaCommentTargetType = 'manga';

/// The title's comment thread, in the app's shared comments sheet. Signed
/// out, the composer offers sign-in (opt-in: the anime sheets keep their
/// plain text, since login resets the stack).
///
/// An 18+ manga with 18+ mode off (the manga gate, by [slug]) gets the
/// "Comments are locked" sheet in its place; the thread opens from there
/// once the phone's lock has turned the mode on.
Future<void> showMangaComments(BuildContext context,
        {required String slug, required String title}) =>
    CommentsSheet.show(
      context,
      targetType: mangaCommentTargetType,
      targetId: slug,
      title: title,
      titlePath: slug,
      onSignIn: () => Get.toNamed(Routes.LOGIN),
    );

/// A reply's thread on the manga [slug], opened over whatever is on screen.
/// This is what a tapped reply notification gets while a manga's page is
/// the page on screen: no page can be pushed to open the thread there (a
/// second copy of the route on top is never pushed).
///
/// With 18+ mode off the thread opens only once the title is known not to
/// be 18+. Its own page, when that is open and has loaded, has already
/// said; otherwise the title's details are asked first, behind a spinner
/// and for at most [kAdultGuardFetchTimeout]. An 18+ title gets the locked
/// notice, whose Unlock opens the thread once the phone confirms; a title
/// nobody could answer for gets a notice saying the reply could not be
/// opened. Nothing here asks for the phone's lock by itself.
///
/// [title] heads the sheet; when the push carried none, the details' own.
Future<void> openMangaReplyThread({
  required String slug,
  required String title,
}) async {
  final gate = MangaAdultGate.instance;
  var name = title;
  if (gate.blocks(slug)) return _sayMangaThreadLocked(slug, name);
  if (!gate.modeOn && !_pageOfHasLoaded(slug)) {
    final MangaDetail detail;
    try {
      detail = await behindSpinner(
          Get.find<MangaApi>().detail(slug).timeout(kAdultGuardFetchTimeout));
    } catch (_) {
      // Not known whether it is 18+: nothing opens on a guess.
      AppNotice.show(
        title: kReplyThreadFailedTitle,
        message: kReplyThreadFailedMessage,
        icon: Icons.cloud_off_rounded,
      );
      return;
    }
    // Remembered as the title's own page remembers it.
    gate.mark(slug, adult: detail.isAdult);
    final canonical = detail.canonicalSlug;
    if (canonical != null) gate.mark(canonical, adult: detail.isAdult);
    if (name.isEmpty) name = detail.title;
    if (gate.blocks(slug)) return _sayMangaThreadLocked(slug, name);
  }
  await _showMangaReplyThread(slug, name);
}

/// Whether a page of the manga [slug] is open and has loaded, which is when
/// the gate already knows if the title is 18+. Never builds a controller (a
/// registration left behind by a closed page would).
bool _pageOfHasLoaded(String slug) =>
    Get.isRegistered<MangaDetailController>(tag: slug) &&
    !Get.isPrepared<MangaDetailController>(tag: slug) &&
    Get.find<MangaDetailController>(tag: slug).detail.value != null;

/// The reply's manga is closed to this viewer: the locked notice, in place
/// of a tap that does nothing. "Unlock" on the notice asks the phone's
/// lock, and once the mode is on the thread opens after all.
void _sayMangaThreadLocked(String slug, String title) {
  showAdultLockedNotice(
    message: kCommentsLockedNoticeMessage,
    onUnlocked: () => _showMangaReplyThread(slug, title),
  );
}

Future<void> _showMangaReplyThread(String slug, String title) async {
  final context = Get.overlayContext ?? Get.context;
  // The sheet talks to the comment service the moment it builds; a push
  // can land before that is registered.
  if (context == null ||
      !context.mounted ||
      !Get.isRegistered<CommentService>()) {
    return;
  }
  await showMangaComments(context, slug: slug, title: title);
}
