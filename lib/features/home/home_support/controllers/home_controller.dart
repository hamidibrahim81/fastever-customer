part of '../../home_screen.dart';

extension _HomeController on _HomeScreenState {
  Future<void> _handleHomeBackPress() async {
    if (!mounted || _exitDialogOpen) return;
    final now = DateTime.now();
    final previous = _lastBackPressedAt;
    if (previous == null || now.difference(previous) > const Duration(seconds: 2)) {
      _lastBackPressedAt = now;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(
          content: Text('Press back again to exit'),
          duration: Duration(seconds: 2),
        ));
      return;
    }

    _lastBackPressedAt = null;
    _exitDialogOpen = true;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    try {
      final shouldExit = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Exit FASTever?'),
          content: const Text('Are you sure you want to quit the app?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('No'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Yes'),
            ),
          ],
        ),
      );
      if (shouldExit == true && mounted) {
        await SystemNavigator.pop();
      }
    } finally {
      _exitDialogOpen = false;
    }
  }

  Future<void> _openFoodHome(FoodHomeScreen screen) async {
    if (!mounted || _openingFoodHome) return;
    _openingFoodHome = true;
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => FoodHomeTransition(child: screen),
        ),
      );
    } finally {
      _openingFoodHome = false;
    }
  }

  void _handleServiceTap(
    String serviceKey,
    String serviceTitle,
    Widget? screen, {
    bool requiresAuth = true,
  }) {
    if (requiresAuth &&
        !requireLoginGlobal("Please login to access $serviceTitle")) {
      return;
    }

    final isAvailable = _serviceStatuses[serviceKey] != false;

    if (!isAvailable) {
      _showMaintenanceDialog(serviceTitle);
      return;
    }

    if (serviceKey == 'food_delivery' && screen is FoodHomeScreen) {
      unawaited(_openFoodHome(screen));
      return;
    }

    if (screen != null) {
      GlobalLoader.run(
        duration: const Duration(milliseconds: 1800),
        task: () async {
          if (mounted) {
            Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
          }
        },
      );
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text("$serviceTitle coming soon!")));
    }
  }

  void _showMaintenanceDialog(String serviceTitle) {
    showServiceComingSoonDialog(context, serviceTitle);
  }

  Future<void> _launchURL(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !['https', 'http'].contains(uri.scheme)) return;
    try {
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw StateError('Unable to launch URL');
      }
    } catch (error) {
      debugPrint('Link launch failed: $error');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open link')),
        );
      }
    }
  }

  bool get _isLoggedIn => FirebaseAuth.instance.currentUser != null;

  void _goToLogin() {
    GlobalLoader.run(
      duration: const Duration(milliseconds: 1800),
      task: () async {
        if (mounted) {
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(builder: (_) => const LoginScreen()),
          );
        }
      },
    );
  }

  Future<void> _logout() async {
    await FirebaseAuth.instance.signOut();
    if (!mounted) return;
    GlobalLoader.run(
      duration: const Duration(milliseconds: 1800),
      task: () async {
        if (mounted) {
          Navigator.of(context).pushAndRemoveUntil(
            MaterialPageRoute(builder: (_) => const HomeScreen()),
            (r) => false,
          );
        }
      },
    );
  }

  Future<void> _deleteAccount() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || !mounted) return;
    bool deleting = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          title: const Text('Delete Account',
              style: TextStyle(fontWeight: FontWeight.bold,
                  color: AppColors.primary)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (deleting) ...[
                const CircularProgressIndicator(color: AppColors.accent),
                const SizedBox(height: 16),
                const Text('Deleting your account...'),
              ] else
                const Text('Are you sure you want to delete your account? '
                    'This action is permanent and cannot be undone.'),
            ],
          ),
          actions: deleting ? null : [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () async {
                if (deleting) return;
                setDialogState(() => deleting = true);
                try {
                  final uid = user.uid;
                  // Delete Auth FIRST: if Firebase requires recent login,
                  // the Firestore profile remains intact for a retry.
                  await user.delete();

                  // After Auth deletion, Firestore rules may deny this write.
                  // A trusted backend cleanup (Auth onDelete / callable) is
                  // needed for guaranteed removal of all related user data.
                  bool profileCleaned = false;
                  try {
                    await FirebaseFirestore.instance
                        .collection('users').doc(uid).delete();
                    profileCleaned = true;
                  } catch (cleanupError) {
                    debugPrint('Account deleted; profile cleanup pending: '
                        '$cleanupError');
                  }

                  if (!dialogContext.mounted) return;
                  Navigator.of(dialogContext).pop();
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text(profileCleaned
                        ? 'Account deleted successfully.'
                        : 'Login account deleted. Profile data cleanup '
                          'requires support; please contact FASTever.'),
                  ));
                  Navigator.of(context).pushAndRemoveUntil(
                    MaterialPageRoute(builder: (_) => const HomeScreen()),
                    (route) => false,
                  );
                } on FirebaseAuthException catch (e) {
                  if (!dialogContext.mounted) return;
                  setDialogState(() => deleting = false);
                  ScaffoldMessenger.of(dialogContext).showSnackBar(SnackBar(
                    content: Text(e.code == 'requires-recent-login'
                        ? 'For security, please log in again before '
                          'deleting your account.'
                        : 'Could not delete account: ${e.message ?? e.code}'),
                  ));
                } catch (e) {
                  debugPrint('Account deletion failed: $e');
                  if (!dialogContext.mounted) return;
                  setDialogState(() => deleting = false);
                  ScaffoldMessenger.of(dialogContext).showSnackBar(
                    const SnackBar(content: Text(
                        'Unable to delete account. Please try again.')),
                  );
                }
              },
              child: const Text('DELETE ACCOUNT',
                  style: TextStyle(color: AppColors.accent,
                      fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

}
