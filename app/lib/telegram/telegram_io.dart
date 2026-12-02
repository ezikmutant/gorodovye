// Телеграм на телефоне: его нет. См. `telegram.dart`.

import 'package:flutter/widgets.dart';

abstract final class Telegram {
  static bool get inside => false;

  static void setBack(bool visible, VoidCallback onTap) {}

  static bool openLink(Uri uri) => false;

  static bool get cloudReady => false;

  static Future<Map<String, String>?> cloudReadAll() async => null;

  static Future<bool> cloudSet(String key, String value) async => false;

  static Future<bool> cloudRemove(String key) async => false;

  static Future<String> locationState() async => 'none';

  static Future<(double, double, double)?> locationGet() async => null;

  static void locationSettings() {}
}
