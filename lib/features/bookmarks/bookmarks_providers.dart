import 'package:flutter_riverpod/flutter_riverpod.dart';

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
