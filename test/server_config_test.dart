import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/model/server_config.dart';

void main() {
  group('ServerConfig.secureScreen', () {
    test('defaults to true when the field is absent (older configs)', () {
      final config = ServerConfig.fromJson({'hindiAnimeApi': 'https://x'});
      expect(config.secureScreen, isTrue);
    });

    test('false in the document turns the block off', () {
      final config = ServerConfig.fromJson({'secureScreen': false});
      expect(config.secureScreen, isFalse);
    });

    test('survives a toJson/fromJson round trip', () {
      final off = ServerConfig.fromJson({'secureScreen': false});
      expect(ServerConfig.fromJson(off.toJson()).secureScreen, isFalse);
      final on = ServerConfig.fromJson({});
      expect(ServerConfig.fromJson(on.toJson()).secureScreen, isTrue);
    });
  });

  group('ServerConfig.watchPartyEnabled', () {
    test('defaults to false when absent', () {
      expect(ServerConfig.fromJson({}).watchPartyEnabled, isFalse);
    });
    test('true in the document turns the feature on', () {
      expect(ServerConfig.fromJson({'watchPartyEnabled': true}).watchPartyEnabled,
          isTrue);
    });
  });

  // Ruling R5: both tabs are on unless the document says `false`.
  group('ServerConfig.newsEnabled / wallpapersEnabled', () {
    test('a missing field means on, for both', () {
      final config = ServerConfig.fromJson({'hindiAnimeApi': 'https://x'});
      expect(config.newsEnabled, isTrue);
      expect(config.wallpapersEnabled, isTrue);
    });

    test('newsEnabled: false turns News off and leaves Wallpapers on', () {
      final config = ServerConfig.fromJson({'newsEnabled': false});
      expect(config.newsEnabled, isFalse);
      expect(config.wallpapersEnabled, isTrue);
    });

    test('wallpapersEnabled: false turns Wallpapers off and leaves News on',
        () {
      final config = ServerConfig.fromJson({'wallpapersEnabled': false});
      expect(config.wallpapersEnabled, isFalse);
      expect(config.newsEnabled, isTrue);
    });

    test('an explicit true is on', () {
      final config = ServerConfig.fromJson(
          {'newsEnabled': true, 'wallpapersEnabled': true});
      expect(config.newsEnabled, isTrue);
      expect(config.wallpapersEnabled, isTrue);
    });

    test('a value that is not a bool is the default, and does not throw', () {
      for (final junk in <Object?>['no', 'false', 0, 1, null, <String>[]]) {
        final config = ServerConfig.fromJson(
            {'newsEnabled': junk, 'wallpapersEnabled': junk});
        expect(config.newsEnabled, isTrue, reason: 'newsEnabled: $junk');
        expect(config.wallpapersEnabled, isTrue,
            reason: 'wallpapersEnabled: $junk');
      }
    });

    test('toJson round-trips both, false included', () {
      final off = ServerConfig.fromJson(
          {'newsEnabled': false, 'wallpapersEnabled': false});
      expect(off.toJson()['newsEnabled'], isFalse);
      expect(off.toJson()['wallpapersEnabled'], isFalse);
      final offAgain = ServerConfig.fromJson(off.toJson());
      expect(offAgain.newsEnabled, isFalse);
      expect(offAgain.wallpapersEnabled, isFalse);

      final on = ServerConfig.fromJson({});
      expect(on.toJson()['newsEnabled'], isTrue);
      expect(on.toJson()['wallpapersEnabled'], isTrue);
      final onAgain = ServerConfig.fromJson(on.toJson());
      expect(onAgain.newsEnabled, isTrue);
      expect(onAgain.wallpapersEnabled, isTrue);

      // One off, one on: neither is written in the other's place.
      final mixed = ServerConfig.fromJson(
          ServerConfig.fromJson({'wallpapersEnabled': false}).toJson());
      expect(mixed.newsEnabled, isTrue);
      expect(mixed.wallpapersEnabled, isFalse);
    });

    test('ServerConfig.empty() has both on', () {
      expect(ServerConfig.empty().newsEnabled, isTrue);
      expect(ServerConfig.empty().wallpapersEnabled, isTrue);
    });

    test('the constructor can turn either off', () {
      final config = ServerConfig(
        animeServer: '',
        hindiAnimeApi: '',
        externalAnimeServer: '',
        externalServer: false,
        externalMangaServer: '',
        mangaServer: '',
        userDataServer: '',
        newsEnabled: false,
        wallpapersEnabled: false,
      );
      expect(config.newsEnabled, isFalse);
      expect(config.wallpapersEnabled, isFalse);
    });
  });
}
