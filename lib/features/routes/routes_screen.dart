import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/sample_data_banner.dart';
import '../../core/widgets/vehicle_logo.dart';
import '../../domain/models/data_models.dart';
import 'route_detail_screen.dart';
import 'routes_providers.dart';

class RoutesScreen extends ConsumerStatefulWidget {
  const RoutesScreen({
    super.key,
    this.modeFilter,
    this.viewportOnly = true,
  });

  final TransportMode? modeFilter;
  final bool viewportOnly;

  @override
  ConsumerState<RoutesScreen> createState() => _RoutesScreenState();
}

class _RoutesScreenState extends ConsumerState<RoutesScreen> {
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _searchController.text = ref.read(routeSearchQueryProvider);
  }

  @override
  void dispose() {
    _searchFocusNode.dispose();
    _searchController.dispose();
    super.dispose();
  }

  List<JeepneyRoute> _filterRoutes(List<JeepneyRoute> rawRoutes) {
    if (!widget.viewportOnly && widget.modeFilter != null) {
      return rawRoutes
          .where((r) => r.mode == widget.modeFilter)
          .toList(growable: false);
    }
    return rawRoutes;
  }

  @override
  Widget build(BuildContext context) {
    final routesAsync = widget.viewportOnly
        ? ref.watch(visibleRoutesProvider(widget.modeFilter))
        : ref.watch(directoryRoutesProvider(widget.modeFilter));
    final query = ref.watch(routeSearchQueryProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor =
        isDark ? AppColors.darkTextPrimary : AppColors.textPrimary;
    final dimmerColor =
        isDark ? AppColors.darkDimmerText : AppColors.dimmerText;
    final cardBg = isDark ? AppColors.darkSurface : AppColors.surface;
    final strokeColor = isDark ? AppColors.darkStroke : AppColors.stroke;
    final modeStyle = widget.modeFilter != null
        ? styleForTransportMode(widget.modeFilter!)
        : null;

    final loadedRoutes = _filterRoutes(routesAsync.value ?? const []);
    final hasSample = loadedRoutes.any((r) => r.isSample);

    return Column(
      children: [
        SampleDataBanner(visible: hasSample),
        if (widget.viewportOnly && routesAsync.hasValue)
          Padding(
            padding: const EdgeInsets.fromLTRB(30, 10, 30, 0),
            child: Row(
              children: [
                if (modeStyle != null) ...[
                  VehicleTypeLogo(mode: modeStyle.mode, size: 28),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    query.trim().isNotEmpty
                        ? 'Showing ${loadedRoutes.length} matching ${loadedRoutes.length == 1 ? 'route' : 'routes'}'
                        : 'Showing ${loadedRoutes.length} ${loadedRoutes.length == 1 ? 'route' : 'routes'} in your current map view',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: dimmerColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(30, 12, 30, 10),
          child: Container(
            height: 46,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(25),
              border: Border.all(color: strokeColor),
            ),
            child: Row(
              children: [
                Icon(Icons.search, size: 22, color: dimmerColor),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    focusNode: _searchFocusNode,
                    onChanged: (value) => ref
                        .read(routeSearchQueryProvider.notifier)
                        .setQuery(value),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                      color: textColor,
                    ),
                    decoration: InputDecoration(
                      hintText:
                          'Search route code, name, origin, destination',
                      hintStyle: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: dimmerColor,
                      ),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      isDense: true,
                    ),
                  ),
                ),
                if (query.isNotEmpty)
                  IconButton(
                    icon: Icon(Icons.close, size: 18, color: textColor),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 28,
                      minHeight: 28,
                    ),
                    onPressed: () {
                      _searchController.clear();
                      ref
                          .read(routeSearchQueryProvider.notifier)
                          .setQuery('');
                    },
                  ),
              ],
            ),
          ),
        ),
        if (routesAsync.isLoading && routesAsync.hasValue)
          const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: routesAsync.when(
            skipLoadingOnReload: true,
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (err, _) => Center(
              child: Padding(
                padding: const EdgeInsets.all(30),
                child: Text(
                  'Failed to load routes: $err',
                  style: TextStyle(color: textColor, fontSize: 16),
                ),
              ),
            ),
            data: (rawRoutes) {
              final routes = _filterRoutes(rawRoutes);
              if (routes.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 30),
                    child: Text(
                      query.isNotEmpty
                          ? 'No matching routes found in this area.'
                          : (widget.viewportOnly
                                ? 'No ${widget.modeFilter?.label.toLowerCase() ?? 'transit'} routes in your current map view.\nPan or zoom the map on Explore to inspect another area.'
                                : AppStrings.noDataYet),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: dimmerColor,
                      ),
                    ),
                  ),
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(30, 10, 30, 28),
                itemCount: routes.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final route = routes[index];
                  final rStyle = styleForTransportMode(route.mode);
                  return Material(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(16),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                RouteDetailScreen(routeId: route.id),
                          ),
                        );
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        child: Row(
                          children: [
                            VehicleTypeLogo(mode: route.mode, size: 40),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: rStyle.color,
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        ),
                                        child: Text(
                                          route.code,
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          route.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 18,
                                            height: 24 / 18,
                                            fontWeight: FontWeight.w600,
                                            color: textColor,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${route.mode.label} • ${route.origin} → ${route.destination}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      height: 18 / 14,
                                      fontWeight: FontWeight.w500,
                                      color: AppColors.accent,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Verified: ${route.lastVerified}',
                                    style: TextStyle(
                                      fontSize: 13,
                                      height: 18 / 13,
                                      fontWeight: FontWeight.w500,
                                      color: dimmerColor,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Show on Map',
                              onPressed: () => showRouteOnExploreMap(
                                context,
                                ref,
                                route.id,
                              ),
                              style: IconButton.styleFrom(
                                backgroundColor: rStyle.color.withValues(
                                  alpha: 0.14,
                                ),
                                foregroundColor: rStyle.color,
                                minimumSize: const Size(38, 38),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              icon: const Icon(Icons.map_outlined, size: 20),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 28,
                              color: textColor,
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}
