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
  });

  final LocationFetchStatus status;
  final LatLng? coordinate;
}

abstract interface class LocationService {
  Future<LocationFetchResult> getCurrentLocation();
}

class MethodChannelLocationService implements LocationService {
  const MethodChannelLocationService();

  static const MethodChannel _channel = MethodChannel('com.sakaysaan/location');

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
      final status = response['status']?.toString();
      if (status == 'denied') {
        return const LocationFetchResult(
          status: LocationFetchStatus.permissionDenied,
        );
      }
      if (status == 'ok') {
        final lat = (response['latitude'] as num?)?.toDouble();
        final lng = (response['longitude'] as num?)?.toDouble();
        if (lat != null && lng != null) {
          return LocationFetchResult(
            status: LocationFetchStatus.ok,
            coordinate: LatLng(lat, lng),
          );
        }
      }
      return const LocationFetchResult(
        status: LocationFetchStatus.unavailable,
      );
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
}
