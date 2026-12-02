import 'package:flutter/material.dart';

import '../services/audio_files.dart';
import '../services/errors.dart';
import '../services/gemini_client.dart';
import '../services/settings_store.dart';
import '../services/sprechen_models.dart';
import '../services/sprechen_service.dart';
import '../services/tts.dart';
import '../widgets/api_key_prompt.dart';
import '../widgets/clip_player.dart';
import '../widgets/record_button.dart';
import 'sprechen_feedback_screen.dart';

/// A speaking session: Teil 1 (dialogue with a partner) or Teil 2 + 3
/// (presentation, then the examiner's question). Saved after every step.
class SprechenScreen extends StatefulWidget {
  final SprechenSession session;
  const SprechenScreen({super.key, required this.session});

  @override
  State<SprechenScreen> createState() => _SprechenScreenState();
}

class _SprechenScreenState extends State<SprechenScreen> {
  final _store = SprechenStore();
  final _service = SprechenService();
  final _tts = GermanTts.instance;
  final _scroll = ScrollController();
  late SprechenSession _s = widget.session;
  bool _busy = false;
  String? _error;
  bool _noVoice = false;

  SprechenTask get _task => _s.task;
  bool get _planen => _task.type == SprechenType.planen;

  /// The learner's last turn hasn't been answered/transcribed yet (e.g. the
  /// request failed or the app was closed).
  bool get _pendingTurn {
    final last = _s.turns.lastOrNull;
    if (last == null || last.speaker != Speaker.user) return false;
    if (_planen) return true;
    return _s.userTurns.length == 1; // presentation without question
  }

  @override
  void initState() {
    super.initState();
    _tts.ready.then((ok) {
      if (mounted) setState(() => _noVoice = !ok);
    });
    // Teil 1 starts with the partner speaking.
    final last = _s.turns.lastOrNull;
    if (!_s.finished && last != null && last.speaker != Speaker.user) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _say(last.text));
    }
  }

  @override
  void dispose() {
    _tts.stop();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _say(String text) async {
    final ok = await _tts.speak(text);
    if (!ok && mounted) setState(() => _noVoice = true);
  }

  Future<void> _save(SprechenSession s) async {
    _s = s;
    await _store.save(s);
    if (mounted) setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<String> _nextPath() => recordingPath(_s.id, _s.turns.length);

  Future<void> _onRecorded(String path, Duration duration) async {
    await _save(
      _s.copyWith(
        turns: [
          ..._s.turns,
          SpeechTurn(Speaker.user, '', audioPath: path, duration: duration),
        ],
      ),
    );
    if (!_planen && _s.userTurns.length == 2) {
      // Answer to the examiner recorded: Teil 2 + 3 done.
      await _finish();
      return;
    }
    await _respond();
  }

  /// Sends the learner's last turn to Gemini: the examiner's question after
  /// the presentation, or the partner's reply in Teil 1.
  Future<void> _respond() async {
    final key = await requireApiKey(context, purpose: 'Sprechen practice');
    if (key == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final model =
          await SettingsStore().getModel() ?? GeminiClient.defaultModel;
      final turns = List.of(_s.turns);
      final last = turns.removeLast();
      if (_planen) {
        final r = await _service.partnerTurn(
          apiKey: key,
          model: model,
          task: _task,
          history: turns,
          turnPath: last.audioPath!,
          userTurnNumber: _s.userTurns.length,
        );
        await _save(
          _s.copyWith(
            turns: [
              ...turns,
              last.withText(r.transcript),
              SpeechTurn(Speaker.partner, r.reply),
            ],
          ),
        );
        _say(r.reply);
        if (r.finished) await _save(_s.copyWith(finished: true));
      } else {
        final r = await _service.examinerQuestion(
          apiKey: key,
          model: model,
          task: _task,
          presentationPath: last.audioPath!,
        );
        await _save(
          _s.copyWith(
            turns: [
              ...turns,
              last.withText(r.transcript),
              SpeechTurn(Speaker.examiner, r.question),
            ],
          ),
        );
        _say(r.question);
      }
    } catch (e) {
      _error = friendlyError(e);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _finish() async {
    await _tts.stop();
    await _save(_s.copyWith(finished: true));
    if (!mounted) return;
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => SprechenFeedbackScreen(session: _s, autoMark: true),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text('${_task.type.label} · ${_task.topic}')),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.all(16),
                children: [
                  _TaskCard(task: _task),
                  if (_noVoice)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'No German voice found for text-to-speech, so '
                        '${_planen ? 'your partner' : 'the examiner'} is shown '
                        'as text only. You can install one in Android '
                        'Settings → Text-to-speech.',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  const SizedBox(height: 16),
                  for (final t in _s.turns) _TurnBubble(turn: t, onSay: _say),
                  if (_busy)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          SizedBox(width: 12),
                          Text('Gemini hört zu…'),
                        ],
                      ),
                    ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        _error!,
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: _controls(context),
            ),
          ],
        ),
      ),
    );
  }

  Widget _controls(BuildContext context) {
    if (!recordingSupported) {
      return const Text('Speaking practice needs the Android app.');
    }
    if (_s.finished) {
      return FilledButton.icon(
        onPressed: _finish,
        icon: const Icon(Icons.grading),
        label: const Text('Bewerten lassen'),
      );
    }
    if (_pendingTurn) {
      return FilledButton.tonalIcon(
        onPressed: _busy ? null : _respond,
        icon: const Icon(Icons.refresh),
        label: const Text('Erneut senden'),
      );
    }
    final userTurns = _s.userTurns.length;
    if (_planen) {
      return Row(
        children: [
          Expanded(
            child: RecordButton(
              label: 'Antworten',
              maxDuration: const Duration(seconds: 90),
              pathFor: _nextPath,
              onRecorded: _onRecorded,
              enabled: !_busy,
            ),
          ),
          if (userTurns >= 2) ...[
            const SizedBox(width: 8),
            TextButton(
              onPressed: _busy ? null : _finish,
              child: const Text('Beenden'),
            ),
          ],
        ],
      );
    }
    return userTurns == 0
        ? RecordButton(
            label: 'Präsentation aufnehmen (~3 Min)',
            maxDuration: const Duration(minutes: 5),
            pathFor: _nextPath,
            onRecorded: _onRecorded,
            enabled: !_busy,
          )
        : RecordButton(
            label: 'Antwort aufnehmen',
            maxDuration: const Duration(minutes: 2),
            pathFor: _nextPath,
            onRecorded: _onRecorded,
            enabled: !_busy,
          );
  }
}

