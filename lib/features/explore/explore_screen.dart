import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_strings.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/figma_icons.dart';
import '../../core/widgets/sample_data_banner.dart';
import '../../domain/models/data_models.dart';
import '../assistant/assistant_providers.dart';
import '../bookmarks/bookmarks_providers.dart';
import '../fare_estimator/fare_estimator_screen.dart';
import '../routes/route_detail_screen.dart';
import '../routes/routes_providers.dart';
import 'explore_providers.dart';

/// Implements Figma nodes:
/// - 17:35 (SakaySaan Explore Default)
/// - 58:80 (SakaySaan Explore - Search)
/// - 21:949 (SakaySaan Explore - Destination Selected)
/// - 45:17 (SakaySaan Explore - Navigation Preview)
/// - 21:344 (SakaySaan AI Assistant Open)
class ExploreScreen extends ConsumerStatefulWidget {
  const ExploreScreen({super.key});

  @override
  ConsumerState<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends ConsumerState<ExploreScreen> {
  final _searchController = TextEditingController();
  final _aiInputController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    _aiInputController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final uiState = ref.watch(exploreUiProvider);
    final placesAsync = ref.watch(placesProvider);
    final routesAsync = ref.watch(jeepneyRoutesProvider);
    final metaAsync = ref.watch(metaProvider);
    final places = placesAsync.value ?? const <Place>[];
    final routes = routesAsync.value ?? const <JeepneyRoute>[];
    final hasSample =
        (metaAsync.value?.isSample ?? false) ||
        places.any((p) => p.isSample) ||
        routes.any((r) => r.isSample);

    final isBottomSheetOpen =
        uiState.sheetMode == ExploreSheetMode.destinationSelected ||
        uiState.sheetMode == ExploreSheetMode.navigationPreview;

    return Stack(
      children: [
        // Background map visual from Figma (node 21:107)
        Positioned.fill(
          child: GestureDetector(
            onTap: () {
              if (uiState.sheetMode == ExploreSheetMode.search) {
                ref.read(exploreUiProvider.notifier).closeOverlay();
              }
            },
            child: Image.asset(
              'assets/images/explore_map_bg.png',
              fit: BoxFit.cover,
            ),
          ),
        ),

        // Interactive place markers from SQLite (no hardcoded locations)
        if (places.isNotEmpty)
          ...places.indexed.map((entry) {
            final idx = entry.$1;
            final place = entry.$2;
            final isSelected = uiState.selectedPlace?.id == place.id;
            final topOffset = 185.0 + (idx % 3) * 90.0;
            final leftOffset = 58.0 + ((idx * 95) % 210);
            return Positioned(
              top: topOffset,
              left: leftOffset,
              child: GestureDetector(
                onTap: () =>
                    ref.read(exploreUiProvider.notifier).selectPlace(place),
                child: _MapPlaceMarker(
                  label: place.name,
                  selected: isSelected,
                ),
              ),
            );
          }),

        // Top Sample Banner + Floating Search Bar + Search Dropdown
        SafeArea(
          bottom: false,
          child: Column(
            children: [
              SampleDataBanner(visible: hasSample),
              const SizedBox(height: 16),
              Center(
                child: uiState.sheetMode == ExploreSheetMode.search
                    ? _ActiveSearchBar(
                        controller: _searchController,
                        onBack: () {
                          _searchController.clear();
                          ref.read(exploreUiProvider.notifier).closeOverlay();
                        },
                        onChanged: (value) => ref
                            .read(exploreUiProvider.notifier)
                            .setSearchQuery(value),
                        onClear: () {
                          _searchController.clear();
                          ref
                              .read(exploreUiProvider.notifier)
                              .setSearchQuery('');
                        },
                      )
                    : _IdleSearchBar(
                        onTap: () {
                          _searchController.text = uiState.searchQuery;
                          ref.read(exploreUiProvider.notifier).openSearch();
                        },
                      ),
              ),
              if (uiState.sheetMode == ExploreSheetMode.search) ...[
                const SizedBox(height: 6),
                Flexible(
                  child: _SearchDropdownMenu(
                    query: uiState.searchQuery,
                    places: places,
                    recentSearches: uiState.recentSearches,
                    routes: routes,
                    onSelectPlace: (place) {
                      _searchController.clear();
                      ref.read(exploreUiProvider.notifier).selectPlace(place);
                    },
                    onSelectRoute: (route) {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => RouteDetailScreen(routeId: route.id),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ),

        // Floating GPS & Ask AI buttons (reposition smoothly above bottom sheets)
        if (uiState.sheetMode != ExploreSheetMode.aiAssistant)
          Positioned(
            right: 15,
            bottom: isBottomSheetOpen ? 346 : 60,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _FloatingCircleButton(
                  tooltip: 'Recenter map',
                  backgroundColor: AppColors.background,
                  borderColor: AppColors.stroke,
                  onTap: () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Interactive OSM map & GPS will be enabled in Phase 2.',
                        ),
                        duration: Duration(seconds: 2),
                      ),
                    );
                  },
                  child: const Icon(
                    Icons.gps_fixed,
                    size: 28,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 16),
                _FloatingCircleButton(
                  tooltip: 'Ask SakaySaan AI',
                  backgroundColor: AppColors.primary,
                  onTap: () =>
                      ref.read(exploreUiProvider.notifier).openAiAssistant(),
                  child: const AiSparkleIcon(size: 27, color: Colors.white),
                ),
              ],
            ),
          ),

        // Bottom Sheet: Destination Selected (21:949)
        if (uiState.sheetMode == ExploreSheetMode.destinationSelected &&
            uiState.selectedPlace != null)
          Align(
            alignment: Alignment.bottomCenter,
            child: _DestinationSelectedSheet(
              place: uiState.selectedPlace!,
              optionMode: uiState.optionMode,
              onSelectMode: (m) =>
                  ref.read(exploreUiProvider.notifier).setOptionMode(m),
              onClose: () =>
                  ref.read(exploreUiProvider.notifier).closeOverlay(),
              onCreateStop: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => Scaffold(
                      appBar: AppBar(title: const Text('Fare Estimator')),
                      body: const FareEstimatorScreen(),
                    ),
                  ),
                );
              },
              onNavigate: () =>
                  ref.read(exploreUiProvider.notifier).openNavigationPreview(),
            ),
          ),

        // Bottom Sheet: Navigation Preview (45:17)
        if (uiState.sheetMode == ExploreSheetMode.navigationPreview &&
            uiState.selectedPlace != null)
          Align(
            alignment: Alignment.bottomCenter,
            child: _NavigationPreviewSheet(
              places: places,
              onClose: () =>
                  ref.read(exploreUiProvider.notifier).closeOverlay(),
              onPickOrigin: (place) =>
                  ref.read(exploreUiProvider.notifier).setOriginPlace(place),
              onStartNavigation: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => Scaffold(
                      appBar: AppBar(title: const Text('Fare & Trip Details')),
                      body: const FareEstimatorScreen(),
                    ),
                  ),
                );
              },
            ),
          ),

        // Bottom Sheet: SakaySaan AI Assistant Open (21:344)
        if (uiState.sheetMode == ExploreSheetMode.aiAssistant)
          Align(
            alignment: Alignment.bottomCenter,
            child: _AiAssistantSheet(
              controller: _aiInputController,
              onClose: () =>
                  ref.read(exploreUiProvider.notifier).closeOverlay(),
            ),
          ),
      ],
    );
  }
}

