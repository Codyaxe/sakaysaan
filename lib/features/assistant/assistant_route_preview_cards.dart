import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/vehicle_logo.dart';
import '../../domain/models/data_models.dart';
import '../../domain/services/trip_planner_service.dart';

/// Renders interactive route preview cards inside an AI message bubble so the
/// user can compare options and tap any route to preview it on the Explore map.
class AssistantRoutePreviewCards extends StatelessWidget {
  const AssistantRoutePreviewCards({
    super.key,
    required this.options,
    required this.onPreview,
  });

  final List<TripPlanOption> options;
  final void Function(TripPlanOption option) onPreview;

  static String _formatLabel(String raw, int index) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return 'Option ${index + 1}';
    return '${trimmed[0].toUpperCase()}${trimmed.substring(1)}';
  }

  static Color _labelColor(String raw, ColorScheme scheme) {
    switch (raw.trim().toLowerCase()) {
      case 'cheapest':
        return AppColors.accent;
      case 'fastest':
        return const Color(0xFFE65100);
      case 'balanced':
        return scheme.primary;
      default:
        return scheme.secondary;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final visible = options.take(5).toList(growable: false);
    if (visible.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < visible.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          _OptionPreviewCard(
            option: visible[i],
            labelText: _formatLabel(visible[i].label, i),
            badgeColor: _labelColor(visible[i].label, theme.colorScheme),
            onPreview: () => onPreview(visible[i]),
          ),
        ],
      ],
    );
  }
}

class _OptionPreviewCard extends StatelessWidget {
  const _OptionPreviewCard({
    required this.option,
    required this.labelText,
    required this.badgeColor,
    required this.onPreview,
  });

  final TripPlanOption option;
  final String labelText;
  final Color badgeColor;
  final VoidCallback onPreview;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final transitLegs = option.legs
        .where((l) => l.mode != PlannedLegMode.walk)
        .toList(growable: false);

    final statsParts = <String>[
      if (option.totalFarePhp != null)
        'PHP ${option.totalFarePhp!.toStringAsFixed(0)}',
      '~${option.totalDurationMinutes.round()} min',
      '${option.totalDistanceKm.toStringAsFixed(1)} km',
      if (option.walkingDistanceKm > 0.01)
        'Walk ${option.walkingDistanceKm.toStringAsFixed(2)} km',
      if (option.transfers > 0)
        '${option.transfers} ${option.transfers == 1 ? 'transfer' : 'transfers'}',
    ];

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.65),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  labelText,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: badgeColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '\u2192 ${option.destinationName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (transitLegs.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (var idx = 0; idx < transitLegs.length; idx++) ...[
                  if (idx > 0)
                    Icon(
                      Icons.arrow_forward_rounded,
                      size: 12,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  _LegChip(leg: transitLegs[idx]),
                ],
              ],
            ),
          ],
          const SizedBox(height: 6),
          Text(
            statsParts.join(' \u00b7 '),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.tonalIcon(
              onPressed: onPreview,
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: const Icon(Icons.map_outlined, size: 16),
              label: const Text('Preview on map'),
            ),
          ),
        ],
      ),
    );
  }
}

class _LegChip extends StatelessWidget {
  const _LegChip({required this.leg});

  final TripPlanLeg leg;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final route = leg.jeepneyRoute;
    final style = route != null
        ? styleForTransportMode(route.mode)
        : styleForTransportMode(TransportMode.tricycle);
    final label = route != null ? route.code : 'Tricycle';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: style.color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(style.icon, size: 12, color: style.color),
          const SizedBox(width: 4),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: style.color,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
