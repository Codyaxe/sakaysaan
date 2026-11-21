import 'dart:math' as math;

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

  Widget? _buildActiveBottomSheet(
    ExploreUiState uiState,
    List<Place> places,
    List<JeepneyRoute> routes,
  ) {
    if (uiState.sheetMode == ExploreSheetMode.createStop &&
        uiState.droppedPinPlace != null) {
      return _CreateStopSheet(
        key: ValueKey('create_stop_${uiState.droppedPinPlace!.id}'),
        legNumber: uiState.createdStops.length + 1,
        fromLabel: uiState.currentLegStartLabel,
        pinPlace: uiState.droppedPinPlace!,
        optionMode: uiState.optionMode,
        availableRoutes: routes,
        selectedJeepneyRouteId: uiState.selectedJeepneyRouteId,
        onSelectMode: (m) =>
            ref.read(exploreUiProvider.notifier).setOptionMode(m),
        onSelectJeepneyRoute: (routeId) => ref
            .read(exploreUiProvider.notifier)
            .setSelectedJeepneyRouteId(routeId),
        onClose: () => ref.read(exploreUiProvider.notifier).closeOverlay(),
        onConfirmStop: () {
          ref
              .read(exploreUiProvider.notifier)
              .confirmCurrentStop(availableRoutes: routes);
        },
        onNavigate: () =>
            ref.read(exploreUiProvider.notifier).openNavigationPreview(),
      );
    }

    if (uiState.sheetMode == ExploreSheetMode.destinationSelected &&
        uiState.selectedPlace != null) {
      return _DestinationSelectedSheet(
        key: ValueKey('dest_${uiState.selectedPlace!.id}'),
        place: uiState.selectedPlace!,
        optionMode: uiState.optionMode,
        onSelectMode: (m) =>
            ref.read(exploreUiProvider.notifier).setOptionMode(m),
        onClose: () => ref.read(exploreUiProvider.notifier).closeOverlay(),
        onCreateStop: () => ref
            .read(exploreUiProvider.notifier)
            .openCreateStopForSelectedPlace(),
        onNavigate: () =>
            ref.read(exploreUiProvider.notifier).openNavigationPreview(),
      );
    }

    if (uiState.sheetMode == ExploreSheetMode.navigationPreview &&
        uiState.selectedPlace != null) {
      return _NavigationPreviewSheet(
        key: ValueKey('nav_${uiState.selectedPlace!.id}'),
        places: places,
        onClose: () => ref.read(exploreUiProvider.notifier).closeOverlay(),
        onPickOrigin: (place) =>
            ref.read(exploreUiProvider.notifier).setOriginPlace(place),
        onStartNavigation: () {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Navigation started along previewed route.'),
              duration: Duration(seconds: 2),
            ),
          );
        },
      );
    }

    if (uiState.sheetMode == ExploreSheetMode.aiAssistant) {
      return _AiAssistantSheet(
        key: const ValueKey('ai_assistant_sheet'),
        controller: _aiInputController,
        onClose: () => ref.read(exploreUiProvider.notifier).closeOverlay(),
      );
    }

    return null;
  }

  @override
  Widget build(BuildContext context) {
    final uiState = ref.watch(exploreUiProvider);
    final placesAsync = ref.watch(placesProvider);
    final routesAsync = ref.watch(jeepneyRoutesProvider);
    final metaAsync = ref.watch(metaProvider);
    final places = placesAsync.value ?? const <Place>[];
    final routes = routesAsync.value ?? const <JeepneyRoute>[];
    final boundingBox = metaAsync.value?.boundingBox;
    final hasSample =
        (metaAsync.value?.isSample ?? false) ||
        places.any((p) => p.isSample) ||
        routes.any((r) => r.isSample);

    final isBottomSheetOpen =
        uiState.sheetMode == ExploreSheetMode.createStop ||
        uiState.sheetMode == ExploreSheetMode.destinationSelected ||
        uiState.sheetMode == ExploreSheetMode.navigationPreview;
    final isAiOpen = uiState.sheetMode == ExploreSheetMode.aiAssistant;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final activeSheet = _buildActiveBottomSheet(uiState, places, routes);

    return LayoutBuilder(
      builder: (context, constraints) {
        final mapSize = Size(constraints.maxWidth, constraints.maxHeight);

        return Stack(
          children: [
            // Background map visual from Figma (node 21:107) with long-press
            // pin drop & shortest route calculation.
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  if (uiState.sheetMode == ExploreSheetMode.search) {
                    ref.read(exploreUiProvider.notifier).closeOverlay();
                  }
                },
                onLongPressStart: (details) {
                  if (mapSize.width <= 0 || mapSize.height <= 0) return;
                  final normalized = Offset(
                    details.localPosition.dx / mapSize.width,
                    details.localPosition.dy / mapSize.height,
                  );
                  ref
                      .read(exploreUiProvider.notifier)
                      .dropPinAndCalculateRoute(
                        normalizedPinOffset: normalized,
                        boundingBox: boundingBox,
                        knownPlaces: places,
                      );
                },
                child: Image.asset(
                  'assets/images/explore_map_bg.png',
                  fit: BoxFit.cover,
                ),
              ),
            ),

            // Confirmed route legs from previously created stops
            for (final stop in uiState.createdStops)
              if (stop.routeNormalizedPoints.length >= 2)
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: _ShortestRouteMapPainter(
                        normalizedPoints: stop.routeNormalizedPoints,
                      ),
                    ),
                  ),
                ),

            // Drawn shortest route polyline from current leg start to pin
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedSwitcher(
                  duration: kThemeAnimationDuration,
                  child: uiState.routeNormalizedPoints.length >= 2
                      ? SizedBox.expand(
                          key: ValueKey(
                            uiState.routeNormalizedPoints.last.toString(),
                          ),
                          child: CustomPaint(
                            painter: _ShortestRouteMapPainter(
                              normalizedPoints: uiState.routeNormalizedPoints,
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ),

            // Confirmed stop markers on the map
            for (final entry in uiState.createdStops.indexed)
              Positioned(
                left: entry.$2.normalizedOffset.dx * mapSize.width - 14,
                top: entry.$2.normalizedOffset.dy * mapSize.height - 14,
                child: IgnorePointer(
                  child: _ConfirmedStopDot(stopNumber: entry.$1 + 1),
                ),
              ),

            // User's current location marker (when location permission is granted)
            Positioned(
              left: uiState.userNormalizedOffset.dx * mapSize.width - 14,
              top: uiState.userNormalizedOffset.dy * mapSize.height - 14,
              child: IgnorePointer(
                child: AnimatedOpacity(
                  duration: kThemeAnimationDuration,
                  opacity: uiState.locationPermissionGranted ? 1.0 : 0.0,
                  child: const _UserCurrentLocationDot(),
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

            // Long-press dropped pin marker at the exact pressed map location
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedSwitcher(
                  duration: kThemeAnimationDuration,
                  transitionBuilder: (child, animation) {
                    if (reduceMotion) {
                      return FadeTransition(opacity: animation, child: child);
                    }
                    return FadeTransition(
                      opacity: animation,
                      child: ScaleTransition(
                        scale: Tween<double>(begin: 0.85, end: 1.0).animate(
                          CurvedAnimation(
                            parent: animation,
                            curve: Curves.easeOutBack,
                          ),
                        ),
                        child: child,
                      ),
                    );
                  },
                  child: uiState.droppedPinNormalizedOffset != null
                      ? Stack(
                          key: ValueKey(uiState.droppedPinNormalizedOffset),
                          children: [
                            Positioned(
                              left: uiState.droppedPinNormalizedOffset!.dx *
                                      mapSize.width -
                                  20,
                              top: uiState.droppedPinNormalizedOffset!.dy *
                                      mapSize.height -
                                  38,
                              child: _DroppedMapPinMarker(
                                label: uiState.droppedPinPlace?.name ??
                                    'Dropped Pin',
                              ),
                            ),
                          ],
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ),

            // Top Sample Banner + Route Status Banner + Floating Search Bar
            SafeArea(
              bottom: false,
              child: Column(
                children: [
                  SampleDataBanner(visible: hasSample),
                  AnimatedSwitcher(
                    duration: kThemeAnimationDuration,
                    transitionBuilder: (child, animation) =>
                        FadeTransition(opacity: animation, child: child),
                    child: uiState.routeStatusMessage != null
                        ? _RouteStatusBanner(
                            key: ValueKey(uiState.routeStatusMessage),
                            message: uiState.routeStatusMessage!,
                            showGrantAction:
                                !uiState.locationPermissionGranted,
                            onGrantPermission: () => ref
                                .read(exploreUiProvider.notifier)
                                .setLocationPermissionGranted(true),
                          )
                        : const SizedBox.shrink(),
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: AnimatedSwitcher(
                      duration: kThemeAnimationDuration,
                      transitionBuilder: (child, animation) =>
                          FadeTransition(opacity: animation, child: child),
                      child: uiState.sheetMode == ExploreSheetMode.search
                          ? _ActiveSearchBar(
                              key: const ValueKey('active_search_bar'),
                              controller: _searchController,
                              onBack: () {
                                _searchController.clear();
                                ref
                                    .read(exploreUiProvider.notifier)
                                    .closeOverlay();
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
                              key: const ValueKey('idle_search_bar'),
                              onTap: () {
                                _searchController.text = uiState.searchQuery;
                                ref
                                    .read(exploreUiProvider.notifier)
                                    .openSearch();
                              },
                            ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Flexible(
                    child: AnimatedSwitcher(
                      duration: kThemeAnimationDuration,
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, animation) {
                        if (reduceMotion) {
                          return FadeTransition(
                            opacity: animation,
                            child: child,
                          );
                        }
                        return FadeTransition(
                          opacity: animation,
                          child: ScaleTransition(
                            alignment: Alignment.topCenter,
                            scale:
                                Tween<double>(begin: 0.95, end: 1.0).animate(
                              animation,
                            ),
                            child: child,
                          ),
                        );
                      },
                      child: uiState.sheetMode == ExploreSheetMode.search
                          ? _SearchDropdownMenu(
                              key: const ValueKey('search_dropdown_menu'),
                              query: uiState.searchQuery,
                              places: places,
                              recentSearches: uiState.recentSearches,
                              routes: routes,
                              onSelectPlace: (place) {
                                _searchController.clear();
                                ref
                                    .read(exploreUiProvider.notifier)
                                    .selectPlace(place);
                              },
                              onSelectRoute: (route) {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) =>
                                        RouteDetailScreen(routeId: route.id),
                                  ),
                                );
                              },
                            )
                          : const SizedBox.shrink(),
                    ),
                  ),
                ],
              ),
            ),

            // Floating GPS & Ask AI buttons (transform-animated slide & opacity,
            // never unmounted abruptly or animating layout properties).
            Positioned(
              right: 15,
              bottom: 60,
              child: IgnorePointer(
                ignoring: isAiOpen,
                child: AnimatedOpacity(
                  duration: kThemeAnimationDuration,
                  curve: Curves.easeOutCubic,
                  opacity: isAiOpen ? 0.0 : 1.0,
                  child: AnimatedSlide(
                    duration:
                        reduceMotion ? Duration.zero : kTabScrollDuration,
                    curve: Curves.easeOutCubic,
                    offset: Offset(0, isBottomSheetOpen ? -2.1 : 0.0),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _FloatingCircleButton(
                          tooltip: 'Recenter map',
                          backgroundColor: AppColors.background,
                          borderColor: AppColors.stroke,
                          onTap: () => _showLocationControlsSheet(context),
                          child: Icon(
                            uiState.locationPermissionGranted
                                ? Icons.gps_fixed
                                : Icons.location_disabled,
                            size: 28,
                            color: uiState.locationPermissionGranted
                                ? AppColors.textPrimary
                                : AppColors.dimmerText,
                          ),
                        ),
                        const SizedBox(height: 16),
                        _FloatingCircleButton(
                          tooltip: 'Ask SakaySaan AI',
                          backgroundColor: AppColors.primary,
                          onTap: () => ref
                              .read(exploreUiProvider.notifier)
                              .openAiAssistant(),
                          child: const AiSparkleIcon(
                            size: 27,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // Animated Bottom Sheet Host (slides up on open, slides down on
            // close, follows vertical drag gesture, fades background dim, and
            // delays unmounting until exit animation completes).
            _AnimatedExploreBottomSheetHost(
              activeChild: activeSheet,
              onDismiss: () =>
                  ref.read(exploreUiProvider.notifier).closeOverlay(),
            ),
          ],
        );
      },
    );
  }

  void _showLocationControlsSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Consumer(
        builder: (context, ref, _) {
          final state = ref.watch(exploreUiProvider);
          return Container(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
            decoration: const BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
              boxShadow: AppColors.floatingShadow,
            ),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 57,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppColors.textPrimary,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Map & Location Controls',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Long-press anywhere on the map to drop a pin and calculate the shortest route from your current location.',
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.dimmerText,
                    ),
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Location permission granted'),
                    subtitle: const Text(
                      'Toggle to test permission-denied handling',
                    ),
                    value: state.locationPermissionGranted,
                    onChanged: (v) => ref
                        .read(exploreUiProvider.notifier)
                        .setLocationPermissionGranted(v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Simulate offline mode (no internet)'),
                    subtitle: const Text(
                      'Uses offline shortest-route fallback on long-press',
                    ),
                    value: state.isOffline,
                    onChanged: (v) => ref
                        .read(exploreUiProvider.notifier)
                        .setOfflineMode(v),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Manages entrance, exit, drag-to-dismiss, background dim fade, and delayed
/// unmounting for all Explore bottom sheets using GPU-friendly transforms
/// ([SlideTransition] & [FadeTransition]) and platform duration [kTabScrollDuration].
class _AnimatedExploreBottomSheetHost extends StatefulWidget {
  const _AnimatedExploreBottomSheetHost({
    required this.activeChild,
    required this.onDismiss,
  });

  final Widget? activeChild;
  final VoidCallback onDismiss;

  @override
  State<_AnimatedExploreBottomSheetHost> createState() =>
      _AnimatedExploreBottomSheetHostState();
}

class _AnimatedExploreBottomSheetHostState
    extends State<_AnimatedExploreBottomSheetHost>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  final GlobalKey _sheetBoxKey = GlobalKey();
  Widget? _retainedChild;

  @override
  void initState() {
    super.initState();
    _retainedChild = widget.activeChild;
    _controller = AnimationController(
      vsync: this,
      duration: kTabScrollDuration,
      value: widget.activeChild != null ? 1.0 : 0.0,
    )..addStatusListener((status) {
        if (status == AnimationStatus.dismissed &&
            widget.activeChild == null &&
            _retainedChild != null) {
          setState(() {
            _retainedChild = null;
          });
        }
      });
  }

  @override
  void didUpdateWidget(covariant _AnimatedExploreBottomSheetHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.activeChild != null) {
      _retainedChild = widget.activeChild;
      _controller.forward();
    } else if (oldWidget.activeChild != null && widget.activeChild == null) {
      _controller.reverse();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    final box = _sheetBoxKey.currentContext?.findRenderObject() as RenderBox?;
    final height = (box?.size.height ?? 320.0).clamp(120.0, 900.0);
    final delta = (details.primaryDelta ?? 0.0) / height;
    _controller.value = (_controller.value - delta).clamp(0.0, 1.0);
  }

  void _handleDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0.0;
    if (velocity > 550.0 || _controller.value < 0.62) {
      widget.onDismiss();
    } else {
      _controller.forward();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_retainedChild == null) return const SizedBox.shrink();

    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final curved = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );

    final sheetContent = GestureDetector(
      key: _sheetBoxKey,
      onVerticalDragUpdate: _handleDragUpdate,
      onVerticalDragEnd: _handleDragEnd,
      child: AnimatedSwitcher(
        duration: kThemeAnimationDuration,
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        child: _retainedChild,
      ),
    );

    return Stack(
      children: [
        // Background dim fade scrim
        if (widget.activeChild != null || _controller.isAnimating)
          Positioned.fill(
            child: IgnorePointer(
              ignoring: widget.activeChild == null,
              child: GestureDetector(
                behavior: HitTestBehavior. translucent,
                onTap: widget.onDismiss,
                child: FadeTransition(
                  opacity: curved,
                  child: const ColoredBox(
                    color: Color(0x26000000),
                  ),
                ),
              ),
            ),
          ),
        Align(
          alignment: Alignment.bottomCenter,
          child: reduceMotion
              ? FadeTransition(
                  opacity: curved,
                  child: sheetContent,
                )
              : FadeTransition(
                  opacity: curved,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, 1),
                      end: Offset.zero,
                    ).animate(curved),
                    child: sheetContent,
                  ),
                ),
        ),
      ],
    );
  }
}

class _UserCurrentLocationDot extends StatelessWidget {
  const _UserCurrentLocationDot();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.22),
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Container(
        width: 14,
        height: 14,
        decoration: BoxDecoration(
          color: AppColors.primary,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2.5),
          boxShadow: AppColors.searchShadow,
        ),
      ),
    );
  }
}

