import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import 'management_control_glass.dart';

class ManagementNavbarSearch extends StatelessWidget {
  const ManagementNavbarSearch({
    super.key,
    required this.controller,
    required this.onSearch,
  });

  final TextEditingController controller;
  final ValueChanged<String> onSearch;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 48,
    child: Row(
      children: [
        Expanded(
          child: TextField(
            controller: controller,
            textInputAction: TextInputAction.search,
            onSubmitted: onSearch,
            style: const TextStyle(color: Color(0xFFF3F5FA), fontSize: 14),
            decoration: const InputDecoration(
              hintText: 'Search people…',
              hintStyle: TextStyle(color: Color(0xFFA6B0C3)),
              border: InputBorder.none,
              contentPadding: EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 14,
              ),
            ),
          ).withManagementGlass(radius: 16),
        ),
        const SizedBox(width: 8),
        IconButton(
          tooltip: 'Search people',
          onPressed: () => onSearch(controller.text),
          icon: const Icon(
            CupertinoIcons.search,
            size: 20,
            color: Color(0xFFF3F5FA),
          ),
        ).withManagementGlass(radius: 24),
      ],
    ),
  );
}
