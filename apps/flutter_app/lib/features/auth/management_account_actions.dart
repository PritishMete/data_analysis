import 'package:flutter/material.dart';

import 'management_control_glass.dart';
import '../expenses/personal_expenses.dart';
import 'management_exit_icon.dart';

class ManagementAccountActions extends StatelessWidget {
  const ManagementAccountActions({
    super.key,
    this.organization,
    required this.onProfile,
    required this.onExit,
  });

  final String? organization;
  final VoidCallback onProfile;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    const foreground = Color(0xFFF3F5FA);
    const label = TextStyle(color: foreground, fontSize: 13, height: 1.45);
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        if (organization case final name?) ...[
          GestureDetector(
            onTap: onProfile,
            child: const Text('Help', style: label),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 13),
            child: Text('•', style: TextStyle(color: Color(0xFFA6B0C3))),
          ),
          Flexible(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: label,
            ),
          ),
          const SizedBox(width: 16),
        ],
        const ExpensesButton(),
        IconButton(
          tooltip: 'Profile',
          onPressed: onProfile,
          icon: const Icon(Icons.account_circle_outlined, color: foreground),
        ).withManagementGlass(radius: 24),
        const SizedBox(width: 8),
        IconButton(
          tooltip: 'Sign out',
          onPressed: onExit,
          icon: Transform.translate(
            offset: const Offset(2, 0),
            transformHitTests: false,
            child: const ManagementExitIcon(),
          ),
        ).withManagementGlass(radius: 24),
      ],
    );
  }
}
