import 'package:flutter/material.dart';
class StartupErrorScreen extends StatelessWidget {
  final VoidCallback onRetry;
  const StartupErrorScreen({super.key, required this.onRetry});
  @override
  Widget build(BuildContext context) => Scaffold(backgroundColor: const Color(0xFFFFC400), body: SafeArea(child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.cloud_off, size: 64), const SizedBox(height: 16), const Text('Unable to start FASTever'), ElevatedButton(onPressed: onRetry, child: const Text('Retry'))]))));
}
