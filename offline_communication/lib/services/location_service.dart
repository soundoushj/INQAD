import 'dart:async';

import 'package:geolocator/geolocator.dart';

class LocationResult {
  const LocationResult(this.latitude, this.longitude, this.message);

  const LocationResult.unavailable(this.message)
      : latitude = null,
        longitude = null;

  final double? latitude;
  final double? longitude;
  final String message;
}

class LocationService {
  /// Never throws: a missing location must not block an SOS.
  static Future<LocationResult> current() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return const LocationResult.unavailable('Location is turned off');
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return const LocationResult.unavailable('Location permission denied');
      }

      try {
        // LocationManager uses the GPS chip directly, which suits offline use.
        final position = await Geolocator.getCurrentPosition(
          locationSettings: AndroidSettings(
            accuracy: LocationAccuracy.high,
            forceLocationManager: true,
            timeLimit: const Duration(seconds: 30),
          ),
        );
        return LocationResult(position.latitude, position.longitude,
            'GPS ok, accuracy ${position.accuracy.round()} m');
      } on TimeoutException {
        // Only accept a recent position: an old one could mislead rescuers.
        final last = await Geolocator.getLastKnownPosition(
            forceAndroidLocationManager: true);
        if (last != null) {
          final age = DateTime.now().difference(last.timestamp);
          if (age < const Duration(minutes: 10)) {
            return LocationResult(last.latitude, last.longitude,
                'Last known position, ${age.inMinutes} min old');
          }
        }
        return const LocationResult.unavailable('No GPS signal');
      }
    } catch (e) {
      return LocationResult.unavailable('GPS error: $e');
    }
  }
}
