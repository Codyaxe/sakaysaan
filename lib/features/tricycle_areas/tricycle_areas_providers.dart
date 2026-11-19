import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/app_providers.dart';
import '../../domain/models/data_models.dart';

class TricycleSearchQueryNotifier extends Notifier<String> {
  @override
  String build() => '';

  void setQuery(String value) => state = value;
}

final tricycleSearchQueryProvider =
    NotifierProvider<TricycleSearchQueryNotifier, String>(
  TricycleSearchQueryNotifier.new,
);

final tricycleZonesProvider = FutureProvider<List<TricycleZone>>((ref) {
  final repo = ref.watch(transitRepositoryProvider);
  final query = ref.watch(tricycleSearchQueryProvider);
  return repo.getTricycleZones(query: query);
});

class TricycleZoneDetailData {
  const TricycleZoneDetailData({
    required this.zone,
    required this.coveredPlaces,
  });

  final TricycleZone zone;
  final List<Place> coveredPlaces;

  bool get hasSampleData =>
      zone.isSample || coveredPlaces.any((place) => place.isSample);
}

final tricycleZoneDetailProvider =
    FutureProvider.family<TricycleZoneDetailData?, String>((ref, zoneId) async {
  final repo = ref.watch(transitRepositoryProvider);
  final zone = await repo.getTricycleZoneById(zoneId);
  if (zone == null) return null;
  final places = await repo.getPlacesForTricycleZone(zoneId);
  return TricycleZoneDetailData(zone: zone, coveredPlaces: places);
});
