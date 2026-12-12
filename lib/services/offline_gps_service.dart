import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

class OfflineGpsFix {
  final double latitude;
  final double longitude;
  final double accuracyMeters;
  final String provider;
  final int timestampMs;
  final bool isFresh;

  const OfflineGpsFix({
    required this.latitude,
    required this.longitude,
    this.accuracyMeters = 0.0,
    this.provider = 'satellite_gps',
    required this.timestampMs,
    this.isFresh = true,
  });

  bool get isSatellite =>
      provider == 'satellite_gps' || provider == 'last_known_gps';

  String get providerLabel {
    switch (provider) {
      case 'satellite_gps':
        return 'Satellite GNSS (Live)';
      case 'last_known_gps':
        return 'Last Known GPS';
      case 'device_location':
        return 'Device Location';
      default:
        return 'Last Known Location';
    }
  }
}

class OfflineGpsException implements Exception {
  final String message;
  const OfflineGpsException(this.message);

  @override
  String toString() => message;
}

/// Captures offline device GPS fixes directly via native `com.bitmsg/offline_gps`
/// platform channels (`LocationManager.GPS_PROVIDER` on Android, `CoreLocation` on iOS).
class OfflineGpsService {
  static const MethodChannel _channel =
      MethodChannel('com.bitmsg/offline_gps');

  final Future<OfflineGpsFix> Function()? customCapture;

  const OfflineGpsService({this.customCapture});

  Future<OfflineGpsFix> captureCurrentFix() async {
    if (customCapture != null) {
      return await customCapture!();
    }

    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) {
      throw const OfflineGpsException(
        'Built-in satellite GPS requires Android or iOS mobile hardware. Enter checkpoint coordinates manually on desktop.',
      );
    }

    final status = await Permission.locationWhenInUse.request();
    if (!status.isGranted) {
      if (status.isPermanentlyDenied) {
        throw const OfflineGpsException(
          'Location permission is permanently denied. Enable Location for bitmsg in App Settings.',
        );
      }
      throw const OfflineGpsException(
        'Location permission denied. Grant permission to capture offline satellite GPS.',
      );
    }

    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'getCurrentLocation',
      );
      if (raw == null ||
          raw['latitude'] == null ||
          raw['longitude'] == null) {
        throw const OfflineGpsException(
          'Unable to obtain GPS fix. Move outdoors or enter coordinates manually.',
        );
      }
      return OfflineGpsFix(
        latitude: (raw['latitude'] as num).toDouble(),
        longitude: (raw['longitude'] as num).toDouble(),
        accuracyMeters: (raw['accuracy'] as num?)?.toDouble() ?? 0.0,
        provider: (raw['provider'] as String?) ?? 'satellite_gps',
        timestampMs: (raw['timestamp'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch,
        isFresh: (raw['isFresh'] as bool?) ?? true,
      );
    } on PlatformException catch (e) {
      throw OfflineGpsException(
        e.message ?? 'Offline GPS capture failed (${e.code}).',
      );
    }
  }
}
