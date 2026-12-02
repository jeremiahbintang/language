import 'package:flutter/material.dart';

import '../services/gemini_client.dart';
import '../services/grammar_service.dart';
import '../services/settings_store.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _store = SettingsStore();
  final _controller = TextEditingController();
  final _modelController = TextEditingController();
  final _markingModelController = TextEditingController();
  bool _obscure = true;

  @override
  void initState() {
    super.initState();
    _store.getApiKey().then((k) {
      if (mounted && k != null) _controller.text = k;
    });
    _store.getModel().then((m) {
      if (mounted && m != null) _modelController.text = m;
    });
    _store.getMarkingModel().then((m) {
      if (mounted && m != null) _markingModelController.text = m;
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _modelController.dispose();
    _markingModelController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    await _store.setApiKey(_controller.text);
    await _store.setModel(_modelController.text);
    await _store.setMarkingModel(_markingModelController.text);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Saved')));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text('Google Gemini', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          const Text(
            '"Explain grammar" and the Prüfung tab (writing tasks and marking) '
            'use Google Gemini. '
            'Get a free API key at aistudio.google.com (no credit card needed). '
            'The free tier has per-minute and daily limits; on the free tier '
            'Google may use requests to improve its models. '
            'The key is stored only on this device.',
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            obscureText: _obscure,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: 'Gemini API key',
              hintText: 'AIza…',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off),
                onPressed: () => setState(() => _obscure = !_obscure),
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _modelController,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: 'Model for explanations and tasks (optional)',
              hintText: GrammarService.defaultModel,
              helperText:
                  'Leave empty for ${GrammarService.defaultModel}. '
                  'Try gemini-flash-latest for better answers (lower free quota).',
              helperMaxLines: 2,
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _markingModelController,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: 'Model for marking exam texts (optional)',
              hintText: GeminiClient.markingModel,
              helperText:
                  'Leave empty for ${GeminiClient.markingModel}. '
                  'Its free quota is small (roughly 20 a day).',
              helperMaxLines: 2,
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              FilledButton(onPressed: _save, child: const Text('Save')),
              const SizedBox(width: 8),
              TextButton(
                onPressed: () {
                  _controller.clear();
                  _save();
                },
                child: const Text('Remove key'),
              ),
            ],
          ),
          const SizedBox(height: 32),
          Text('Sources', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          const Text(
            'News: tagesschau.de API\n'
            'Stories: Brüder Grimm via de.wikisource.org (public domain)\n'
            'Dictionary: de.wiktionary.org, en.wiktionary.org (CC BY-SA)\n'
            'Common words: FrequencyWords by Hermit Dave, OpenSubtitles 2018 (CC BY-SA 4.0)',
          ),
        ],
      ),
    );
  }
}
