enum StartupDestination { home, profile }

class UpdateRequirement {
  final String title, message, playStoreUrl, appStoreUrl;
  const UpdateRequirement({required this.title, required this.message,
    required this.playStoreUrl, required this.appStoreUrl});
}
