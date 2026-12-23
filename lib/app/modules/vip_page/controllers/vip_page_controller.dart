import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../controllers/billing_service.dart';
import '../../../data/global_settings_provider.dart';
import '../../../views/views/app_notice.dart';

class VipPageController extends GetxController {
  final BillingService billing = Get.find<BillingService>();
  final GlobalSettingsProvider _global = Get.find<GlobalSettingsProvider>();

  /// VIP = ad-free: the server derives showAds from proUntil, so this flips
  /// as soon as a verified purchase re-pulls the user.
  bool get isVipActive => _global.globalShowAds.value == false;

  Worker? _messageWorker;

  @override
  void onInit() {
    super.onInit();
    // Surface billing outcomes exactly once each.
    //
    // AppNotice, not Get.snackbar: with get 4.7.2 every Get.snackbar throws
    // "No Overlay widget found" and leaves a half-registered snackbar behind,
    // after which GetNavigation.back closes that snackbar and returns WITHOUT
    // popping the route — silently breaking Get.back() for the rest of the
    // session. The unlock dialog routes into this page, so that would strand
    // the user here.
    _messageWorker = ever<String?>(billing.lastMessage, (msg) {
      if (msg == null || msg.isEmpty) return;
      AppNotice.show(
        title: msg.startsWith('VIP active') ? 'You’re VIP!' : 'VIP',
        message: msg,
        icon: Icons.workspace_premium,
      );
      billing.lastMessage.value = null;
    });
  }

  @override
  void onClose() {
    _messageWorker?.dispose();
    super.onClose();
  }
}
