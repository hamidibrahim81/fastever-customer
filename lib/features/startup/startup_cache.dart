import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class StartupCache {
  static const key = 'fastever_force_update_config';
  static const stamp = 'fastever_force_update_config_timestamp';
  Future<Map<String, dynamic>?> readUpdate() async {
    try {
      final p = await SharedPreferences.getInstance().timeout(const Duration(seconds: 1));
      final time = p.getInt(stamp);
      if (time == null || DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(time)).abs() > const Duration(hours: 24)) return null;
      final raw = p.getString(key);
      if (raw == null) return null;
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) { return null; }
  }
  Future<void> saveUpdate(Map<String, dynamic> data) async {
    try {
      final p = await SharedPreferences.getInstance().timeout(const Duration(seconds: 1));
      await p.setString(key, jsonEncode(data));
      await p.setInt(stamp, DateTime.now().millisecondsSinceEpoch);
    } catch (_) {}
  }
  Future<bool> profileComplete(String uid) async {
    try { return (await SharedPreferences.getInstance().timeout(const Duration(seconds: 1))).getBool('profile_$uid') ?? false; }
    catch (_) { return false; }
  }
  Future<void> saveProfile(String uid) async {
    try { await (await SharedPreferences.getInstance().timeout(const Duration(seconds: 1))).setBool('profile_$uid', true); } catch (_) {}
  }
}
