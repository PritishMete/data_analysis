import 'package:flutter/cupertino.dart';

import 'glass_toast.dart';

export 'glass_toast.dart' show GlassToastType;

void showAppToast(BuildContext context, Object message, GlassToastType type) {
  if (!context.mounted) return;
  GlassToast.show(
    context,
    message: message.toString().replaceFirst('Bad state: ', ''),
    type: type,
    position: GlassToastPosition.top,
    icon: type == GlassToastType.success
        ? const Icon(CupertinoIcons.check_mark_circled)
        : null,
  );
}
