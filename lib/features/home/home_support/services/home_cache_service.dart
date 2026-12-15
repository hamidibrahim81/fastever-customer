part of '../../home_screen.dart';

// Shared decode sizes and shallow status comparison. No persistent location cache.
class _HomeCacheService {
  static const int wideImageWidth = 1080;
  static bool sameStatuses(Map<String, dynamic> a, Map<String, dynamic> b) =>
      mapEquals(a, b);
}