class _MapPlaceMarker extends StatelessWidget {
  const _MapPlaceMarker({
    required this.label,
    required this.selected,
  });

  final String label;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: selected ? AppColors.primary : const Color(0xFF009999),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2.5),
            boxShadow: AppColors.searchShadow,
          ),
          child: const Icon(
            Icons.bookmark,
            size: 16,
            color: Colors.white,
          ),
        ),
        const SizedBox(height: 3),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}

class _IdleSearchBar extends StatelessWidget {
  const _IdleSearchBar({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minWidth: 265, maxWidth: 320),
        margin: const EdgeInsets.symmetric(horizontal: 24),
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        decoration: BoxDecoration(
          color: AppColors.background,
          borderRadius: BorderRadius.circular(25),
          border: Border.all(color: AppColors.stroke),
          boxShadow: AppColors.searchShadow,
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.search,
              size: 24,
              color: AppColors.textSecondary65,
            ),
            SizedBox(width: 6),
            Flexible(
              child: Text(
                'Where do you want to go?',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  height: 20 / 16,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textSecondary65,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActiveSearchBar extends StatelessWidget {
  const _ActiveSearchBar({
    required this.controller,
    required this.onBack,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final VoidCallback onBack;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 299,
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(25),
        border: Border.all(color: AppColors.stroke),
        boxShadow: AppColors.searchShadow,
      ),
      child: Row(
        children: [
          IconButton(
            onPressed: onBack,
            icon: const Icon(Icons.arrow_back, size: 20),
            color: AppColors.textPrimary,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          ),
          Expanded(
            child: TextField(
              controller: controller,
              autofocus: true,
              onChanged: onChanged,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w500,
                color: AppColors.textPrimary,
              ),
              decoration: const InputDecoration(
                hintText: 'Where do you want to go?',
                hintStyle: TextStyle(color: AppColors.textSecondary65),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                isDense: true,
                contentPadding: EdgeInsets.symmetric(horizontal: 6),
              ),
            ),
          ),
          if (controller.text.isNotEmpty)
            IconButton(
              onPressed: onClear,
              icon: const Icon(Icons.close, size: 18),
              color: AppColors.textPrimary,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            ),
        ],
      ),
    );
  }
}

class _SearchDropdownMenu extends StatelessWidget {
  const _SearchDropdownMenu({
    required this.query,
    required this.places,
    required this.recentSearches,
    required this.routes,
    required this.onSelectPlace,
    required this.onSelectRoute,
  });

  final String query;
  final List<Place> places;
  final List<Place> recentSearches;
  final List<JeepneyRoute> routes;
  final ValueChanged<Place> onSelectPlace;
  final ValueChanged<JeepneyRoute> onSelectRoute;

  @override
  Widget build(BuildContext context) {
    final q = query.trim().toLowerCase();
    final filteredPlaces = q.isEmpty
        ? places
        : places.where((p) => p.name.toLowerCase().contains(q)).toList();
    final filteredRoutes = q.isEmpty
        ? routes
        : routes
            .where(
              (r) =>
                  r.code.toLowerCase().contains(q) ||
                  r.name.toLowerCase().contains(q) ||
                  r.origin.toLowerCase().contains(q) ||
                  r.destination.toLowerCase().contains(q),
            )
            .toList();

    return Container(
      width: 299,
      constraints: const BoxConstraints(maxHeight: 370),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.stroke),
        boxShadow: AppColors.searchShadow,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Places & Recent Searches',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            if (filteredPlaces.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  AppStrings.noDataYet,
                  style: TextStyle(color: AppColors.dimmerText),
                ),
              )
            else
              for (final entry in filteredPlaces.indexed) ...[
                if (entry.$1 > 0)
                  const Divider(height: 12, color: AppColors.stroke),
                InkWell(
                  onTap: () => onSelectPlace(entry.$2),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          recentSearches.any((r) => r.id == entry.$2.id)
                              ? Icons.access_time
                              : Icons.location_on_outlined,
                          size: 20,
                          color: AppColors.textPrimary,
                        ),
                        const SizedBox(width: 18),
                        Expanded(
                          child: Text(
                            entry.$2.name,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            const SizedBox(height: 12),
            const Text(
              'Search by route',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            if (filteredRoutes.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  AppStrings.noDataYet,
                  style: TextStyle(color: AppColors.dimmerText),
                ),
              )
            else
              for (final entry in filteredRoutes.indexed) ...[
                if (entry.$1 > 0)
                  const Divider(height: 12, color: AppColors.stroke),
                InkWell(
                  onTap: () => onSelectRoute(entry.$2),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.directions_bus_filled_rounded,
                          size: 20,
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: 18),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                entry.$2.code,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              Text(
                                '${entry.$2.origin} ↔ ${entry.$2.destination}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                  color: AppColors.dimmerText,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
          ],
        ),
      ),
    );
  }
}

class _FloatingCircleButton extends StatelessWidget {
  const _FloatingCircleButton({
    required this.tooltip,
    required this.backgroundColor,
    required this.onTap,
    required this.child,
    this.borderColor,
  });

