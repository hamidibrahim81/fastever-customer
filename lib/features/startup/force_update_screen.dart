import 'dart:io';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
class ForceUpdateScreen extends StatelessWidget {
  final String title;
  final String message;
  final String playStoreUrl;
  final String appStoreUrl;

  const ForceUpdateScreen({
    super.key,
    required this.title,
    required this.message,
    required this.playStoreUrl,
    required this.appStoreUrl,
  });

  void _showStoreError(BuildContext context) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Unable to open the app store. Please try again.'),
      ),
    );
  }

  Future<void> _openStore(BuildContext context) async {
    final url = Platform.isIOS
        ? appStoreUrl
        : playStoreUrl;

    if (url.isEmpty) {
      debugPrint(
        'FASTever force update: Store URL is empty.',
      );

      _showStoreError(context);
      return;
    }

    final uri = Uri.tryParse(url);

    if (uri == null ||
        (uri.scheme != 'https' &&
            uri.scheme != 'market')) {
      debugPrint(
        'FASTever force update: Invalid store URL.',
      );

      _showStoreError(context);
      return;
    }

    try {
      final opened = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );

      if (!opened) {
        debugPrint(
          'FASTever: Could not open application store.',
        );
        _showStoreError(context);
      }
    } catch (e) {
      debugPrint(
        'FASTever store opening error: $e',
      );
      _showStoreError(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: const Color(0xFFFFC400),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.system_update_alt,
                      size: 70,
                      color: Colors.black,
                    ),

                    const SizedBox(height: 20),

                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),

                    const SizedBox(height: 12),

                    Text(
                      message,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 15,
                        color: Colors.black54,
                      ),
                    ),

                    const SizedBox(height: 24),

                    ElevatedButton(
                      onPressed: () => _openStore(context),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.black,
                        foregroundColor:
                            const Color(0xFFFFC400),
                        minimumSize: const Size(
                          double.infinity,
                          52,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(14),
                        ),
                      ),
                      child: const Text(
                        'Update Now',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ======================================================
// FORCE UPDATE CHECK FALLBACK SCREEN
