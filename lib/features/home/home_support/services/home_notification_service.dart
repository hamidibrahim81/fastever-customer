part of '../../home_screen.dart';

extension _HomeNotificationService on _HomeScreenState {
  void _setupTokenListener() {
    _tokenSubscription = FirebaseMessaging.instance.onTokenRefresh.listen((newToken) async {
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .update({'fcmToken': newToken})
            .catchError((e) => debugPrint("Token infrastructure break: $e"));
      }
    });
  }

  void _subscribeToTopics() async {
    try {
      NotificationSettings settings = await FirebaseMessaging.instance
          .requestPermission();
      if (settings.authorizationStatus == AuthorizationStatus.authorized) {
        await FirebaseMessaging.instance.subscribeToTopic("offers");
        await FirebaseMessaging.instance.subscribeToTopic("all_users");
      }
    } catch (e) {
      debugPrint("Topic initialization failure: $e");
    }
  }

}