class _DroppedMapPinMarker extends StatelessWidget {
  const _DroppedMapPinMarker({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: AppColors.textPrimary,
            borderRadius: BorderRadius.circular(10),
            boxShadow: AppColors.searchShadow,
          ),
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
        ),
        const Icon(
          Icons.location_on,
          size: 36,
          color: AppColors.primary,
        ),
      ],
    );
  }
}

class _ShortestRouteMapPainter extends CustomPainter {
  const _ShortestRouteMapPainter({required this.normalizedPoints});

  final List<Offset> normalizedPoints;

  @override
  void paint(Canvas canvas, Size size) {
    if (normalizedPoints.length < 2) return;

    final pts = normalizedPoints
        .map((p) => Offset(p.dx * size.width, p.dy * size.height))
        .toList();

    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length; i++) {
      path.lineTo(pts[i].dx, pts[i].dy);
    }

    final casingPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final routePaint = Paint()
      ..color = AppColors.primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawPath(path, casingPaint);
    canvas.drawPath(path, routePaint);

    // Draw intermediate stop waypoints along the calculated route
    final stopDotFill = Paint()..color = Colors.white;
    final stopDotStroke = Paint()
      ..color = AppColors.accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;

    for (var i = 1; i < pts.length - 1; i++) {
      canvas.drawCircle(pts[i], 5, stopDotFill);
      canvas.drawCircle(pts[i], 5, stopDotStroke);
    }
  }

  @override
  bool shouldRepaint(covariant _ShortestRouteMapPainter oldDelegate) {
    return oldDelegate.normalizedPoints != normalizedPoints;
  }
}

