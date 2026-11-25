import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/vehicle_logo.dart';
import '../../domain/models/data_models.dart';

class HelpScreen extends StatelessWidget {
  const HelpScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppColors.darkSurface : AppColors.surface;
    final textColor =
        isDark ? AppColors.darkTextPrimary : AppColors.textPrimary;
    final dimmerColor =
        isDark ? AppColors.darkDimmerText : AppColors.dimmerText;

    return ListView(
      padding: const EdgeInsets.fromLTRB(30, 12, 30, 28),
      children: [
        _HelpCard(
          icon: Icons.touch_app_outlined,
          iconColor: AppColors.primary,
          title: 'Drop a Pin or Search Places',
          body:
              'Search any landmark in the top bar or long-press anywhere on the Explore map to preview travel options, compare distances, build multi-stop trips, and save routes to Bookmarks.',
          cardBg: cardBg,
          textColor: textColor,
          dimmerColor: dimmerColor,
        ),
        const SizedBox(height: 12),
        _HelpCard(
          icon: Icons.alt_route_rounded,
          iconColor: AppColors.primary,
          title: 'Dynamic Jeepney & Bus Hail Points',
          body:
              'Jeepneys and regular buses follow highway GPX corridors so the route planner guides you to the closest passing road segment instead of forcing a long walk to a distant terminal. P2P express buses and rail lines board at designated stops.',
          cardBg: cardBg,
          textColor: textColor,
          dimmerColor: dimmerColor,
        ),
        const SizedBox(height: 12),
        _HelpCard(
          icon: Icons.layers_outlined,
          iconColor: AppColors.accent,
          title: 'Viewport-Filtered Routes & Map Zoom',
          body:
              'Tap "All Routes" on the map or open Settings → Vehicle Routes to browse all 11 transport modes. Lists automatically show only routes crossing where you are currently looking on the map; zoom in closer on the map to reveal nearby place markers.',
          cardBg: cardBg,
          textColor: textColor,
          dimmerColor: dimmerColor,
          footer: SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: TransportMode.values.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (_, index) => VehicleTypeLogo(
                mode: TransportMode.values[index],
                size: 32,
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        _HelpCard(
          icon: Icons.tune_rounded,
          iconColor: AppColors.primary,
          title: 'Personalize Budget, Modes & AI',
          body:
              'In Settings → Personal you can toggle PWD/Senior/Student (20% discount), set a max trip budget in PHP, pick preferred vehicle types, and slide between Save Money and Save Time. SakaySaan AI applies your profile automatically when planning trips.',
          cardBg: cardBg,
          textColor: textColor,
          dimmerColor: dimmerColor,
        ),
        const SizedBox(height: 12),
        _HelpCard(
          icon: Icons.calculate_outlined,
          iconColor: AppColors.primary,
          title: 'Fare Estimator & Confidence Badges',
          body:
              'Open Settings → Personal → Fare Estimator to check point-to-point fares across all 11 modes and service classes (e.g. Traditional vs. Modern Jeepney, Provincial/City/P2P Bus, Rail, Ferry). Official badges mark published LTFRB matrices, while Estimated badges mark range fallbacks.',
          cardBg: cardBg,
          textColor: textColor,
          dimmerColor: dimmerColor,
        ),
        const SizedBox(height: 12),
        _HelpCard(
          icon: Icons.wifi_off_outlined,
          iconColor: AppColors.accent,
          title: 'Offline vs. Online Features',
          body:
              'Local transit routes, places, GPX road tracks, saved bookmarks, and fare estimation work completely offline. Live street-network snapping (OpenRouteService), geocoding search, and SakaySaan AI require an internet connection.',
          cardBg: cardBg,
          textColor: textColor,
          dimmerColor: dimmerColor,
        ),
      ],
    );
  }
}

class _HelpCard extends StatelessWidget {
  const _HelpCard({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.body,
    required this.cardBg,
    required this.textColor,
    required this.dimmerColor,
    this.footer,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String body;
  final Color cardBg;
  final Color textColor;
  final Color dimmerColor;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 24, color: iconColor),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 17,
                    height: 22 / 17,
                    fontWeight: FontWeight.w700,
                    color: textColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            body,
            style: TextStyle(
              fontSize: 14,
              height: 20 / 14,
              fontWeight: FontWeight.w500,
              color: dimmerColor,
            ),
          ),
          if (footer != null) ...[
            const SizedBox(height: 12),
            footer!,
          ],
        ],
      ),
    );
  }
}
