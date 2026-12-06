import 'package:geolocator/geolocator.dart';

/// Foreground location fix captured for an environmental hazard draft.
class LocationFix {
  const LocationFix({
    required this.latitude,
    required this.longitude,
    this.accuracyM,
    this.source = 'gps',
  });

  final double latitude;
  final double longitude;
  final double? accuracyM;
  final String source;
}

/// Abstraction for foreground-only location acquisition.
abstract class LocationService {
  Future<LocationFix?> getCurrentLocation();
}

/// Foreground-only `geolocator` implementation. Never invents coordinates.
class GeolocatorLocationService implements LocationService {
  const GeolocatorLocationService();

  @override
  Future<LocationFix?> getCurrentLocation() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return null;

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return null;
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );

      if (!position.latitude.isFinite || !position.longitude.isFinite) {
        return null;
      }

      return LocationFix(
        latitude: position.latitude,
        longitude: position.longitude,
        accuracyM: position.accuracy.isFinite ? position.accuracy : null,
        source: 'gps',
      );
    } catch (_) {
      return null;
    }
  }
}