/// The task as on the exam paper.
class _TaskCard extends StatelessWidget {
  final SprechenTask task;
  const _TaskCard({required this.task});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final planen = task.type == SprechenType.planen;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            planen
                ? 'Gemeinsam etwas planen'
                : 'Ein Thema präsentieren (ca. 3 Minuten)',
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(height: 6),
          Text(task.situation, style: theme.textTheme.bodyLarge),
          const SizedBox(height: 8),
          for (final (i, p) in task.points.indexed)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(planen ? '•  ' : 'Folie ${i + 1}:  '),
                  Expanded(child: Text(p)),
                ],
              ),
            ),
          if (planen && task.partnerName != null) ...[
            const SizedBox(height: 8),
            Text(
              'Your partner: ${task.partnerName} (Gemini). Answer by voice; '
              'try to agree on every point.',
              style: theme.textTheme.bodySmall,
            ),
          ],
          if (!planen) ...[
            const SizedBox(height: 8),
            Text(
              'Take a few minutes to prepare, then record. Afterwards the '
              'examiner asks you a question about your presentation (Teil 3).',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

class _TurnBubble extends StatelessWidget {
  final SpeechTurn turn;
  final void Function(String) onSay;
  const _TurnBubble({required this.turn, required this.onSay});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mine = turn.speaker == Speaker.user;
    final who = switch (turn.speaker) {
      Speaker.user => 'Du',
      Speaker.partner => 'Partner',
      Speaker.examiner => 'Prüferin',
    };
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.82,
        ),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        decoration: BoxDecoration(
          color: mine
              ? theme.colorScheme.primaryContainer
              : theme.colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(who, style: theme.textTheme.labelSmall),
                  const SizedBox(height: 2),
                  Text(
                    turn.text.isNotEmpty
                        ? turn.text
                        : mine
                        ? '🎙 Aufnahme${turn.duration != null ? ' · ${turn.duration!.inSeconds} s' : ''}'
                        : '',
                  ),
                ],
              ),
            ),
            if (mine && turn.audioPath != null)
              ClipPlayer(path: turn.audioPath!)
            else if (!mine)
              IconButton(
                tooltip: 'Nochmal anhören',
                icon: const Icon(Icons.volume_up_outlined),
                onPressed: () => onSay(turn.text),
              ),
          ],
        ),
      ),
    );
  }
}