class _RouteStatusBanner extends StatelessWidget {
  const _RouteStatusBanner({
    super.key,
    required this.message,
    required this.showGrantAction,
    required this.onGrantPermission,
  });

  final String message;
  final bool showGrantAction;
  final VoidCallback onGrantPermission;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      color: AppColors.textPrimary.withValues(alpha: 0.92),
      child: Row(
        children: [
          const Icon(Icons.info_outline, color: Colors.white, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ),
          if (showGrantAction)
            TextButton(
              onPressed: onGrantPermission,
              child: const Text(
                'Enable',
                style: TextStyle(
                  color: AppColors.accent,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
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
  const _IdleSearchBar({super.key, required this.onTap});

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
    super.key,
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
    super.key,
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

class _ConfirmedStopDot extends StatelessWidget {
  const _ConfirmedStopDot({required this.stopNumber});

  final int stopNumber;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 28,
      height: 28,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.accent,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2.5),
        boxShadow: AppColors.searchShadow,
      ),
      child: Text(
        '$stopNumber',
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    );
  }
}

class _CreateStopSheet extends StatelessWidget {
  const _CreateStopSheet({
    super.key,
    required this.legNumber,
    required this.fromLabel,
    required this.pinPlace,
    required this.optionMode,
    required this.availableRoutes,
    required this.selectedJeepneyRouteId,
    required this.onSelectMode,
    required this.onSelectJeepneyRoute,
    required this.onClose,
    required this.onConfirmStop,
    required this.onNavigate,
  });

  final int legNumber;
  final String fromLabel;
  final Place pinPlace;
  final ExploreOptionMode optionMode;
  final List<JeepneyRoute> availableRoutes;
  final String? selectedJeepneyRouteId;
  final ValueChanged<ExploreOptionMode> onSelectMode;
  final ValueChanged<String?> onSelectJeepneyRoute;
  final VoidCallback onClose;
  final VoidCallback onConfirmStop;
  final VoidCallback onNavigate;

  @override
  Widget build(BuildContext context) {
    final activeRouteId = selectedJeepneyRouteId ??
        (availableRoutes.isNotEmpty ? availableRoutes.first.id : null);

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
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: GestureDetector(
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
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pinPlace.name,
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
                      'Leg $legNumber • From $fromLabel',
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
            ],
          ),
          const SizedBox(height: 14),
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
          if (optionMode == ExploreOptionMode.jeepney) ...[
            const SizedBox(height: 12),
            if (availableRoutes.isEmpty)
              const Text(
                AppStrings.noDataYet,
                style: TextStyle(
                  fontSize: 14,
                  color: AppColors.dimmerText,
                ),
              )
            else
              SizedBox(
                height: 40,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: availableRoutes.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final route = availableRoutes[index];
                    final selected = route.id == activeRouteId;
                    return Material(
                      color: selected ? AppColors.primary : AppColors.surface,
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        onTap: () => onSelectJeepneyRoute(route.id),
                        borderRadius: BorderRadius.circular(14),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: Center(
                            child: Text(
                              '${route.code} • ${route.name}',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: selected
                                    ? Colors.white
                                    : AppColors.textPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
          const SizedBox(height: 16),
          const Divider(height: 1, thickness: 2, color: AppColors.surface),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 60,
                  child: FilledButton.icon(
                    onPressed: onConfirmStop,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(21),
                      ),
                    ),
                    icon: const Icon(Icons.add_location_alt_outlined, size: 20),
                    label: const Text(
                      'Create stop',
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

class _DestinationSelectedSheet extends ConsumerWidget {
  const _DestinationSelectedSheet({
    super.key,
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
                      'Create stop',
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
    super.key,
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
                                  final chosen =
                                      await showModalBottomSheet<Place>(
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

/// Smoothly flowing, continuous 8-second looping gradient widget used only for
/// the AI chat screen's gradient elements. Wrapped in a [RepaintBoundary] so
/// the chat message list never rebuilds or repaints on animation ticks.
class _AnimatedFlowingAiGradient extends StatefulWidget {
  const _AnimatedFlowingAiGradient({
    required this.child,
    this.phaseOffset = 0.0,
  });

  final Widget child;
  final double phaseOffset;

  @override
  State<_AnimatedFlowingAiGradient> createState() =>
      _AnimatedFlowingAiGradientState();
}

class _AnimatedFlowingAiGradientState extends State<_AnimatedFlowingAiGradient>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 8),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        child: widget.child,
        builder: (context, child) {
          final angle =
              (_controller.value + widget.phaseOffset) * 2.0 * math.pi;
          final dx = math.cos(angle);
          final dy = math.sin(angle);
          final midStop = 0.5 + 0.22 * math.sin(angle);

          return ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: (bounds) => LinearGradient(
              begin: Alignment(-dx, -dy),
              end: Alignment(dx, dy),
              colors: const [
                AppColors.primary,
                AppColors.accent,
                AppColors.primary,
              ],
              stops: [0.0, midStop, 1.0],
            ).createShader(bounds),
            child: child,
          );
        },
      ),
    );
  }
}

class _AiAssistantSheet extends ConsumerWidget {
  const _AiAssistantSheet({
    super.key,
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
            child: Row(
              children: [
                const _AnimatedFlowingAiGradient(
                  child: Icon(
                    Icons.auto_awesome,
                    size: 32,
                    color: Colors.white,
                  ),
                ),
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
          // Smoothly flowing animated gradient accent divider bar
          const _AnimatedFlowingAiGradient(
            phaseOffset: 0.25,
            child: SizedBox(
              width: double.infinity,
              height: 2,
              child: ColoredBox(color: Colors.white),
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
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: _AnimatedFlowingAiGradient(
                        phaseOffset: (index * 0.17) % 1.0,
                        child: const Icon(
                          Icons.auto_awesome,
                          size: 30,
                          color: Colors.white,
                        ),
                      ),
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
