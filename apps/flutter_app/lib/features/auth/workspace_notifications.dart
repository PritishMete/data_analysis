import 'package:flutter/material.dart';

/// Session-local notices. Only confirmed, user-facing action summaries enter here.
class WorkspaceNotifications extends ChangeNotifier {
  final _items = <String>[];
  int _unread = 0;
  int get unread => _unread;
  List<String> get items => List.unmodifiable(_items);

  void record(String message) {
    _items.insert(0, message);
    if (_items.length > 20) _items.removeLast();
    if (_unread < _items.length) _unread++;
    notifyListeners();
  }

  void markRead() {
    _unread = 0;
    notifyListeners();
  }

  void clear() {
    _items.clear();
    markRead();
  }
}

class WorkspaceBell extends StatelessWidget {
  const WorkspaceBell({super.key, required this.notices, this.onAudit});
  final WorkspaceNotifications notices;
  final VoidCallback? onAudit;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: notices,
    builder: (context, _) => IconButton(
      tooltip: 'Notifications',
      icon: Badge.count(
        count: notices.unread,
        isLabelVisible: notices.unread > 0,
        backgroundColor: const Color(0xff78deaf),
        textColor: const Color(0xff101419),
        child: const Icon(
          Icons.notifications_none_rounded,
          color: Color(0xff24d6f5),
          size: 23,
        ),
      ),
      onPressed: () async {
        notices.markRead();
        final audit = await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            backgroundColor: const Color(0xff1b1d23),
            title: const Text('Notifications'),
            content: SizedBox(
              width: 340,
              child: ListenableBuilder(
                listenable: notices,
                builder: (context, _) {
                  final items = notices.items;
                  if (items.isEmpty) {
                    return const SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.notifications_none_rounded,
                            size: 36,
                            color: Color(0xffa995ff),
                          ),
                          SizedBox(height: 14),
                          Text(
                            "You're all caught up",
                            textAlign: TextAlign.center,
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                          SizedBox(height: 6),
                          Text(
                            'Updates from this workspace session will appear here.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              color: Color(0xffa6b0c3),
                            ),
                          ),
                        ],
                      ),
                    );
                  }
                  return SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final item in items)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(
                              Icons.check_circle_outline,
                              color: Color(0xff78deaf),
                            ),
                            title: Text(
                              item,
                              style: const TextStyle(fontSize: 14),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
            actions: [
              if (onAudit != null)
                TextButton(
                  onPressed: () => Navigator.pop(dialog, true),
                  child: const Text('Audit activity'),
                ),
              if (notices.items.isNotEmpty)
                TextButton(
                  onPressed: () {
                    notices.clear();
                    Navigator.pop(dialog);
                  },
                  child: const Text('Clear'),
                ),
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('Close'),
              ),
            ],
          ),
        );
        if (context.mounted && audit == true) onAudit?.call();
      },
    ),
  );
}
