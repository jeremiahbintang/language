import 'package:flutter/material.dart';

import '../services/card_store.dart';
import '../services/errors.dart';
import '../services/exam_models.dart';
import '../services/exam_service.dart';
import '../services/exam_store.dart';
import '../services/gemini_client.dart';
import '../services/settings_store.dart';
import '../widgets/api_key_prompt.dart';
import 'writing_screen.dart' show TaskCard;

/// Marking of a handed-in text. Marks it (again) if it isn't marked yet.
class FeedbackScreen extends StatefulWidget {
  final SchreibenAttempt attempt;

  /// Start marking straight away (right after handing in).
  final bool autoMark;

  const FeedbackScreen({
    super.key,
    required this.attempt,
    this.autoMark = false,
  });

  @override
  State<FeedbackScreen> createState() => _FeedbackScreenState();
}

class _FeedbackScreenState extends State<FeedbackScreen> {
  final _store = ExamStore();
  final _cards = CardStore();
  late SchreibenAttempt _attempt = widget.attempt;
  bool _marking = false;
  String? _error;
  final _savedCards = <String>{};

  @override
  void initState() {
    super.initState();
    _loadSavedCards();
    if (widget.autoMark && _attempt.status != AttemptStatus.marked) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _mark());
    }
  }

  Future<void> _loadSavedCards() async {
    final ids = {for (final c in await _cards.all()) c.id};
    final mine = _attempt.marking?.mistakes.map((m) => m.cardId) ?? [];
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
      final marking = await ExamService().mark(
        apiKey: key,
        model: model,
        attempt: _attempt,
      );
      _attempt = _attempt.copyWith(
        status: AttemptStatus.marked,
        marking: marking,
        updated: DateTime.now(),
      );
      await _store.save(_attempt);
      await _loadSavedCards();
    } catch (e) {
      _error = friendlyError(e);
    }
    if (mounted) setState(() => _marking = false);
  }

  Future<void> _saveCard(Mistake m) async {
    final t = _attempt.task;
    await _cards.add(
      m.toFlashcard(source: 'Schreiben ${t.teil.label}: ${t.topic}'),
    );
    if (mounted) setState(() => _savedCards.add(m.cardId));
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Versuch löschen?'),
        content: const Text('The text and its marking will be removed.'),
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
    await _store.remove(_attempt.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final a = _attempt;
    final m = a.marking;
    return Scaffold(
      appBar: AppBar(
        title: Text('${a.teil.label} · ${a.task.topic}'),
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
          if (m == null)
            _Unmarked(marking: _marking, error: _error, onMark: _mark)
          else ...[
            _ScoreHeader(teil: a.teil, marking: m, words: a.wordCount),
            const SizedBox(height: 12),
            if (m.summary.isNotEmpty) Text(m.summary),
            const SizedBox(height: 12),
            for (final c in m.criteria) _CriterionRow(result: c),
            if (m.mistakes.isNotEmpty) ...[
              const SizedBox(height: 20),
              Text(
                'Fehler (${m.mistakes.length})',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              for (final mistake in m.mistakes)
                _MistakeCard(
                  mistake: mistake,
                  saved: _savedCards.contains(mistake.cardId),
                  onSave: () => _saveCard(mistake),
                ),
            ],
            const SizedBox(height: 12),
            _Expandable(
              title: 'Korrigierter Text',
              initiallyExpanded: m.mistakes.isEmpty,
              child: SelectableText(m.correctedText),
            ),
          ],
          _Expandable(
            title: 'Dein Text (${a.wordCount} Wörter)',
            child: SelectableText(a.text),
          ),
          _Expandable(
            title: 'Aufgabe',
            child: TaskCard(task: a.task),
          ),
        ],
      ),
    );
  }
}

class _Unmarked extends StatelessWidget {
  final bool marking;
  final String? error;
  final VoidCallback onMark;
  const _Unmarked({
    required this.marking,
    required this.error,
    required this.onMark,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (marking) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 32),
        child: Column(
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('Gemini bewertet deinen Text…'),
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
            error != null
                ? 'Marking failed: $error'
                : 'Not marked yet. Your text is saved.',
            style: error != null
                ? TextStyle(color: theme.colorScheme.error)
                : null,
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Your text is saved; you can mark it later from the '
                'Prüfung tab.',
                style: theme.textTheme.bodySmall,
              ),
            ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: onMark,
            icon: const Icon(Icons.grading),
            label: const Text('Jetzt bewerten'),
          ),
        ],
      ),
    );
  }
}

class _ScoreHeader extends StatelessWidget {
  final SchreibenTeil teil;
  final Marking marking;
  final int words;
  const _ScoreHeader({
    required this.teil,
    required this.marking,
    required this.words,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pass = marking.fraction >= passFraction;
    final color = pass ? Colors.green.shade700 : theme.colorScheme.error;
    final pct = (marking.fraction * 100).round();
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '≈ ${formatPoints(marking.pointsFor(teil))} / '
                  '${teil.maxPoints} Punkte',
                  style: theme.textTheme.headlineSmall?.copyWith(color: color),
                ),
                const SizedBox(height: 2),
                Text(
                  '$pct% · ${pass ? 'bestanden' : 'unter 60%'} · estimate',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
          Icon(
            pass ? Icons.check_circle : Icons.trending_up,
            color: color,
            size: 32,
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
                Text(result.comment, style: theme.textTheme.bodyMedium),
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
            const SizedBox(height: 4),
            Text(
              m.original,
              style: TextStyle(
                color: theme.colorScheme.error,
                decoration: TextDecoration.lineThrough,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              m.correction,
              style: TextStyle(
                color: Colors.green.shade700,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(m.explanation, style: theme.textTheme.bodyMedium),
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

class _Expandable extends StatelessWidget {
  final String title;
  final Widget child;
  final bool initiallyExpanded;
  const _Expandable({
    required this.title,
    required this.child,
    this.initiallyExpanded = false,
  });

  @override
  Widget build(BuildContext context) => ExpansionTile(
    tilePadding: EdgeInsets.zero,
    childrenPadding: const EdgeInsets.only(bottom: 12),
    expandedCrossAxisAlignment: CrossAxisAlignment.start,
    initiallyExpanded: initiallyExpanded,
    title: Text(title),
    children: [child],
  );
}
