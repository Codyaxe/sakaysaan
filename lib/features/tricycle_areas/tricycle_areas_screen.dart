import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/sample_data_banner.dart';
import 'tricycle_areas_providers.dart';
import 'tricycle_zone_detail_screen.dart';

class TricycleAreasScreen extends ConsumerStatefulWidget {
  const TricycleAreasScreen({super.key});

  @override
  ConsumerState<TricycleAreasScreen> createState() =>
      _TricycleAreasScreenState();
}

class _TricycleAreasScreenState extends ConsumerState<TricycleAreasScreen> {
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final zonesAsync = ref.watch(tricycleZonesProvider);
    final query = ref.watch(tricycleSearchQueryProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor =
        isDark ? AppColors.darkTextPrimary : AppColors.textPrimary;
    final dimmerColor =
        isDark ? AppColors.darkDimmerText : AppColors.dimmerText;
    final cardBg = isDark ? AppColors.darkSurface : AppColors.surface;
    final strokeColor = isDark ? AppColors.darkStroke : AppColors.stroke;

    return zonesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(30),
          child: Text(
            'Failed to load tricycle areas: $err',
            style: TextStyle(color: textColor, fontSize: 16),
          ),
        ),
      ),
      data: (zones) {
        final hasSample = zones.any((z) => z.isSample);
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
                            .read(tricycleSearchQueryProvider.notifier)
                            .setQuery(value),
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                          color: textColor,
                        ),
                        decoration: InputDecoration(
                          hintText: 'Search tricycle zones',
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
                              .read(tricycleSearchQueryProvider.notifier)
                              .setQuery('');
                        },
                      ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: zones.isEmpty
                  ? Center(
                      child: Text(
                        query.isEmpty
                            ? AppStrings.noDataYet
                            : 'No matching tricycle zones found.',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                          color: dimmerColor,
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(30, 10, 30, 28),
                      itemCount: zones.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final zone = zones[index];
                        return Material(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(16),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) =>
                                      TricycleZoneDetailScreen(zoneId: zone.id),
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
                                    Icons.electric_rickshaw_rounded,
                                    size: 32,
                                    color: AppColors.primary,
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          zone.name,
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
                                          AppStrings.textOrNoData(
                                            zone.description,
                                          ),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 14,
                                            height: 18 / 14,
                                            fontWeight: FontWeight.w500,
                                            color: dimmerColor,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'Verified: ${zone.lastVerified}',
                                          style: const TextStyle(
                                            fontSize: 13,
                                            height: 18 / 13,
                                            fontWeight: FontWeight.w500,
                                            color: AppColors.accent,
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
