import 'dart:async';
import 'package:flutter/material.dart';

/// Shows a floating, swipe-dismissible SnackBar that ALWAYS auto-closes after [seconds]
/// even when a [SnackBarAction] is present or Android Accessibility services are active.
void showAutoSnack(
  BuildContext context,
  String message, {
  String? actionLabel,
  VoidCallback? onAction,
  Color? backgroundColor,
  int seconds = 3,
}) {
  final messenger = ScaffoldMessenger.of(context);
  messenger.clearSnackBars();
  final controller = messenger.showSnackBar(
    SnackBar(
      duration: Duration(seconds: seconds),
      behavior: SnackBarBehavior.floating,
      dismissDirection: DismissDirection.horizontal,
      showCloseIcon: true,
      backgroundColor: backgroundColor,
      content: Text(message),
      action: (actionLabel != null && onAction != null)
          ? SnackBarAction(
              label: actionLabel,
              onPressed: () {
                messenger.hideCurrentSnackBar();
                onAction();
              },
            )
          : null,
    ),
  );
  Timer(Duration(seconds: seconds), () {
    try {
      controller.close();
    } catch (_) {}
  });
}
