import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';

import '../../domain/services/trip_planner_service.dart';

/// Loads road-following jeepney route polylines exported from GPX tracks
/// (`assets/data/route_geometries.json`) so routing projects commuters directly
/// onto the actual highways where jeepneys pass.
class AssetRouteGeometryStore
    implements RouteGeometryStore, MultiSegmentRouteGeometryStore {
  AssetRouteGeometryStore({
    this.assetPath = 'assets/data/route_geometries.json',
    Future<String> Function(String path)? loadString,
  }) : _loadString = loadString ?? rootBundle.loadString;

  final String assetPath;
  final Future<String> Function(String path) _loadString;

  Map<String, List<List<LatLng>>>? _cache;

  @override
  Future<List<LatLng>> getRoutePolyline(String routeId) async {
    final segments = await getRouteSegments(routeId);
    if (segments.isEmpty) return const [];
    if (segments.length == 1) return segments.first;
    return [for (final s in segments) ...s];
  }

  @override
  Future<List<List<LatLng>>> getRouteSegments(String routeId) async {
    final map = await _loadAll();
    return map[routeId] ?? const [];
  }

  static List<LatLng> _parsePointList(List<dynamic> rawPoints) {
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
    return pts;
  }

  Future<Map<String, List<List<LatLng>>>> _loadAll() async {
    if (_cache != null) return _cache!;
    try {
      final raw = await _loadString(assetPath);
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        _cache = const {};
        return _cache!;
      }
      final parsed = <String, List<List<LatLng>>>{};
      for (final entry in decoded.entries) {
        final rawValue = entry.value;
        if (rawValue is! List || rawValue.isEmpty) continue;
        final first = rawValue.first;
        final segments = <List<LatLng>>[];
        if (first is List && first.isNotEmpty && first.first is List) {
          for (final rawSeg in rawValue) {
            if (rawSeg is! List) continue;
            final pts = _parsePointList(rawSeg);
            if (pts.length >= 2) segments.add(pts);
          }
        } else {
          final pts = _parsePointList(rawValue);
          if (pts.length >= 2) segments.add(pts);
        }
        if (segments.isNotEmpty) {
          parsed[entry.key] = segments;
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
