import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/views/views/comments_sheet.dart';

/// Comment target type for a manga title; the server files the thread under
/// (`manga`, slug).
const mangaCommentTargetType = 'manga';

/// The title's comment thread, in the app's shared comments sheet. Signed
/// out, the composer offers sign-in (opt-in: the anime sheets keep their
/// plain text, since login resets the stack).
Future<void> showMangaComments(BuildContext context,
        {required String slug, required String title}) =>
    CommentsSheet.show(
      context,
      targetType: mangaCommentTargetType,
      targetId: slug,
      title: title,
      onSignIn: () => Get.toNamed(Routes.LOGIN),
    );
