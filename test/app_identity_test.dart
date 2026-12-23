import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/comment_service.dart';
import 'package:suraj_anime/app/model/watch_party.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/controllers/animatedRatingDialogue.dart';
import 'package:suraj_anime/app/modules/manga_detail/views/manga_detail_view.dart';
import 'package:suraj_anime/app/modules/watch-party/views/create_party_sheet.dart';
import 'package:suraj_anime/app/utils/app_identity.dart';

// The name a person reads. Other tests pin it where they already stand: the
// Home wordmark and shelf titles (home_billboard_test, home_unified_view_test),
// the news and wallpaper share texts (article_parser_test, news_detail_test,
// wallpaper_files_test), the gallery album and its caption
// (wallpaper_files_test, wallpaper_preview_test), the refused manga title
// (manga_detail_test) and the splash (splash_view_test).

void main() {
  test('the app is called Mugen Pro', () {
    expect(kAppName, 'Mugen Pro');
  });

  group('what the phone calls the app', () {
    // `flutter test` runs from the package root.
    test('the Android launcher label', () {
      final manifest =
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      final labels = RegExp(r'android:label="([^"]*)"')
          .allMatches(manifest)
          .map((m) => m.group(1))
          .toList();
      expect(labels, isNotEmpty);
      expect(labels, everyElement(kAppName));
    });

    test('the iOS display name and bundle name', () {
      final plist = File('ios/Runner/Info.plist').readAsStringSync();
      String? valueOf(String key) =>
          RegExp('<key>$key</key>\\s*<string>([^<]*)</string>')
              .firstMatch(plist)
              ?.group(1);
      expect(valueOf('CFBundleDisplayName'), kAppName);
      expect(valueOf('CFBundleName'), kAppName);
    });
  });

  group('a viewer with no name of their own', () {
    test('is called "Mugen Pro viewer"', () {
      expect(kDefaultViewerName, 'Mugen Pro viewer');
    });

    test('a comment the server sent without a name', () {
      final c = AnimeComment.fromJson({'id': 1, 'uid': 'u', 'body': 'x'});
      expect(c!.displayName, 'Mugen Pro viewer');
    });

    test('a feed comment the server sent without a name', () {
      final c = FeedComment.fromJson({'body': 'x'});
      expect(c!.displayName, 'Mugen Pro viewer');
    });

    test('a comment the server sent with a blank name', () {
      final c = AnimeComment.fromJson(
          {'id': 1, 'uid': 'u', 'body': 'x', 'displayName': '  '});
      expect(c!.displayName, 'Mugen Pro viewer');
    });
  });

  // The server keeps the name each comment and party seat was posted under,
  // and an install that has not updated still posts the old default.
  group('a viewer the server still calls by the old default name', () {
    const old = 'Suraj viewer';

    test('on a comment', () {
      final c = AnimeComment.fromJson(
          {'id': 1, 'uid': 'u', 'body': 'x', 'displayName': old});
      expect(c!.displayName, 'Mugen Pro viewer');
    });

    test('on a feed comment', () {
      final c = FeedComment.fromJson({'body': 'x', 'displayName': old});
      expect(c!.displayName, 'Mugen Pro viewer');
    });

    test('as the host of a watch party', () {
      expect(WatchParty.fromJson({'id': 1, 'hostName': old}).hostName,
          'Mugen Pro viewer');
    });

    test('as a member of a watch party', () {
      expect(PartyMember.fromJson({'uid': 'u', 'displayName': old}).displayName,
          'Mugen Pro viewer');
    });

    test('on a watch party message', () {
      expect(
        PartyMessage.fromJson({'id': 1, 'uid': 'u', 'displayName': old})
            .displayName,
        'Mugen Pro viewer',
      );
    });
  });

  group('a name the viewer chose is shown as it came', () {
    test('on a comment, even one that starts like the old default', () {
      for (final name in ['Aiko', 'Suraj', 'Suraj viewer 2']) {
        final c = AnimeComment.fromJson(
            {'id': 1, 'uid': 'u', 'body': 'x', 'displayName': name});
        expect(c!.displayName, name);
        final feed = FeedComment.fromJson({'body': 'x', 'displayName': name});
        expect(feed!.displayName, name);
      }
    });

    test('in a watch party', () {
      expect(WatchParty.fromJson({'id': 1, 'hostName': 'Aiko'}).hostName,
          'Aiko');
      expect(
          PartyMember.fromJson({'uid': 'u', 'displayName': 'Aiko'}).displayName,
          'Aiko');
      expect(
          PartyMessage.fromJson({'id': 1, 'uid': 'u', 'displayName': 'Aiko'})
              .displayName,
          'Aiko');
    });

    // The party list hides the host line when there is no host name, and a
    // party row with no name stays as the server sent it.
    test('a watch party with no name sent keeps none', () {
      expect(WatchParty.fromJson({'id': 1}).hostName, '');
      expect(PartyMember.fromJson({'uid': 'u'}).displayName, '');
      expect(PartyMessage.fromJson({'id': 1, 'uid': 'u'}).displayName, '');
    });
  });

  group('viewerNameOf', () {
    test('no name is the default name, or what the caller shows instead', () {
      for (final Object? none in [null, '', '   ']) {
        expect(viewerNameOf(none), 'Mugen Pro viewer', reason: '<$none>');
        expect(viewerNameOf(none, whenMissing: ''), '', reason: '<$none>');
      }
    });

    test('the old default name is the new one, whatever the caller shows '
        'for no name', () {
      // 'NooN viewer' is what the shared backend, and the app this one was
      // forked from, put where a name was missing.
      for (final old in [
        'Mugen Pro viewer',
        'Suraj viewer',
        ' Suraj viewer ',
        'NooN viewer',
      ]) {
        expect(viewerNameOf(old), 'Mugen Pro viewer', reason: '<$old>');
        expect(viewerNameOf(old, whenMissing: ''), 'Mugen Pro viewer',
            reason: '<$old>');
      }
    });

    test('any other name comes back as it was sent', () {
      for (final Object name in [
        'Aiko',
        'Suraj',
        'suraj viewer',
        'Suraj viewer 2',
        'Mugen Pro viewer',
        ' padded ',
        42,
      ]) {
        expect(viewerNameOf(name), '$name');
        expect(viewerNameOf(name, whenMissing: ''), '$name');
      }
    });
  });

  // What the account's own profile, comments and party seat are signed with.
  group('the name an account goes by', () {
    test('its own name, trimmed', () {
      expect(ownViewerName('Aiko'), 'Aiko');
      expect(ownViewerName('  Aiko '), 'Aiko');
    });

    test('the default name when it has none, never the email address', () {
      expect(ownViewerName(null), 'Mugen Pro viewer');
      expect(ownViewerName(''), 'Mugen Pro viewer');
      expect(ownViewerName('   '), 'Mugen Pro viewer');
      expect(ownViewerName('aiko@example.com'), 'Mugen Pro viewer');
    });

    // Saving the name dialog untouched stored the default as the account's
    // own name.
    test('the default name when it saved the old default as its own', () {
      expect(ownViewerName('Suraj viewer'), 'Mugen Pro viewer');
      expect(ownViewerName(' Suraj viewer '), 'Mugen Pro viewer');
    });
  });

  group('what a share carries', () {
    test('a manga title', () {
      expect(
        mangaShareText('One Piece'),
        'Read One Piece on Mugen Pro: '
        'https://play.google.com/store/apps/details?id=com.mugenstream.pro',
      );
    });

    test('a watch party invite', () {
      expect(
        partyInviteText(animeTitle: 'Frieren', code: 'AB12CD'),
        'Join my watch party for Frieren on Mugen Pro — code AB12CD',
      );
    });
  });

  group('on screen', () {
    tearDown(Get.reset);

    testWidgets('the rating prompt asks about Mugen Pro', (tester) async {
      await tester.pumpWidget(
          const GetMaterialApp(home: Scaffold(body: SizedBox.shrink())));
      showFancyReviewDialog();
      // The dialog's stars shimmer forever: pump past the entrances, never
      // settle.
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));

      expect(find.text('Enjoying Mugen Pro?'), findsOneWidget);
      expect(find.textContaining('Suraj'), findsNothing);

      // Closed, so no animation outlives the test.
      Get.back();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
