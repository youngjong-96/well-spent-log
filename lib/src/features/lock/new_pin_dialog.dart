import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/services/lock_service.dart';

// A null result cancels. An empty result requests removal after device auth.
Future<String?> showNewPinDialog(
  BuildContext context, {
  bool allowRemoval = false,
}) {
  var pin = '';
  var confirmation = '';
  String? errorText;
  return showDialog<String>(
    context: context,
    useRootNavigator: false,
    builder: (context) => StatefulBuilder(
      builder: (context, setDialogState) => AlertDialog(
        title: Text(allowRemoval ? 'PIN 다시 설정' : 'PIN 설정'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              autofocus: true,
              obscureText: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              maxLength: 8,
              onChanged: (value) => pin = value,
              decoration: InputDecoration(
                labelText: '숫자 4~8자리',
                errorText: errorText,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              obscureText: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              maxLength: 8,
              onChanged: (value) => confirmation = value,
              decoration: const InputDecoration(labelText: 'PIN 확인'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('취소'),
          ),
          if (allowRemoval)
            TextButton(
              onPressed: () => Navigator.pop(context, ''),
              child: const Text('PIN 잠금 끄기'),
            ),
          FilledButton(
            onPressed: () {
              if (!LockService.isValidPin(pin) || pin != confirmation) {
                setDialogState(() {
                  errorText = !LockService.isValidPin(pin)
                      ? '숫자 4~8자리를 입력해 주세요.'
                      : 'PIN이 서로 달라요.';
                });
                return;
              }
              Navigator.pop(context, pin);
            },
            child: const Text('저장'),
          ),
        ],
      ),
    ),
  );
}
