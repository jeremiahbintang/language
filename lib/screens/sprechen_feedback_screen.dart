import 'package:flutter/material.dart';

import '../services/card_store.dart';
import '../services/errors.dart';
import '../services/exam_models.dart';
import '../services/gemini_client.dart';
import '../services/settings_store.dart';
import '../services/sprechen_models.dart';
import '../services/sprechen_service.dart';
import '../widgets/api_key_prompt.dart';
import '../widgets/clip_player.dart';

/// Feedback for a speaking session; marks it if it isn't marked yet.
class SprechenFeedbackScreen extends StatefulWidget {
  final SprechenSession session;
  final bool autoMark;
  const SprechenFeedbackScreen({
    super.key,
    required this.session,
    this.autoMark = false,
  });

  @override
  State<SprechenFeedbackScreen> createState() => _SprechenFeedbackScreenState();
}

class _SprechenFeedbackScreenState extends State<SprechenFeedbackScreen> {
  final _store = SprechenStore();
  final _cards = CardStore();
  late SprechenSession _s = widget.session;
  bool _marking = false;
  String? _error;
  final _savedCards = <String>{};

  @override
  void initState() {
    super.initState();
    _loadSavedCards();
    if (widget.autoMark && !_s.marked) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _mark());
    }
  }

  Future<void> _loadSavedCards() async {
    final ids = {for (final c in await _cards.all()) c.id};
    final mine = _s.feedback?.mistakes.map((m) => m.cardId) ?? [];
    if (mounted) setState(() => _savedCards.addAll(mine.where(ids.contains)));
  }

  Future<void> _mark() async {
    final key = await requireApiKey(context, purpose: 'Marking');
    if (key == null || !mounted) return;
    setState(() {
      _marking = true;
      _error = null;
    });
    try {
      final model =
          await SettingsStore().getMarkingModel() ?? GeminiClient.markingModel;
      _s = await SprechenService().mark(apiKey: key, model: model, session: _s);
      await _store.save(_s);
      await _loadSavedCards();
    } catch (e) {
      _error = friendlyError(e);
    }
    if (mounted) setState(() => _marking = false);
  }

  Future<void> _saveCard(Mistake m) async {
    await _cards.add(
      m.toFlashcard(source: 'Sprechen ${_s.type.label}: ${_s.task.topic}'),
    );
    if (mounted) setState(() => _savedCards.add(m.cardId));
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Übung löschen?'),
        content: const Text('The recordings and feedback will be removed.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Löschen'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _store.remove(_s.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final f = _s.feedback;
    return Scaffold(
      appBar: AppBar(
        title: Text('${_s.type.label} · ${_s.task.topic}'),
        actions: [
          IconButton(
            tooltip: 'Löschen',
            icon: const Icon(Icons.delete_outline),
            onPressed: _delete,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          if (f == null)
            _unmarked(theme)
          else ...[
            _Header(feedback: f),
            const SizedBox(height: 12),
            if (f.summary.isNotEmpty) Text(f.summary),
            for (final p in f.parts) ...[
              const SizedBox(height: 16),
              Text(
                'Teil ${p.teil} · ≈ ${formatPoints(p.points)}/${p.maxPoints}',
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              for (final c in p.criteria) _CriterionRow(result: c),
            ],
            const SizedBox(height: 8),
            _CriterionRow(result: f.aussprache),
            Text(
              'Pronunciation is a rough estimate from the recording.',
              style: theme.textTheme.bodySmall,
            ),
            if (f.betterPhrases.isNotEmpty) ...[
              const SizedBox(height: 20),
              Text('Besser sagen', style: theme.textTheme.titleMedium),
              const SizedBox(height: 6),
              for (final p in f.betterPhrases)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text('• $p'),
                ),
            ],
            if (f.mistakes.isNotEmpty) ...[
              const SizedBox(height: 20),
              Text(
                'Fehler (${f.mistakes.length})',
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              for (final m in f.mistakes)
                _MistakeCard(
                  mistake: m,
                  saved: _savedCards.contains(m.cardId),
                  onSave: () => _saveCard(m),
                ),
            ],
          ],
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            initiallyExpanded: f == null,
            title: const Text('Gespräch'),
            children: [
              for (final t in _s.turns)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(switch (t.speaker) {
                    Speaker.user => 'Du',
                    Speaker.partner => _s.task.partnerName ?? 'Partner',
                    Speaker.examiner => 'Prüferin',
                  }, style: theme.textTheme.labelMedium),
                  subtitle: Text(
                    t.text.isNotEmpty ? t.text : '(not transcribed yet)',
                  ),
                  trailing: t.audioPath != null
                      ? ClipPlayer(path: t.audioPath!)
                      : null,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _unmarked(ThemeData theme) {
    if (_marking) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 32),
        child: Column(
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('Gemini hört sich deine Aufnahmen an…'),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _error != null
                ? 'Marking failed: $_error'
                : 'Not marked yet. Your recordings are saved.',
            style: _error != null
                ? TextStyle(color: theme.colorScheme.error)
                : null,
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _mark,
            icon: const Icon(Icons.grading),
            label: const Text('Jetzt bewerten'),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final SprechenFeedback feedback;
  const _Header({required this.feedback});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pass = feedback.fraction >= passFraction;
    final color = pass ? Colors.green.shade700 : theme.colorScheme.error;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '≈ ${formatPoints(feedback.points)} / ${feedback.maxPoints} Punkte',
            style: theme.textTheme.headlineSmall?.copyWith(color: color),
          ),
          Text(
            '${(feedback.fraction * 100).round()}% · '
            '${pass ? 'bestanden' : 'unter 60%'} · estimate, incl. '
            'Aussprache ($ausspracheMaxPoints P.)',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _CriterionRow extends StatelessWidget {
  final CriterionResult result;
  const _CriterionRow({required this.result});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final good = result.band.share >= passFraction;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: good
                ? Colors.green.shade100
                : theme.colorScheme.errorContainer,
            child: Text(
              result.band.letter,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: good
                    ? Colors.green.shade900
                    : theme.colorScheme.onErrorContainer,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(result.name, style: theme.textTheme.titleSmall),
                Text(result.comment),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MistakeCard extends StatelessWidget {
  final Mistake mistake;
  final bool saved;
  final VoidCallback onSave;
  const _MistakeCard({
    required this.mistake,
    required this.saved,
    required this.onSave,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final m = mistake;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (m.category.isNotEmpty)
              Text(
                m.category,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            Text(
              m.original,
              style: TextStyle(
                color: theme.colorScheme.error,
                decoration: TextDecoration.lineThrough,
              ),
            ),
            Text(
              m.correction,
              style: TextStyle(
                color: Colors.green.shade700,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(m.explanation),
            if (m.canBeCard)
              Align(
                alignment: Alignment.centerRight,
                child: saved
                    ? TextButton.icon(
                        onPressed: null,
                        icon: const Icon(Icons.check),
                        label: const Text('Karte gespeichert'),
                      )
                    : TextButton.icon(
                        onPressed: onSave,
                        icon: const Icon(Icons.add_card),
                        label: const Text('Als Karte lernen'),
                      ),
              ),
          ],
        ),
      ),
    );
  }
}