  final String tooltip;
  final Color backgroundColor;
  final Color? borderColor;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: backgroundColor,
        shape: CircleBorder(
          side: borderColor != null
              ? BorderSide(color: borderColor!)
              : BorderSide.none,
        ),
        elevation: 6,
        shadowColor: const Color(0x40000000),
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 60,
            height: 60,
            child: Center(child: child),
          ),
        ),
      ),
    );
  }
}

class _DestinationSelectedSheet extends ConsumerWidget {
  const _DestinationSelectedSheet({
    required this.place,
    required this.optionMode,
    required this.onSelectMode,
    required this.onClose,
    required this.onCreateStop,
    required this.onNavigate,
  });

  final Place place;
  final ExploreOptionMode optionMode;
  final ValueChanged<ExploreOptionMode> onSelectMode;
  final VoidCallback onClose;
  final VoidCallback onCreateStop;
  final VoidCallback onNavigate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isBookmarked = ref.watch(
      bookmarksProvider.select((s) => s.containsPlace(place.id)),
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(24, 11, 24, 24),
      decoration: const BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        boxShadow: AppColors.floatingShadow,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            onTap: onClose,
            child: Container(
              width: 57,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.textPrimary,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      place.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 24,
                        height: 32 / 24,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.24,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${AppStrings.textOrNoData(place.category)} • Verified ${place.lastVerified}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        height: 20 / 14,
                        fontWeight: FontWeight.w500,
                        color: AppColors.dimmerText,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: isBookmarked ? 'Remove bookmark' : 'Bookmark place',
                onPressed: () =>
                    ref.read(bookmarksProvider.notifier).togglePlace(place),
                icon: Icon(
                  isBookmarked
                      ? Icons.bookmark_rounded
                      : Icons.bookmark_outline_rounded,
                  size: 30,
                  color:
                      isBookmarked ? AppColors.primary : AppColors.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _ModeOptionChip(
                  label: 'Jeepney',
                  icon: Icons.directions_bus_outlined,
                  selected: optionMode == ExploreOptionMode.jeepney,
                  onTap: () => onSelectMode(ExploreOptionMode.jeepney),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _ModeOptionChip(
                  label: 'Tricycle',
                  icon: Icons.electric_rickshaw_outlined,
                  selected: optionMode == ExploreOptionMode.tricycle,
                  onTap: () => onSelectMode(ExploreOptionMode.tricycle),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _ModeOptionChip(
                  label: 'Walk',
                  icon: Icons.directions_walk,
                  selected: optionMode == ExploreOptionMode.walk,
                  onTap: () => onSelectMode(ExploreOptionMode.walk),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Divider(height: 1, thickness: 2, color: AppColors.surface),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 60,
                  child: FilledButton.icon(
                    onPressed: onCreateStop,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(21),
                      ),
                    ),
                    icon: const Icon(Icons.add_location_alt_outlined, size: 20),
                    label: const Text(
                      'Estimate',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: SizedBox(
                  height: 60,
                  child: FilledButton.icon(
                    onPressed: onNavigate,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(21),
                      ),
                    ),
                    icon: const Icon(Icons.near_me_outlined, size: 20),
                    label: const Text(
                      'Navigate',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ModeOptionChip extends StatelessWidget {
  const _ModeOptionChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.accent : AppColors.accentSurface,
      borderRadius: BorderRadius.circular(21),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(21),
        child: SizedBox(
          height: 44,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: selected ? Colors.white : AppColors.accent,
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                icon,
                size: 18,
                color: selected ? Colors.white : AppColors.accent,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavigationPreviewSheet extends ConsumerWidget {
  const _NavigationPreviewSheet({
    required this.places,
    required this.onClose,
    required this.onPickOrigin,
    required this.onStartNavigation,
  });

  final List<Place> places;
  final VoidCallback onClose;
  final ValueChanged<Place?> onPickOrigin;
  final VoidCallback onStartNavigation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final previewAsync = ref.watch(exploreNavigationPreviewProvider);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(24, 11, 24, 20),
      decoration: const BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        boxShadow: AppColors.floatingShadow,
      ),
      child: previewAsync.when(
        loading: () => const SizedBox(
          height: 220,
          child: Center(child: CircularProgressIndicator()),
        ),
        error: (err, _) => SizedBox(
          height: 200,
          child: Center(child: Text('Error loading route preview: $err')),
        ),
        data: (preview) {
          if (preview == null) {
            return const SizedBox(
              height: 160,
              child: Center(child: Text(AppStrings.noDataYet)),
            );
          }

          final fareText = preview.fareEstimate == null
              ? (preview.distanceResult == null
                  ? AppStrings.noFareData
                  : AppStrings.noDataYet)
              : (preview.fareEstimate!.fare != null
                  ? AppStrings.formatFare(preview.fareEstimate!.fare)
                  : AppStrings.noFareData);

          final timeText = preview.fareEstimate?.travelTimeMinutes != null
              ? AppStrings.formatDurationMinutes(
                  preview.fareEstimate!.travelTimeMinutes!,
                )
              : AppStrings.noTravelTimeData;

          final routeBadge = preview.matchingRoute?.code ??
              (ref.watch(exploreUiProvider).optionMode.label);

          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                onTap: onClose,
                child: Container(
                  width: 57,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.textPrimary,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  const Text(
                    'Ride 1',
                    style: TextStyle(
                      fontSize: 24,
                      height: 32 / 24,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.24,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      routeBadge,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const SizedBox(width: 12),
                  const RouteStepsConnector(),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        InkWell(
                          onTap: places.length > 1
                              ? () async {
                                  final chosen = await showModalBottomSheet<Place>(
                                    context: context,
                                    builder: (ctx) => ListView(
                                      shrinkWrap: true,
                                      children: places
                                          .where(
                                            (p) =>
                                                p.id != preview.destination.id,
                                          )
                                          .map(
                                            (p) => ListTile(
                                              title: Text(p.name),
                                              onTap: () =>
                                                  Navigator.pop(ctx, p),
                                            ),
                                          )
                                          .toList(),
                                    ),
                                  );
                                  if (chosen != null) onPickOrigin(chosen);
                                }
                              : null,
                          child: Text(
                            'Board at ${preview.origin?.name ?? AppStrings.noDataYet}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 18,
                              height: 26 / 18,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        Text(
                          'Get off at ${preview.destination.name}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 18,
                            height: 26 / 18,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Divider(height: 1, thickness: 2, color: AppColors.surface),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Estimated fare',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        Flexible(
                          child: Text(
                            fareText,
                            textAlign: TextAlign.right,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Estimated Time',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        Flexible(
                          child: Text(
                            timeText,
                            textAlign: TextAlign.right,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                preview.distanceResult != null
                    ? '${preview.distanceResult!.distanceKm.toStringAsFixed(2)} km (${preview.distanceResult!.label}). Actual time may be longer.'
                    : 'Straight-line estimate. Actual time may be longer.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.dimmerText,
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton.icon(
                  onPressed: onStartNavigation,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(21),
                    ),
                  ),
                  icon: const Icon(Icons.near_me_outlined, size: 18),
                  label: const Text(
                    'Start Navigation',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _AiAssistantSheet extends ConsumerWidget {
  const _AiAssistantSheet({
    required this.controller,
    required this.onClose,
  });

  final TextEditingController controller;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chatState = ref.watch(assistantChatProvider);
    final maxHeight = MediaQuery.of(context).size.height * 0.68;

    Future<void> submit() async {
      final text = controller.text.trim();
      if (text.isEmpty) return;
      controller.clear();
      await ref.read(assistantChatProvider.notifier).sendMessage(text);
    }

    return Container(
      width: double.infinity,
      constraints: BoxConstraints(maxHeight: maxHeight),
      decoration: const BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        boxShadow: AppColors.floatingShadow,
      ),
      child: Column(
        children: [
          const SizedBox(height: 11),
          Container(
            width: 57,
            height: 4,
            decoration: BoxDecoration(
              color: AppColors.textPrimary,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(26, 12, 18, 12),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: AppColors.stroke)),
            ),
            child: Row(
              children: [
                const AiSparkleIcon(size: 32, useGradient: true),
                const SizedBox(width: 14),
                const Expanded(
                  child: Text(
                    'SakaySaan AI',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: onClose,
                  icon: const Icon(Icons.close, size: 28),
                  color: AppColors.textPrimary,
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.all(14),
              itemCount: chatState.messages.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final msg = chatState.messages[index];
                if (msg.isUser) {
                  return Align(
                    alignment: Alignment.centerRight,
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 260),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.primary,
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Text(
                        msg.text,
                        style: const TextStyle(
                          fontSize: 16,
                          height: 20 / 16,
                          fontWeight: FontWeight.w500,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: AiSparkleIcon(size: 30, useGradient: true),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: Text(
                          msg.text,
                          style: const TextStyle(
                            fontSize: 16,
                            height: 20 / 16,
                            fontWeight: FontWeight.w500,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          if (chatState.isSending)
            const Padding(
              padding: EdgeInsets.only(left: 24, bottom: 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'AI is thinking . . .',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.dimmerText,
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(15, 6, 15, 14),
            child: Container(
              height: 46,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(25),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: controller,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => submit(),
                      style: const TextStyle(
                        fontSize: 15,
                        color: AppColors.textPrimary,
                      ),
                      decoration: const InputDecoration(
                        hintText: 'Ask the AI where do you want to go?',
                        hintStyle: TextStyle(color: AppColors.textSecondary65),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        isDense: true,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: chatState.isSending ? null : submit,
                    icon: const Icon(Icons.send_outlined),
                    color: AppColors.primary,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
