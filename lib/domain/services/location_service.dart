import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';

enum LocationFetchStatus {
  ok,
  permissionDenied,
  unavailable,
}

class LocationFetchResult {
  const LocationFetchResult({
    required this.status,
    this.coordinate,
    this.speedMps,
    this.bearingDegrees,
    this.compassHeadingDegrees,
    this.accuracyMeters,
  });

  final LocationFetchStatus status;
  final LatLng? coordinate;
  final double? speedMps;
  final double? bearingDegrees;
  final double? compassHeadingDegrees;
  final double? accuracyMeters;
}

abstract class LocationService {
  const LocationService();

  Future<LocationFetchResult> getCurrentLocation();

  Future<void> startNavigationUpdates(
    void Function(LocationFetchResult update) onUpdate,
  ) async {}

  Future<void> stopNavigationUpdates() async {}
}

class MethodChannelLocationService extends LocationService {
  const MethodChannelLocationService();

  static const MethodChannel _channel = MethodChannel('com.sakaysaan/location');

  @override
  Future<void> startNavigationUpdates(
    void Function(LocationFetchResult update) onUpdate,
  ) async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onNavigationUpdate') {
        final raw = call.arguments;
        if (raw is Map) {
          onUpdate(_parseMap(Map<String, dynamic>.from(raw)));
        }
      }
    });
    try {
      await _channel.invokeMethod<void>('startNavigationUpdates');
    } on MissingPluginException {
      // Ignored in unit/widget test environments without platform channel.
    } on PlatformException {
      // Ignored if unavailable.
    }
  }

  @override
  Future<void> stopNavigationUpdates() async {
    _channel.setMethodCallHandler(null);
    try {
      await _channel.invokeMethod<void>('stopNavigationUpdates');
    } on MissingPluginException {
      // Ignored in test environment.
    } on PlatformException {
      // Ignored.
    }
  }

  @override
  Future<LocationFetchResult> getCurrentLocation() async {
    try {
      final response = await _channel.invokeMapMethod<String, dynamic>(
        'getCurrentLocation',
      );
      if (response == null) {
        return const LocationFetchResult(
          status: LocationFetchStatus.unavailable,
        );
      }
      return _parseMap(response);
    } on MissingPluginException {
      return const LocationFetchResult(
        status: LocationFetchStatus.unavailable,
      );
    } on PlatformException {
      return const LocationFetchResult(
        status: LocationFetchStatus.unavailable,
      );
    }
  }

  static LocationFetchResult _parseMap(Map<String, dynamic> response) {
    final status = response['status']?.toString();
    if (status == 'denied') {
      return const LocationFetchResult(
        status: LocationFetchStatus.permissionDenied,
      );
    }
    final compass = (response['compassHeading'] as num?)?.toDouble();
    if (status == 'ok') {
      final lat = (response['latitude'] as num?)?.toDouble();
      final lng = (response['longitude'] as num?)?.toDouble();
      final speed = (response['speedMps'] as num?)?.toDouble();
      final bearing = (response['bearing'] as num?)?.toDouble();
      final accuracy = (response['accuracy'] as num?)?.toDouble();
      return LocationFetchResult(
        status: LocationFetchStatus.ok,
        coordinate: (lat != null && lng != null) ? LatLng(lat, lng) : null,
        speedMps: speed,
        bearingDegrees: bearing,
        compassHeadingDegrees: compass,
        accuracyMeters: accuracy,
      );
    }
    return LocationFetchResult(
      status: LocationFetchStatus.unavailable,
      compassHeadingDegrees: compass,
    );
  }
}
