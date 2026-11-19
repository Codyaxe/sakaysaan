import '../models/data_models.dart';

abstract interface class TransitRepository {
  Future<DataMeta?> getMeta();
  Future<List<Place>> getPlaces();
  Future<List<JeepneyRoute>> getJeepneyRoutes({String? query});
  Future<JeepneyRoute?> getJeepneyRouteById(String routeId);
  Future<List<RouteStop>> getRouteStops(String routeId);
  Future<List<TricycleZone>> getTricycleZones({String? query});
  Future<TricycleZone?> getTricycleZoneById(String zoneId);
  Future<List<Place>> getPlacesForTricycleZone(String zoneId);
  Future<FixedFare?> getFixedFare({
    required TransportMode mode,
    required String originPlaceId,
    required String destinationPlaceId,
  });
  Future<FareRule?> getActiveFareRule(TransportMode mode);
  Future<TravelTimeRule?> getTravelTimeRule(TransportMode mode);
  Future<List<FareHistoryItem>> getFareHistoryNewestFirst();
  Future<DataStatusSummary> getDataStatusSummary();
}
