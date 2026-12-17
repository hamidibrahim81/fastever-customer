import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'startup_cache.dart';
import 'startup_result.dart';

class AppUpdateService {
  final StartupCache cache;
  AppUpdateService(this.cache);
  Future<int> installedBuild() async {
    try { return int.tryParse((await PackageInfo.fromPlatform().timeout(const Duration(seconds: 3))).buildNumber) ?? 0; }
    catch (_) { return 0; }
  }
  Future<Map<String, dynamic>> serverConfig() async {
    final doc = await FirebaseFirestore.instance.collection('app_config')
      .doc(' customer_app').get(const GetOptions(source: Source.server))
      .timeout(const Duration(seconds: 10));
    final data = doc.data() ?? <String, dynamic>{};
    await cache.saveUpdate(data).timeout(const Duration(seconds: 1), onTimeout: () {});
    return data;
  }
  UpdateRequirement? evaluate(int build, Map<String, dynamic>? data) {
    if (build <= 0 || data == null || data['forceUpdate'] != true) return null;
    final raw = data[Platform.isIOS ? 'iosMinimumBuildNumber' : 'androidMinimumBuildNumber'];
    final minimum = raw is num && raw.isFinite ? raw.toInt() : int.tryParse('$raw') ?? 0;
    if (minimum <= 0 || build >= minimum) return null;
    return UpdateRequirement(title: data['updateTitle']?.toString() ?? 'Update Required',
      message: data['updateMessage']?.toString() ?? 'Please update FASTever to continue.',
      playStoreUrl: data['playStoreUrl']?.toString() ?? '', appStoreUrl: data['appStoreUrl']?.toString() ?? '');
  }
}
