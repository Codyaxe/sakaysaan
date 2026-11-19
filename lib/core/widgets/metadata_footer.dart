import 'package:flutter/material.dart';

import '../constants/app_strings.dart';

class MetadataCard extends StatelessWidget {
  const MetadataCard({
    super.key,
    required this.source,
    required this.lastVerified,
  });

  final String? source;
  final String? lastVerified;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      color: theme.colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Data Provenance',
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.source_outlined, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Source: ${AppStrings.textOrNoData(source)}'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                const Icon(Icons.verified_outlined, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Last verified: ${AppStrings.textOrNoData(lastVerified)}',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
