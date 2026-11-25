import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';

import '../../domain/services/trip_planner_service.dart';

/// Loads road-following jeepney route polylines exported from GPX tracks
/// (`assets/data/route_geometries.json`) so routing projects commuters directly
/// onto the actual highways where jeepneys pass.
class AssetRouteGeometryStore implements RouteGeometryStore {
  AssetRouteGeometryStore({
    this.assetPath = 'assets/data/route_geometries.json',
    Future<String> Function(String path)? loadString,
  }) : _loadString = loadString ?? rootBundle.loadString;

  final String assetPath;
  final Future<String> Function(String path) _loadString;

  Map<String, List<LatLng>>? _cache;

  @override
  Future<List<LatLng>> getRoutePolyline(String routeId) async {
    final map = await _loadAll();
    return map[routeId] ?? const [];
  }

  Future<Map<String, List<LatLng>>> _loadAll() async {
    if (_cache != null) return _cache!;
    try {
      final raw = await _loadString(assetPath);
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        _cache = const {};
        return _cache!;
      }
      final parsed = <String, List<LatLng>>{};
      for (final entry in decoded.entries) {
        final rawPoints = entry.value;
        if (rawPoints is! List) continue;
        final pts = <LatLng>[];
        for (final item in rawPoints) {
          if (item is List &&
              item.length >= 2 &&
              item[0] is num &&
              item[1] is num) {
            pts.add(
              LatLng((item[0] as num).toDouble(), (item[1] as num).toDouble()),
            );
          }
        }
        if (pts.length >= 2) {
          parsed[entry.key] = pts;
        }
      }
      _cache = parsed;
      return _cache!;
    } catch (_) {
      _cache = const {};
      return _cache!;
    }
  }
}

class InMemoryRouteGeometryStore implements RouteGeometryStore {
  const InMemoryRouteGeometryStore(this.geometries);

  final Map<String, List<LatLng>> geometries;

  @override
  Future<List<LatLng>> getRoutePolyline(String routeId) async {
    return geometries[routeId] ?? const [];
  }
}
