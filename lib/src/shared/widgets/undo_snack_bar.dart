import 'package:flutter/material.dart';

SnackBar buildUndoSnackBar({
  required Widget content,
  required SnackBarAction action,
}) {
  return SnackBar(
    content: content,
    action: action,
    persist: false,
    duration: const Duration(seconds: 3),
    behavior: SnackBarBehavior.floating,
  );
}
