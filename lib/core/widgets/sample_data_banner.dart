import 'package:flutter/material.dart';

import '../constants/app_strings.dart';

class SampleDataBanner extends StatelessWidget {
  const SampleDataBanner({
    super.key,
    required this.visible,
  });

  final bool visible;

  @override
  Widget build(BuildContext context) {
    if (!visible) return const SizedBox.shrink();

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final background =
        isDark ? const Color(0xFF4A3200) : const Color(0xFFFFF3CD);
    final border = isDark ? const Color(0xFFE0A800) : const Color(0xFFD99B00);
    final foreground =
        isDark ? const Color(0xFFFFE082) : const Color(0xFF5C3D00);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: background,
        border: Border(
          bottom: BorderSide(color: border, width: 1.5),
        ),
      ),
      child: Row(
        children: [
          Icon(Icons.warning_amber_rounded, color: foreground, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              AppStrings.sampleDataBanner,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}
