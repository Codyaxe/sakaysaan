import 'package:flutter/material.dart';

import '../../domain/models/data_models.dart';

class VehicleModeStyle {
  const VehicleModeStyle({
    required this.mode,
    required this.color,
    required this.shortTag,
    required this.icon,
    required this.routeDirectoryTitle,
  });

  final TransportMode mode;
  final Color color;
  final String shortTag;
  final IconData icon;
  final String routeDirectoryTitle;
}

const Map<TransportMode, VehicleModeStyle> vehicleModeStyles = {
  TransportMode.jeepney: VehicleModeStyle(
    mode: TransportMode.jeepney,
    color: Color(0xFF1A4FD6),
    shortTag: 'PUJ',
    icon: Icons.directions_bus_filled_rounded,
    routeDirectoryTitle: 'Jeepney Routes',
  ),
  TransportMode.bus: VehicleModeStyle(
    mode: TransportMode.bus,
    color: Color(0xFFD93829),
    shortTag: 'BUS',
    icon: Icons.directions_bus_rounded,
    routeDirectoryTitle: 'Bus Routes',
  ),
  TransportMode.shareTaxi: VehicleModeStyle(
    mode: TransportMode.shareTaxi,
    color: Color(0xFF7B1FA2),
    shortTag: 'UV',
    icon: Icons.local_taxi_rounded,
    routeDirectoryTitle: 'Share Taxi Routes',
  ),
  TransportMode.van: VehicleModeStyle(
    mode: TransportMode.van,
    color: Color(0xFF37474F),
    shortTag: 'VAN',
    icon: Icons.airport_shuttle_rounded,
    routeDirectoryTitle: 'Van Routes',
  ),
  TransportMode.tricycle: VehicleModeStyle(
    mode: TransportMode.tricycle,
    color: Color(0xFFE5A91A),
    shortTag: 'TRI',
    icon: Icons.electric_rickshaw_rounded,
    routeDirectoryTitle: 'Tricycle Routes',
  ),
  TransportMode.lightRail: VehicleModeStyle(
    mode: TransportMode.lightRail,
    color: Color(0xFF1B8E5A),
    shortTag: 'LRT',
    icon: Icons.tram_rounded,
    routeDirectoryTitle: 'Light Rail Routes',
  ),
  TransportMode.subway: VehicleModeStyle(
    mode: TransportMode.subway,
    color: Color(0xFF283593),
    shortTag: 'SUB',
    icon: Icons.subway_rounded,
    routeDirectoryTitle: 'Subway Routes',
  ),
  TransportMode.railway: VehicleModeStyle(
    mode: TransportMode.railway,
    color: Color(0xFFE65100),
    shortTag: 'RLY',
    icon: Icons.directions_railway_rounded,
    routeDirectoryTitle: 'Railway Routes',
  ),
  TransportMode.train: VehicleModeStyle(
    mode: TransportMode.train,
    color: Color(0xFF8D4004),
    shortTag: 'TRN',
    icon: Icons.train_rounded,
    routeDirectoryTitle: 'Train Routes',
  ),
  TransportMode.ferry: VehicleModeStyle(
    mode: TransportMode.ferry,
    color: Color(0xFF00838F),
    shortTag: 'FRY',
    icon: Icons.directions_ferry_rounded,
    routeDirectoryTitle: 'Ferry Routes',
  ),
  TransportMode.motorboat: VehicleModeStyle(
    mode: TransportMode.motorboat,
    color: Color(0xFF0288D1),
    shortTag: 'BOT',
    icon: Icons.directions_boat_filled_rounded,
    routeDirectoryTitle: 'Motorboat Routes',
  ),
};

VehicleModeStyle styleForTransportMode(TransportMode mode) =>
    vehicleModeStyles[mode] ?? vehicleModeStyles[TransportMode.jeepney]!;

/// Dedicated branding for walking legs/options (distinct teal-green + dotted map line).
const Color walkBrandColor = Color(0xFF00897B);
const IconData walkBrandIcon = Icons.directions_walk_rounded;
const String walkBrandTag = 'WLK';

/// Branded logo badge for each of the 11 Philippine transit modes.
class VehicleTypeLogo extends StatelessWidget {
  const VehicleTypeLogo({
    super.key,
    required this.mode,
    this.size = 38,
    this.showTag = true,
  });

  final TransportMode mode;
  final double size;
  final bool showTag;

  @override
  Widget build(BuildContext context) {
    final style = styleForTransportMode(mode);
    final iconSize = size * 0.54;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            style.color,
            Color.lerp(style.color, Colors.black, 0.22)!,
          ],
        ),
        borderRadius: BorderRadius.circular(size * 0.28),
        boxShadow: [
          BoxShadow(
            color: style.color.withValues(alpha: 0.28),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            top: showTag ? size * 0.14 : null,
            child: Icon(
              style.icon,
              size: showTag ? iconSize * 0.88 : iconSize,
              color: Colors.white,
            ),
          ),
          if (showTag)
            Positioned(
              bottom: size * 0.08,
              child: Text(
                style.shortTag,
                style: TextStyle(
                  fontSize: (size * 0.22).clamp(7.0, 11.0),
                  height: 1.0,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.3,
                  color: Colors.white.withValues(alpha: 0.94),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
