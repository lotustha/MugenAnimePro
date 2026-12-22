import 'dart:async';

import 'package:suraj_anime/app/utils/device_lock.dart';

/// The phone's lock for widget tests: answers [answer] and counts what was
/// asked of it. Install with `DeviceLock.debugInstance = FakeDeviceLock(...)`
/// and put `null` back in tearDown.
class FakeDeviceLock extends DeviceLock {
  FakeDeviceLock(this.answer) : super(supported: false);

  /// What the next prompt answers.
  DeviceLockResult answer;

  /// When set, a prompt waits for this before answering [answer].
  Completer<void>? hold;

  int prompts = 0;
  int settingsOpened = 0;
  String? lastTitle;
  String? lastSubtitle;

  @override
  Future<DeviceLockResult> authenticate({
    required String title,
    String? subtitle,
  }) async {
    prompts++;
    lastTitle = title;
    lastSubtitle = subtitle;
    await hold?.future;
    return answer;
  }

  @override
  Future<bool> isDeviceSecure() async => answer != DeviceLockResult.noLock;

  @override
  Future<bool> openSecuritySettings() async {
    settingsOpened++;
    return true;
  }
}
