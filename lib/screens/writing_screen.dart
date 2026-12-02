import 'dart:async';

import 'package:flutter/material.dart';

import '../services/exam_models.dart';
import '../services/exam_store.dart';
import 'feedback_screen.dart';

/// Write a text for a Schreiben task. The draft is saved as you type.
class WritingScreen extends StatefulWidget {
  final SchreibenAttempt attempt;
  const WritingScreen({super.key, required this.attempt});

  @override
  State<WritingScreen> createState() => _WritingScreenState();
}

class _WritingScreenState extends State<WritingScreen> {
  final _store = ExamStore();
  late final _controller = TextEditingController(text: widget.attempt.text);
  late SchreibenAttempt _attempt = widget.attempt;
  Timer? _saveDebounce;
  Timer? _clock;
  bool _submitting = false;

  SchreibenTeil get _teil => _attempt.teil;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onChanged);
    if (_attempt.timed) {
      _clock = Timer.periodic(
        const Duration(seconds: 1),
        (_) => setState(() {}),
      );
    }
  }

  @override
  void dispose() {
    _clock?.cancel();
    _saveDebounce?.cancel();
    if (!_submitting) _saveNow(); // keep what was typed last
    _controller.dispose();
    super.dispose();
  }

  void _onChanged() {
    setState(() {}); // word count
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 800), _saveNow);
  }

  Future<void> _saveNow() async {
    if (_controller.text == _attempt.text) return;
    _attempt = _attempt.copyWith(
      text: _controller.text,
      updated: DateTime.now(),
    );
    await _store.save(_attempt);
  }

  Duration get _remaining => _attempt.started
      .add(Duration(minutes: _teil.minutes))
      .difference(DateTime.now());

  Future<void> _submit() async {
    final words = countWords(_controller.text);
    if (words == 0) return;
    if (words < _teil.targetWords * 0.6) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Etwas kurz'),
          content: Text(
            'Your text has $words words; the task asks for about '
            '${_teil.targetWords}. Texts that are much too short lose points. '
            'Hand it in anyway?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Weiterschreiben'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Abgeben'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    _submitting = true;
    _saveDebounce?.cancel();
    _attempt = _attempt.copyWith(
      text: _controller.text,
      status: AttemptStatus.submitted,
      updated: DateTime.now(),
    );
    await _store.save(_attempt);
    if (!mounted) return;
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => FeedbackScreen(attempt: _attempt, autoMark: true),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final words = countWords(_controller.text);
    final target = _teil.targetWords;
    // Save before leaving so the Prüfung tab shows the latest draft.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        _saveDebounce?.cancel();
        await _saveNow();
        if (context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text('${_teil.label} · ${_attempt.task.topic}'),
          actions: [
            if (_attempt.timed)
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: Center(child: _Countdown(remaining: _remaining)),
              ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    TaskCard(task: _attempt.task),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _controller,
                      minLines: 10,
                      maxLines: null,
                      keyboardType: TextInputType.multiline,
                      textCapitalization: TextCapitalization.sentences,
                      // German text: the phone's English autocorrect would
                      // "fix" correct words and hide real mistakes.
                      autocorrect: false,
                      decoration: const InputDecoration(
                        hintText: 'Schreiben Sie hier Ihren Text…',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '$words / ~$target Wörter',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: words >= target * 0.8
                              ? Colors.green.shade700
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: words == 0 || _submitting ? null : _submit,
                      icon: const Icon(Icons.send),
                      label: const Text('Abgeben'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Countdown extends StatelessWidget {
  final Duration remaining;
  const _Countdown({required this.remaining});

  @override
  Widget build(BuildContext context) {
    final over = remaining.isNegative;
    final d = over ? Duration.zero : remaining;
    final mm = d.inMinutes.toString().padLeft(2, '0');
    final ss = (d.inSeconds % 60).toString().padLeft(2, '0');
    return Text(
      over ? 'Zeit ist um' : '$mm:$ss',
      style: TextStyle(
        fontWeight: FontWeight.w600,
        color: over || remaining.inMinutes < 2
            ? Theme.of(context).colorScheme.error
            : null,
      ),
    );
  }
}

/// The task as on the exam paper.
class TaskCard extends StatelessWidget {
  final SchreibenTask task;
  const TaskCard({super.key, required this.task});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectableText(task.situation, style: theme.textTheme.bodyLarge),
          if (task.stimulus != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.only(left: 10),
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(color: theme.colorScheme.primary, width: 3),
                ),
              ),
              child: SelectableText(
                task.stimulus!,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontStyle: FontStyle.italic,
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          for (final p in task.points)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('•  '),
                  Expanded(
                    child: SelectableText(p, style: theme.textTheme.bodyMedium),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
