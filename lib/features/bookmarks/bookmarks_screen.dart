import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_strings.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/sample_data_banner.dart';
import '../../domain/models/data_models.dart';
import '../explore/explore_providers.dart';
import '../routes/route_detail_screen.dart';
import 'bookmarks_providers.dart';

/// Implements Figma nodes 21:595 (Bookmarks) and 26:208 (Empty Bookmarks).
class BookmarksScreen extends ConsumerWidget {
  const BookmarksScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bookmarks = ref.watch(bookmarksProvider);
    final savedTrips = ref.watch(savedTripsProvider);
    final hasSample =
        bookmarks.places.any((p) => p.isSample) ||
        bookmarks.routes.any((r) => r.isSample) ||
        savedTrips.any((t) => t.stops.any((s) => s.isSample));

    if (bookmarks.isEmpty && savedTrips.isEmpty) {
      return _EmptyBookmarksView(
        onFindPlace: () {
          ref.read(selectedTabProvider.notifier).setTab(0);
          ref.read(exploreUiProvider.notifier).openSearch();
        },
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark
        ? AppColors.darkTextPrimary
        : AppColors.textPrimary;
    final dimmerColor = isDark
        ? AppColors.darkDimmerText
        : AppColors.dimmerText;

    final showPlaces =
        bookmarks.filter == BookmarkFilter.all ||
        bookmarks.filter == BookmarkFilter.destinations;
    final showRoutes =
        bookmarks.filter == BookmarkFilter.all ||
        bookmarks.filter == BookmarkFilter.routes;

    final items = <_BookmarkCardItem>[
      if (showRoutes) ...savedTrips.map((t) => _BookmarkCardItem.trip(t)),
      if (showPlaces)
        ...bookmarks.places.map((p) => _BookmarkCardItem.place(p)),
      if (showRoutes)
        ...bookmarks.routes.map((r) => _BookmarkCardItem.route(r)),
    ];

    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SampleDataBanner(visible: hasSample),
          Padding(
            padding: const EdgeInsets.fromLTRB(30, 28, 30, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Bookmarks',
                  style: TextStyle(
                    fontSize: 32,
                    height: 40 / 32,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.32,
                    color: textColor,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'All your saved destination and routes are saved here.',
                  style: TextStyle(
                    fontSize: 14,
                    height: 20 / 14,
                    fontWeight: FontWeight.w500,
                    color: dimmerColor,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 10),
            child: Row(
              children: [
                for (final filter in BookmarkFilter.values) ...[
                  if (filter != BookmarkFilter.all) const SizedBox(width: 10),
                  _FilterChipButton(
                    label: filter.label,
                    selected: bookmarks.filter == filter,
                    onTap: () =>
                        ref.read(bookmarksProvider.notifier).setFilter(filter),
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Text(
                      AppStrings.noDataYet,
                      style: TextStyle(color: dimmerColor, fontSize: 16),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(30, 10, 30, 24),
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final item = items[index];
                      return _BookmarkTile(item: item);
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _EmptyBookmarksView extends StatelessWidget {
  const _EmptyBookmarksView({required this.onFindPlace});

  final VoidCallback onFindPlace;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark
        ? AppColors.darkTextPrimary
        : AppColors.textPrimary;

    return SafeArea(
      bottom: false,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 30),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.bookmark_border_rounded, size: 132, color: textColor),
              const SizedBox(height: 18),
              Text(
                'No Data Yet',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 32,
                  height: 40 / 32,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.32,
                  color: textColor,
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: 245,
                child: Text(
                  'Nothing to show here. Try searching for a place or route and save it to your bookmarks.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 16,
                    height: 20 / 16,
                    fontWeight: FontWeight.w500,
                    color: textColor,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: 223,
                height: 68,
                child: FilledButton.icon(
                  onPressed: onFindPlace,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(24),
                    ),
                  ),
                  icon: const Icon(Icons.search, size: 24),
                  label: const Text(
                    'Find a Place',
                    style: TextStyle(
                      fontSize: 20,
                      height: 28 / 20,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FilterChipButton extends StatelessWidget {
  const _FilterChipButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final inactiveBg = isDark ? AppColors.darkSurface : AppColors.surface;
    final inactiveText = isDark
        ? AppColors.darkTextPrimary
        : AppColors.textPrimary;

    return Material(
      color: selected ? AppColors.primary : inactiveBg,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 15),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              height: 15 / 14,
              fontWeight: FontWeight.w600,
              color: selected ? Colors.white : inactiveText,
            ),
          ),
        ),
      ),
    );
  }
}

class _BookmarkCardItem {
  const _BookmarkCardItem.place(this.place) : route = null, trip = null;
  const _BookmarkCardItem.route(this.route) : place = null, trip = null;
  const _BookmarkCardItem.trip(this.trip) : place = null, route = null;

  final Place? place;
  final JeepneyRoute? route;
  final SavedTrip? trip;
}

class _BookmarkTile extends ConsumerWidget {
  const _BookmarkTile({required this.item});

  final _BookmarkCardItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppColors.darkSurface : AppColors.surface;
    final textColor = isDark
        ? AppColors.darkTextPrimary
        : AppColors.textPrimary;
    final dimmerColor = isDark
        ? AppColors.darkDimmerText
        : AppColors.dimmerText;

    final isPlace = item.place != null;
    final isTrip = item.trip != null;
    final title = isTrip
        ? item.trip!.name
        : (isPlace ? item.place!.name : item.route!.code);
    final subtitle = isTrip
        ? 'Saved Route • ${item.trip!.stops.length} ${item.trip!.stops.length == 1 ? 'stop' : 'stops'} • ${item.trip!.totalDistanceKm.toStringAsFixed(1)} km'
        : (isPlace ? 'Saved Destination' : item.route!.name);
    final secondaryTag = isTrip
        ? item.trip!.stops.map((s) => s.name).join(' → ')
        : (isPlace ? null : item.route!.destination);

    return Material(
      color: cardBg,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () {
          if (item.trip != null) {
            ref.read(exploreUiProvider.notifier).loadSavedTrip(item.trip!);
            ref.read(selectedTabProvider.notifier).setTab(0);
          } else if (item.place != null) {
            ref.read(exploreUiProvider.notifier).selectPlace(item.place!);
            ref.read(selectedTabProvider.notifier).setTab(0);
          } else if (item.route != null) {
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => RouteDetailScreen(routeId: item.route!.id),
              ),
            );
          }
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Icon(
                isTrip
                    ? Icons.alt_route_rounded
                    : (isPlace
                          ? Icons.bookmark_outline_rounded
                          : Icons.directions_bus_filled_rounded),
                size: 32,
                color: isTrip ? AppColors.accent : AppColors.primary,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 20,
                        height: 24 / 20,
                        fontWeight: FontWeight.w600,
                        color: textColor,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        height: 18 / 14,
                        fontWeight: FontWeight.w500,
                        color: dimmerColor,
                      ),
                    ),
                    if (secondaryTag != null)
                      Text(
                        secondaryTag,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          height: 18 / 14,
                          fontWeight: FontWeight.w500,
                          color: AppColors.accent,
                        ),
                      ),
                  ],
                ),
              ),
              if (isTrip)
                IconButton(
                  tooltip: 'Delete saved route',
                  onPressed: () => ref
                      .read(savedTripsProvider.notifier)
                      .deleteTrip(item.trip!.id),
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: 22,
                    color: dimmerColor,
                  ),
                ),
              Icon(Icons.chevron_right_rounded, size: 28, color: textColor),
            ],
          ),
        ),
      ),
    );
  }
}
