import 'package:flutter/material.dart';

import '../services/errors.dart';
import '../services/gemini_client.dart';
import '../services/quiz.dart';
import '../services/settings_store.dart';
import 'api_key_prompt.dart';

/// Goethe-style comprehension questions about a text or recording:
/// generate → answer → check, with explanations. Results are saved.
class QuizSection extends StatefulWidget {
  final QuizKind kind;
  final String title;
  final String source;
  final List<String> paragraphs;

  /// Called when the answers have been checked.
  final VoidCallback? onChecked;

  /// For tests; defaults to a real [QuizService].
  final QuizService? service;

  const QuizSection({
    super.key,
    required this.kind,
    required this.title,
    required this.source,
    required this.paragraphs,
    this.onChecked,
    this.service,
  });

  @override
  State<QuizSection> createState() => _QuizSectionState();
}

class _QuizSectionState extends State<QuizSection>
    with AutomaticKeepAliveClientMixin {
  // Keep answers when the quiz scrolls out of view (e.g. to reread the text).
  @override
  bool get wantKeepAlive => true;

  List<QuizQuestion>? _questions;
  List<int?> _answers = [];
  bool _loading = false;
  bool _checked = false;
  String? _error;

  Future<void> _generate() async {
    final key = await requireApiKey(context, purpose: 'Exam questions');
    if (key == null || !mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final model =
          await SettingsStore().getModel() ?? GeminiClient.defaultModel;
      final qs = await (widget.service ?? QuizService()).generate(
        apiKey: key,
        model: model,
        kind: widget.kind,
        title: widget.title,
        paragraphs: widget.paragraphs,
      );
      _questions = qs;
      _answers = List.filled(qs.length, null);
      _checked = false;
    } catch (e) {
      _error = friendlyError(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _check() async {
    final qs = _questions!;
    setState(() => _checked = true);
    final now = DateTime.now();
    await QuizStore().save(
      QuizResult(
        id: now.microsecondsSinceEpoch.toString(),
        kind: widget.kind,
        title: widget.title,
        source: widget.source,
        date: now,
        questions: qs,
        answers: [for (final a in _answers) a ?? -1],
      ),
    );
    widget.onChecked?.call();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = Theme.of(context);
    final qs = _questions;
    final header = Text(
      '${widget.kind.label}verstehen · Prüfungsfragen',
      style: theme.textTheme.titleMedium,
    );

    if (qs == null || _loading) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          header,
          const SizedBox(height: 4),
          Text(
            '${QuizService.questionCount} questions like the Goethe B1 exam: '
            'richtig/falsch and a/b/c.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          if (_error != null) ...[
            Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            const SizedBox(height: 8),
          ],
          FilledButton.tonalIcon(
            onPressed: _loading ? null : _generate,
            icon: _loading
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.quiz_outlined),
            label: Text(
              _loading ? 'Gemini schreibt Fragen…' : 'Fragen erstellen',
            ),
          ),
        ],
      );
    }

    final correct = [
      for (var i = 0; i < qs.length; i++)
        if (_answers[i] == qs[i].correct) i,
    ].length;
    final allAnswered = _answers.every((a) => a != null);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        header,
        const SizedBox(height: 12),
        for (var i = 0; i < qs.length; i++)
          _QuestionCard(
            number: i + 1,
            question: qs[i],
            selected: _answers[i],
            checked: _checked,
            onSelect: (v) => setState(() => _answers[i] = v),
          ),
        const SizedBox(height: 8),
        if (!_checked)
          FilledButton.icon(
            onPressed: allAnswered ? _check : null,
            icon: const Icon(Icons.check),
            label: Text(
              allAnswered
                  ? 'Antworten prüfen'
                  : 'Beantworte alle Fragen (${_answers.where((a) => a != null).length}/${qs.length})',
            ),
          )
        else ...[
          _ResultBanner(correct: correct, total: qs.length),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _generate,
            icon: const Icon(Icons.refresh),
            label: const Text('Neue Fragen'),
          ),
        ],
      ],
    );
  }
}

class _QuestionCard extends StatelessWidget {
  final int number;
  final QuizQuestion question;
  final int? selected;
  final bool checked;
  final ValueChanged<int> onSelect;

  const _QuestionCard({
    required this.number,
    required this.question,
    required this.selected,
    required this.checked,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final q = question;
    final letters = q.type == QuestionType.multipleChoice;
    final right = selected == q.correct;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              letters ? '$number.' : '$number. Richtig oder falsch?',
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(height: 4),
            Text(q.prompt, style: theme.textTheme.bodyLarge),
            const SizedBox(height: 6),
            for (var o = 0; o < q.options.length; o++)
              _Option(
                label: letters
                    ? '${String.fromCharCode(97 + o)}) ${q.options[o]}'
                    : q.options[o],
                selected: selected == o,
                state: !checked
                    ? null
                    : o == q.correct
                    ? true
                    : selected == o
                    ? false
                    : null,
                onTap: checked ? null : () => onSelect(o),
              ),
            if (checked) ...[
              const SizedBox(height: 6),
              Text(
                right ? '✓ Richtig beantwortet' : '✗ Leider falsch',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: right
                      ? Colors.green.shade700
                      : theme.colorScheme.error,
                ),
              ),
              if (q.explanation.isNotEmpty) Text(q.explanation),
              if (q.evidence.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 4),
                  child: Text(
                    '„${q.evidence}“',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Option extends StatelessWidget {
  final String label;
  final bool selected;

  /// After checking: true = the right answer, false = picked but wrong.
  final bool? state;
  final VoidCallback? onTap;

  const _Option({
    required this.label,
    required this.selected,
    required this.state,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = switch (state) {
      true => Colors.green.shade700,
      false => theme.colorScheme.error,
      null => null,
    };
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Icon(
              state == true
                  ? Icons.check_circle
                  : state == false
                  ? Icons.cancel
                  : selected
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked,
              size: 20,
              color: color ?? (selected ? theme.colorScheme.primary : null),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(label, style: TextStyle(color: color)),
            ),
          ],
        ),
      ),
    );
  }
}

class _ResultBanner extends StatelessWidget {
  final int correct;
  final int total;
  const _ResultBanner({required this.correct, required this.total});

  @override
  Widget build(BuildContext context) {
    final pass = correct / total >= 0.6;
    final color = pass
        ? Colors.green.shade700
        : Theme.of(context).colorScheme.error;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        '$correct / $total richtig · ${(correct / total * 100).round()}%'
        '${pass ? ' · bestanden' : ' · unter 60%'}',
        style: TextStyle(color: color, fontWeight: FontWeight.w600),
      ),
    );
  }
}
