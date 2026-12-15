import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/model/app_settings.dart';

void main() {
  Map<String, dynamic> base() => {
        'forcedExternalServer': false,
        'language': 'English',
        'show18PlusContent': false,
      };

  test('missing playerMode defaults to native', () {
    final g = GeneralSettings.fromJson(base());
    expect(g.playerMode, 'native');
    expect(g.player, PlayerPreference.native);
  });

  test('web round-trips and unknown values mean native', () {
    final g = GeneralSettings.fromJson({...base(), 'playerMode': 'web'});
    expect(g.player, PlayerPreference.web);
    expect(GeneralSettings.fromJson(g.toJson()).playerMode, 'web');
    expect(GeneralSettings.fromJson({...base(), 'playerMode': 'x'}).player,
        PlayerPreference.native);
    g.player = PlayerPreference.native;
    expect(g.playerMode, 'native');
  });
}
