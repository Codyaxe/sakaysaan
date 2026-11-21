import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Custom vector badge matching the boarding (green circle) -> route line ->
/// alighting (blue circle) connector from Figma node 47:111 (`Frame 30`).
class RouteStepsConnector extends StatelessWidget {
  const RouteStepsConnector({
    super.key,
    this.width = 15,
    this.height = 41,
  });

  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: CustomPaint(
        painter: _RouteStepsConnectorPainter(),
      ),
    );
  }
}

class _RouteStepsConnectorPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final centerX = size.width / 2;
    const radius = 5.5;
    final topY = radius + 1.5;
    final bottomY = size.height - radius - 1.5;

    final linePaint = Paint()
      ..color = AppColors.primary
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;

    canvas.drawLine(
      Offset(centerX, topY + radius),
      Offset(centerX, bottomY - radius),
      linePaint,
    );

    final topRing = Paint()
      ..color = AppColors.accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;
    canvas.drawCircle(Offset(centerX, topY), radius, topRing);

    final bottomRing = Paint()
      ..color = AppColors.primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;
    canvas.drawCircle(Offset(centerX, bottomY), radius, bottomRing);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Sparkles AI icon matching Figma `mage:stars-c-fill`.
class AiSparkleIcon extends StatelessWidget {
  const AiSparkleIcon({
    super.key,
    this.size = 27,
    this.color = Colors.white,
    this.useGradient = false,
  });

  final double size;
  final Color color;
  final bool useGradient;

  @override
  Widget build(BuildContext context) {
    final icon = Icon(
      Icons.auto_awesome,
      size: size,
      color: useGradient ? Colors.white : color,
    );

    if (!useGradient) return icon;

    return ShaderMask(
      shaderCallback: (bounds) => const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [AppColors.primary, AppColors.accent],
      ).createShader(bounds),
      child: icon,
    );
  }
}
