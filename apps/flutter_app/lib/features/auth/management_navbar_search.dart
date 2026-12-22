import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import 'management_control_glass.dart';

class ManagementNavbarSearch extends StatefulWidget {
  const ManagementNavbarSearch({
    super.key,
    required this.controller,
    required this.onSearch,
    this.collapsedContent,
  });

  final TextEditingController controller;
  final ValueChanged<String> onSearch;

  final Widget? collapsedContent;

  @override
  State<ManagementNavbarSearch> createState() => _ManagementNavbarSearchState();
}

class _ManagementNavbarSearchState extends State<ManagementNavbarSearch> {
  bool _open = false;

  void _close() {
    if (_open) setState(() => _open = false);
  }

  void _submit(String value) {
    _close();
    widget.onSearch(value);
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 48,
    child: Row(
      children: [
        Expanded(child: _content(context)),
        const SizedBox(width: 8),
        TextFieldTapRegion(
          groupId: this,
          child: IconButton(
            tooltip: 'Search people',
            onPressed: () {
              if (widget.collapsedContent != null && !_open) {
                setState(() => _open = true);
              } else {
                _submit(widget.controller.text);
              }
            },
            icon: const Icon(
              CupertinoIcons.search,
              size: 20,
              color: Color(0xFFF3F5FA),
            ),
          ).withManagementGlass(radius: 24),
        ),
      ],
    ),
  );

  Widget _content(BuildContext context) {
    final field = TextField(
      controller: widget.controller,
      autofocus: _open,
      groupId: this,
      onTapOutside: _open ? (_) => _close() : null,
      textInputAction: TextInputAction.search,
      onSubmitted: _submit,
      style: const TextStyle(color: Color(0xFFF3F5FA), fontSize: 14),
      decoration: const InputDecoration(
        hintText: 'Search people…',
        hintStyle: TextStyle(color: Color(0xFFA6B0C3)),
        border: InputBorder.none,
        contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      ),
    ).withManagementGlass(radius: managementSearchRadius);
    final collapsed = widget.collapsedContent;
    if (collapsed == null) return field;
    return AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 250),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.centerRight,
        children: [
          for (final child in [...previous, ?current])
            IgnorePointer(
              key: child.key,
              ignoring: child != current,
              child: child,
            ),
        ],
      ),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: child.key == const ValueKey('navbar-search-field')
            ? SizeTransition(
                axis: Axis.horizontal,
                alignment: Alignment.centerRight,
                sizeFactor: animation,
                child: child,
              )
            : child,
      ),
      child: _open
          ? SizedBox(
              key: const ValueKey('navbar-search-field'),
              width: double.infinity,
              child: field,
            )
          : collapsed,
    );
  }
}
