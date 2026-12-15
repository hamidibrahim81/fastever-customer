import 'dart:async';
import 'package:flutter/material.dart';
import '../home/home_screen.dart';
import '../profile/profile_screen.dart';
import 'startup_controller.dart';
import 'startup_result.dart';
import 'force_update_screen.dart';
import 'startup_error_screen.dart';

class StartupGate extends StatefulWidget {
  final bool afterLogin;
  const StartupGate({super.key, this.afterLogin = false});
  @override State<StartupGate> createState() => _StartupGateState();
}
class _StartupGateState extends State<StartupGate> {
  late Future<StartupDestination> _future;
  @override void initState() { super.initState(); _start(); }
  void _start() { _future = StartupController.instance.prepareProfile(fresh: widget.afterLogin); }
  @override Widget build(BuildContext context) => FutureBuilder<StartupDestination>(future: _future, builder: (context, snapshot) {
    if (snapshot.hasError) return StartupErrorScreen(onRetry: () => setState(() { _future = StartupController.instance.prepareProfile(fresh: true); }));
    if (!snapshot.hasData) return const Scaffold(backgroundColor: Color(0xFFFFC400), body: Center(child: CircularProgressIndicator(color: Colors.black)));
    return snapshot.data == StartupDestination.profile ? const ProfileScreen() : const HomeScreen();
  });
}

// Keeps the existing Navigator mounted underneath the mandatory update UI.
class GlobalUpdateGate extends StatefulWidget {
  final Widget child;
  const GlobalUpdateGate({super.key, required this.child});
  @override State<GlobalUpdateGate> createState() => _GlobalUpdateGateState();
}
class _GlobalUpdateGateState extends State<GlobalUpdateGate> with WidgetsBindingObserver {
  final controller = StartupController.instance;
  @override void initState() { super.initState(); WidgetsBinding.instance.addObserver(this); }
  @override void dispose() { WidgetsBinding.instance.removeObserver(this); super.dispose(); }
  @override void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && controller.splashFinished) unawaited(controller.refreshUpdate());
  }
  @override Widget build(BuildContext context) => ListenableBuilder(listenable: controller, builder: (context, _) {
    final r = controller.requirement;
    final blocked = controller.splashFinished && r != null;
    return Stack(fit: StackFit.expand, children: [
      Offstage(offstage: blocked, child: TickerMode(enabled: !blocked, child: widget.child)),
      if (blocked) ForceUpdateScreen(title: r!.title, message: r.message, playStoreUrl: r.playStoreUrl, appStoreUrl: r.appStoreUrl),
    ]);
  });
}
