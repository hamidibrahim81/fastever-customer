import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'startup_cache.dart';
import 'startup_result.dart';

class ProfileCheckService {
  final StartupCache cache;
  ProfileCheckService(this.cache);
  Future<StartupDestination> check() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return StartupDestination.home;
      if (await cache.profileComplete(user.uid)) return StartupDestination.home;
      final doc = await FirebaseFirestore.instance.collection('users').doc(user.uid)
        .get().timeout(const Duration(seconds: 3));
      if (FirebaseAuth.instance.currentUser?.uid != user.uid) return StartupDestination.home;
      final name = doc.data()?['name']?.toString().trim() ?? '';
      if (name.isEmpty) return StartupDestination.profile;
      await cache.saveProfile(user.uid).timeout(const Duration(seconds: 1), onTimeout: () {});
      return StartupDestination.home;
    } catch (_) { return StartupDestination.home; }
  }
}
