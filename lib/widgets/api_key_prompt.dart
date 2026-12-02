import 'package:flutter/material.dart';

import '../screens/settings_screen.dart';
import '../services/settings_store.dart';

/// Returns the saved Gemini API key. If there is none, explains why it's
/// needed, offers to open Settings, and returns null.
Future<String?> requireApiKey(BuildContext context, {String? purpose}) async {
  final key = await SettingsStore().getApiKey();
  if (key != null || !context.mounted) return key;
  final go = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('API key needed'),
      content: Text(
        '${purpose ?? 'This'} uses Google Gemini. Add a free API key from '
        'aistudio.google.com in Settings.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(c, true),
          child: const Text('Settings'),
        ),
      ],
    ),
  );
  if (go == true && context.mounted) {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const SettingsScreen()));
  }
  return null;
}
