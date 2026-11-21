import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/app_providers.dart';
import '../../domain/models/data_models.dart';

enum BookmarkFilter {
  all('All'),
  destinations('Destinations'),
  routes('Routes');

  const BookmarkFilter(this.label);

  final String label;
}

class BookmarksState {
  const BookmarksState({
    this.places = const [],
    this.routes = const [],
    this.filter = BookmarkFilter.all,
  });

  final List<Place> places;
  final List<JeepneyRoute> routes;
  final BookmarkFilter filter;

  bool get isEmpty => places.isEmpty && routes.isEmpty;

  bool containsPlace(String placeId) => places.any((p) => p.id == placeId);

  bool containsRoute(String routeId) => routes.any((r) => r.id == routeId);

  BookmarksState copyWith({
    List<Place>? places,
    List<JeepneyRoute>? routes,
    BookmarkFilter? filter,
  }) {
    return BookmarksState(
      places: places ?? this.places,
      routes: routes ?? this.routes,
      filter: filter ?? this.filter,
    );
  }
}

class BookmarksNotifier extends Notifier<BookmarksState> {
  @override
  BookmarksState build() => const BookmarksState();

  void setFilter(BookmarkFilter filter) {
    state = state.copyWith(filter: filter);
  }

  void togglePlace(Place place) {
    if (state.containsPlace(place.id)) {
      state = state.copyWith(
        places: state.places.where((p) => p.id != place.id).toList(),
      );
    } else {
      state = state.copyWith(places: [...state.places, place]);
    }
  }

  void toggleRoute(JeepneyRoute route) {
    if (state.containsRoute(route.id)) {
      state = state.copyWith(
        routes: state.routes.where((r) => r.id != route.id).toList(),
      );
    } else {
      state = state.copyWith(routes: [...state.routes, route]);
    }
  }
}

final bookmarksProvider = NotifierProvider<BookmarksNotifier, BookmarksState>(
  BookmarksNotifier.new,
);

class SavedTripsNotifier extends Notifier<List<SavedTrip>> {
  bool _loaded = false;

  @override
  List<SavedTrip> build() {
    if (!_loaded) {
      _loaded = true;
      Future.microtask(reload);
    }
    return const [];
  }

  Future<void> reload() async {
    final trips = await ref.read(savedTripStoreProvider).getAll();
    state = trips;
  }

  Future<SavedTrip?> findByName(String name) async {
    final target = name.trim().toLowerCase();
    for (final trip in state) {
      if (trip.name.trim().toLowerCase() == target) return trip;
    }
    return ref.read(savedTripStoreProvider).findByName(name);
  }

  String makeUniqueName(String baseName) {
    final trimmed = baseName.trim();
    var suffix = 2;
    while (state.any(
      (t) => t.name.trim().toLowerCase() == '$trimmed ($suffix)'.toLowerCase(),
    )) {
      suffix++;
    }
    return '$trimmed ($suffix)';
  }

  Future<SavedTrip> saveTrip({
    required SavedTrip trip,
    SavedTrip? replaceExisting,
  }) async {
    final toSave = replaceExisting != null
        ? SavedTrip(
            id: replaceExisting.id,
            name: replaceExisting.name,
            originName: trip.originName,
            originLatitude: trip.originLatitude,
            originLongitude: trip.originLongitude,
            stops: trip.stops,
            createdAt: replaceExisting.createdAt,
            updatedAt: trip.updatedAt,
          )
        : trip;
    await ref.read(savedTripStoreProvider).upsert(toSave);
    state = [
      toSave,
      ...state.where((t) => t.id != toSave.id),
    ];
    return toSave;
  }

  Future<void> deleteTrip(String id) async {
    await ref.read(savedTripStoreProvider).deleteById(id);
    state = state.where((t) => t.id != id).toList();
  }
}

final savedTripsProvider = NotifierProvider<SavedTripsNotifier, List<SavedTrip>>(
  SavedTripsNotifier.new,
);
