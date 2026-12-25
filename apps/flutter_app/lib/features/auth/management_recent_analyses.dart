import 'package:flutter/material.dart';

import 'management_dashboard_card.dart';
import 'management_shimmer.dart';

/// Narrow viewports present each analysis vertically within the parent card.
class ManagementRecentAnalyses extends StatelessWidget {
  const ManagementRecentAnalyses({super.key, required this.rows});
  const ManagementRecentAnalyses.loading({super.key}) : rows = null;

  final List<(String, String, String)>? rows;

  static const _text = Color(0xFFF3F5FA);
  static const _secondary = TextStyle(color: Color(0xFFA6B0C3), fontSize: 13);

  @override
  Widget build(BuildContext context) {
    final entries = rows;
    return ManagementDashboardCard(
      placeholder: entries == null,
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          if (entries == null)
            const Align(
              alignment: Alignment.centerLeft,
              child: ManagementShimmerBlock(width: 156, height: 26),
            )
          else
            const Text(
              'Recent analyses',
              style: TextStyle(
                color: _text,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
          if (entries == null)
            for (var i = 0; i < 3; i++)
              const ManagementShimmerBlock(height: 96, radius: 10)
          else if (entries.isEmpty)
            const Text('No recent analyses to show', style: _secondary)
          else
            for (final (name, dataset, date) in entries)
              ManagementDashboardCard(
                radius: 10,
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 6,
                  children: [
                    Text(
                      name,
                      style: const TextStyle(
                        color: _text,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text('Dataset · $dataset', style: _secondary),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      spacing: 12,
                      runSpacing: 4,
                      children: [
                        const Text(
                          '● Complete',
                          style: TextStyle(
                            color: Color(0xFF78DEAF),
                            fontSize: 12,
                          ),
                        ),
                        Text('Updated $date', style: _secondary),
                      ],
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}
