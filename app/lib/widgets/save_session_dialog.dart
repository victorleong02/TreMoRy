import 'package:flutter/material.dart';

/// Asks whether to save. Returns the volunteer code ('' if left empty),
/// or null if the user chose the cancel button.
Future<String?> showSaveSessionDialog(
  BuildContext context, {
  required String title,
  String cancelText = 'Discard',
}) {
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        decoration: const InputDecoration(
          labelText: 'Volunteer code (optional)',
          hintText: 'e.g. V01',
          helperText: 'No names or personal details',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, null),
          child: Text(cancelText),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, controller.text.trim()),
          child: const Text('Save'),
        ),
      ],
    ),
  );
}