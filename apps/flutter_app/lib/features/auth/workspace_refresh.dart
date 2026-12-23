import 'dart:convert';

import 'package:flutter/material.dart';

/// A rendered snapshot may survive a refresh only under the same authority.
bool sameManagementAccess(
  Map<String, dynamic> before,
  Map<String, dynamic> after,
) {
  final actor = before['actor'];
  final org = before['organization'];
  return actor is Map &&
      (actor['principal_id']?.toString().isNotEmpty ?? false) &&
      org is Map &&
      (org['organization_id']?.toString().isNotEmpty ?? false) &&
      after['organization'] is Map &&
      org['organization_id'] == after['organization']['organization_id'] &&
      org['status'] == after['organization']['status'] &&
      jsonEncode(actor) == jsonEncode(after['actor']) &&
      before['ui_policy'] is Map &&
      jsonEncode(before['ui_policy']) == jsonEncode(after['ui_policy']);
}

/// Keep horizontal tables and nested scroll areas independent of pull-to-refresh.
class WorkspaceRefresh extends StatelessWidget {
  const WorkspaceRefresh({
    super.key,
    required this.onRefresh,
    required this.child,
  });
  final Future<void> Function()? onRefresh;
  final Widget child;
  @override
  Widget build(BuildContext context) => onRefresh == null
      ? child
      : RefreshIndicator(
          onRefresh: onRefresh!,
          color: const Color(0xFF78DEAF),
          backgroundColor: const Color(0xFF1B1F29),
          notificationPredicate: (n) =>
              n.depth == 0 && n.metrics.axis == Axis.vertical,
          child: child,
        );
}
