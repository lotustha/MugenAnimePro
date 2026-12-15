import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/global_settings_provider.dart';
import 'package:suraj_anime/app/views/views/vip_badge.dart';

/// The home-header VIP badge is a status indicator, not an advert: it must
/// appear only for accounts that actually hold the entitlement, and it must
/// react the moment a verified purchase flips globalShowAds.
void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync('gs_badge').path,
    );
    await GetStorage.init();
  });

  setUp(Get.reset);

  Future<void> pump(WidgetTester tester) => tester.pumpWidget(
        const GetMaterialApp(
          home: Scaffold(appBar: null, body: Center(child: VipBadge())),
        ),
      );

  testWidgets('shows for a VIP account', (tester) async {
    Get.put(GlobalSettingsProvider()).globalShowAds.value = false;

    await pump(tester);

    expect(find.text('VIP'), findsOneWidget);
  });

  testWidgets('renders nothing for a free account', (tester) async {
    Get.put(GlobalSettingsProvider()).globalShowAds.value = true;

    await pump(tester);

    expect(find.text('VIP'), findsNothing);
  });

  testWidgets('appears as soon as a purchase flips the flag', (tester) async {
    final settings = Get.put(GlobalSettingsProvider());
    settings.globalShowAds.value = true;

    await pump(tester);
    expect(find.text('VIP'), findsNothing);

    // What BillingService._verify triggers via loadMyDataFromServer().
    settings.globalShowAds.value = false;
    await tester.pump();

    expect(find.text('VIP'), findsOneWidget,
        reason: 'badge must react without an app restart');
  });

  testWidgets('renders nothing when settings are not registered yet',
      (tester) async {
    await pump(tester);

    expect(find.text('VIP'), findsNothing,
        reason: 'must not throw before InitialBinding has run');
  });
}
