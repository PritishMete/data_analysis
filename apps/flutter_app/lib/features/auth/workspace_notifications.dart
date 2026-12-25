import 'swipe_actions.dart';
import 'package:flutter/material.dart';

class WorkspaceNotice {
  WorkspaceNotice(this.message);
  final String message;
  bool read = false;
}

/// Session-local notices. Only confirmed, user-facing action summaries enter here.
class WorkspaceNotifications extends ChangeNotifier {
  final _items = <WorkspaceNotice>[];

  int get unread => _items.where((item) => !item.read).length;
  List<WorkspaceNotice> get items => List.unmodifiable(_items);

  void record(String message) {
    _items.insert(0, WorkspaceNotice(message));
    if (_items.length > 20) _items.removeLast();

    notifyListeners();
  }

  void markRead(WorkspaceNotice item) {
    item.read = true;
    notifyListeners();
  }

  void dismiss(WorkspaceNotice item) {
    _items.remove(item);
    notifyListeners();
  }

  void clear() {
    _items.clear();
    notifyListeners();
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
                          SwipeActions(
                            key: ObjectKey(item),
                            right: 'Mark read',
                            left: 'Dismiss',
                            onRight: () => notices.markRead(item),
                            onLeft: () => notices.dismiss(item),
                            child: ListTile(
                              onTap: () => notices.markRead(item),
                              trailing: IconButton(
                                tooltip: 'Dismiss',
                                icon: const Icon(Icons.close, size: 18),
                                onPressed: () => notices.dismiss(item),
                              ),
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(
                                item.read
                                    ? Icons.check_circle_outline
                                    : Icons.circle,
                                size: 16,
                                color: Color(0xff78deaf),
                              ),
                              title: Text(
                                item.message,
                                style: const TextStyle(fontSize: 14),
                              ),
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
