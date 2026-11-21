import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/sample_data_banner.dart';
import 'route_detail_screen.dart';
import 'routes_providers.dart';

class RoutesScreen extends ConsumerStatefulWidget {
  const RoutesScreen({super.key});

  @override
  ConsumerState<RoutesScreen> createState() => _RoutesScreenState();
}

class _RoutesScreenState extends ConsumerState<RoutesScreen> {
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final routesAsync = ref.watch(jeepneyRoutesProvider);
    final query = ref.watch(routeSearchQueryProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor =
        isDark ? AppColors.darkTextPrimary : AppColors.textPrimary;
    final dimmerColor =
        isDark ? AppColors.darkDimmerText : AppColors.dimmerText;
    final cardBg = isDark ? AppColors.darkSurface : AppColors.surface;
    final strokeColor = isDark ? AppColors.darkStroke : AppColors.stroke;

    return routesAsync.when(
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
      data: (routes) {
        final hasSample = routes.any((r) => r.isSample);
        return Column(
          children: [
            SampleDataBanner(visible: hasSample),
            Padding(
              padding: const EdgeInsets.fromLTRB(30, 14, 30, 10),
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
            Expanded(
              child: routes.isEmpty
                  ? Center(
                      child: Text(
                        query.isEmpty
                            ? AppStrings.noDataYet
                            : 'No matching routes found.',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                          color: dimmerColor,
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(30, 10, 30, 28),
                      itemCount: routes.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final route = routes[index];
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
                                  const Icon(
                                    Icons.directions_bus_filled_rounded,
                                    size: 32,
                                    color: AppColors.primary,
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 10,
                                                    vertical: 2,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: AppColors.primary,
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
                                          '${route.origin} → ${route.destination}',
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
                    ),
            ),
          ],
        );
      },
    );
  }
}
