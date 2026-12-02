import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/errors.dart';
import '../services/exam_models.dart';
import '../services/exam_service.dart';
import '../services/exam_store.dart';
import '../services/gemini_client.dart';
import '../services/quiz.dart';
import '../services/settings_store.dart';
import '../services/sprechen_models.dart';
import '../services/sprechen_service.dart';
import '../widgets/api_key_prompt.dart';
import 'feedback_screen.dart';
import 'listening_screen.dart';
import 'news_screen.dart';
import 'sprechen_feedback_screen.dart';
import 'sprechen_screen.dart';
import 'writing_screen.dart';

/// "Prüfung" tab: Goethe-Zertifikat B1 practice (Schreiben for now).
class ExamScreen extends StatefulWidget {
  const ExamScreen({super.key});

  @override
  State<ExamScreen> createState() => ExamScreenState();
}

class ExamScreenState extends State<ExamScreen> {
  final _store = ExamStore();
  List<SchreibenAttempt>? _attempts;
  List<QuizResult> _quizzes = const [];
  List<SprechenSession> _sprechen = const [];

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    final a = await _store.all();
    final q = await QuizStore().all();
    final sp = await SprechenStore().all();
    if (mounted) {
      setState(() {
        _attempts = a;
        _quizzes = q;
        _sprechen = sp;
      });
    }
  }

  Future<void> _newTask(SchreibenTeil teil) async {
    final options = await showModalBottomSheet<_TaskOptions>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _NewTaskSheet(teil: teil),
    );
    if (options == null || !mounted) return;
    final key = await requireApiKey(context, purpose: 'Exam practice');
    if (key == null || !mounted) return;

    final settings = SettingsStore();
    final model = await settings.getModel() ?? GeminiClient.defaultModel;
    final recent = await _store.recentTopics();
    if (!mounted) return;
    final task = await showDialog<SchreibenTask>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _GeneratingDialog<SchreibenTask>(
        future: ExamService().generateTask(
          apiKey: key,
          model: model,
          teil: teil,
          ownTopic: options.topic,
          avoidTopics: recent,
        ),
      ),
    );
    if (task == null || !mounted) return;
    final now = DateTime.now();
    final attempt = SchreibenAttempt(
      id: now.microsecondsSinceEpoch.toString(),
      task: task,
      started: now,
      updated: now,
      timed: options.timed,
    );
    await _store.save(attempt);
    await _open(attempt);
  }

  Future<void> _open(SchreibenAttempt a) async {
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => a.status == AttemptStatus.draft
            ? WritingScreen(attempt: a)
            : FeedbackScreen(attempt: a),
      ),
    );
    await reload();
  }

  Future<void> _newSprechen(SprechenType type) async {
    final topic = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _TopicSheet(title: '${type.label} · ${type.title}'),
    );
    if (topic == null || !mounted) return;
    final key = await requireApiKey(context, purpose: 'Sprechen practice');
    if (key == null || !mounted) return;
    final model = await SettingsStore().getModel() ?? GeminiClient.defaultModel;
    final store = SprechenStore();
    final recent = await store.recentTopics();
    if (!mounted) return;
    final task = await showDialog<SprechenTask>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _GeneratingDialog<SprechenTask>(
        future: SprechenService().generateTask(
          apiKey: key,
          model: model,
          type: type,
          ownTopic: topic.isEmpty ? null : topic,
          avoidTopics: recent,
        ),
      ),
    );
    if (task == null || !mounted) return;
    final now = DateTime.now();
    final session = SprechenSession(
      id: now.microsecondsSinceEpoch.toString(),
      task: task,
      started: now,
      turns: [
        if (task.partnerOpening != null)
          SpeechTurn(Speaker.partner, task.partnerOpening!),
      ],
    );
    await store.save(session);
    await _openSprechen(session);
  }

  Future<void> _openSprechen(SprechenSession s) => _push(
    s.finished
        ? SprechenFeedbackScreen(session: s)
        : SprechenScreen(session: s),
  );

  Future<void> _push(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    await reload();
  }

  @override
  Widget build(BuildContext context) {
    final attempts = _attempts;
    if (attempts == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final theme = Theme.of(context);
    final open = attempts
        .where((a) => a.status != AttemptStatus.marked)
        .toList();
    final marked = attempts
        .where((a) => a.status == AttemptStatus.marked)
        .toList();

    return RefreshIndicator(
      onRefresh: reload,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Text('Goethe-Zertifikat B1', style: theme.textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            'Pass mark: 60% per module. Scores are Gemini\'s estimates.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          _QuizCard(
            kind: QuizKind.lesen,
            title: 'Lesen',
            description:
                'Read a news article or story, then answer exam-style '
                'questions at the end of the text.',
            results: _quizzes.where((r) => r.kind == QuizKind.lesen).toList(),
            buttonLabel: 'Artikel lesen',
            buttonIcon: Icons.newspaper_outlined,
            onStart: () => _push(
              Scaffold(
                appBar: AppBar(title: const Text('Lesen')),
                body: const NewsScreen(),
              ),
            ),
          ),
          _QuizCard(
            kind: QuizKind.hoeren,
            title: 'Hören',
            description:
                'Listen to a Deutsche Welle podcast and answer exam-style '
                'questions; the script is shown afterwards.',
            results: _quizzes.where((r) => r.kind == QuizKind.hoeren).toList(),
            buttonLabel: 'Podcast hören',
            buttonIcon: Icons.headphones_outlined,
            onStart: () => _push(const EpisodesScreen()),
          ),
          const SizedBox(height: 12),
          Text('Schreiben', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          for (final teil in SchreibenTeil.values)
            _TeilCard(
              teil: teil,
              marked: marked.where((a) => a.teil == teil).toList(),
              onNew: () => _newTask(teil),
            ),
          if (open.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text('Nicht fertig', style: theme.textTheme.titleSmall),
            for (final a in open) _AttemptTile(attempt: a, onTap: _open),
          ],
          if (marked.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text('Verlauf', style: theme.textTheme.titleSmall),
            for (final a in marked) _AttemptTile(attempt: a, onTap: _open),
          ],
          const SizedBox(height: 24),
          Text('Sprechen', style: theme.textTheme.titleMedium),
          const SizedBox(height: 2),
          Text(
            'Your recordings are sent to Google Gemini for transcription '
            'and feedback; on the free tier Google may use them to improve '
            'its models.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          for (final type in SprechenType.values)
            _SprechenCard(
              type: type,
              marked: [
                for (final s in _sprechen)
                  if (s.type == type && s.marked) s,
              ],
              onNew: () => _newSprechen(type),
            ),
          if (_sprechen.any((s) => !s.marked)) ...[
            const SizedBox(height: 8),
            Text('Nicht fertig', style: theme.textTheme.titleSmall),
            for (final s in _sprechen.where((s) => !s.marked))
              _SessionTile(session: s, onTap: _openSprechen),
          ],
          if (_sprechen.any((s) => s.marked)) ...[
            const SizedBox(height: 8),
            Text('Verlauf', style: theme.textTheme.titleSmall),
            for (final s in _sprechen.where((s) => s.marked))
              _SessionTile(session: s, onTap: _openSprechen),
          ],
          const SizedBox(height: 24),
          const _OfficialLinks(),
        ],
      ),
    );
  }
}

class _SprechenCard extends StatelessWidget {
  final SprechenType type;

  /// Marked sessions of this type, newest first.
  final List<SprechenSession> marked;
  final VoidCallback onNew;

  const _SprechenCard({
    required this.type,
    required this.marked,
    required this.onNew,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final last = marked.firstOrNull?.feedback;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${type.label} · ${type.title}',
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 2),
                      Text(type.description, style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
                if (last != null)
                  _ScoreBadge(
                    text: '≈ ${(last.fraction * 100).round()}%',
                    pass: last.fraction >= passFraction,
                  ),
              ],
            ),
            if (marked.length >= 2) ...[
              const SizedBox(height: 12),
              _Trend(
                fractions: [
                  for (final s in marked.take(10).toList().reversed)
                    s.feedback!.fraction,
                ],
              ),
            ],
            const SizedBox(height: 12),
            FilledButton.tonalIcon(
              onPressed: onNew,
              icon: const Icon(Icons.mic_none),
              label: const Text('Neue Übung'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SessionTile extends StatelessWidget {
  final SprechenSession session;
  final ValueChanged<SprechenSession> onTap;
  const _SessionTile({required this.session, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final s = session;
    final d = s.started;
    final f = s.feedback;
    final (String trailing, IconData icon) = f != null
        ? ('≈ ${(f.fraction * 100).round()}%', Icons.check_circle_outline)
        : s.finished
        ? ('Jetzt bewerten', Icons.hourglass_empty)
        : ('Weitermachen', Icons.mic_none);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon),
      title: Text('${s.type.label} · ${s.task.topic}'),
      subtitle: Text('${d.day}.${d.month}.${d.year}'),
      trailing: Text(trailing),
      onTap: () => onTap(s),
    );
  }
}

/// Asks for an optional own topic; pops with '' for a random one.
class _TopicSheet extends StatefulWidget {
  final String title;
  const _TopicSheet({required this.title});

  @override
  State<_TopicSheet> createState() => _TopicSheetState();
}

class _TopicSheetState extends State<_TopicSheet> {
  final _topic = TextEditingController();

  @override
  void dispose() {
    _topic.dispose();
    super.dispose();
  }

  void _submit() => Navigator.pop(context, _topic.text.trim());

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        20 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          TextField(
            controller: _topic,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(
              labelText: 'Eigenes Thema (optional)',
              hintText: 'Leave empty for a random B1 topic',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _submit,
            child: const Text('Aufgabe erstellen'),
          ),
        ],
      ),
    );
  }
}

/// Lesen or Hören: latest score, trend and a way to start.
class _QuizCard extends StatelessWidget {
  final QuizKind kind;
  final String title;
  final String description;

  /// Newest first.
  final List<QuizResult> results;
  final String buttonLabel;
  final IconData buttonIcon;
  final VoidCallback onStart;

  const _QuizCard({
    required this.kind,
    required this.title,
    required this.description,
    required this.results,
    required this.buttonLabel,
    required this.buttonIcon,
    required this.onStart,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final last = results.firstOrNull;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: theme.textTheme.titleMedium),
                      const SizedBox(height: 2),
                      Text(description, style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
                if (last != null)
                  _ScoreBadge(
                    text: '${last.correctCount}/${last.questions.length}',
                    pass: last.fraction >= passFraction,
                  ),
              ],
            ),
            if (results.length >= 2) ...[
              const SizedBox(height: 12),
              _Trend(
                fractions: [
                  for (final r in results.take(10).toList().reversed)
                    r.fraction,
                ],
              ),
            ],
            if (last != null) ...[
              const SizedBox(height: 8),
              Text(
                'Zuletzt: ${last.title}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 12),
            FilledButton.tonalIcon(
              onPressed: onStart,
              icon: Icon(buttonIcon),
              label: Text(buttonLabel),
            ),
          ],
        ),
      ),
    );
  }
}

class _TeilCard extends StatelessWidget {
  final SchreibenTeil teil;

  /// Marked attempts for this Teil, newest first.
  final List<SchreibenAttempt> marked;
  final VoidCallback onNew;

  const _TeilCard({
    required this.teil,
    required this.marked,
    required this.onNew,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final last = marked.firstOrNull?.marking;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${teil.label} · ${teil.title}',
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${teil.description} · ~${teil.targetWords} Wörter · '
                        '${teil.minutes} Min · ${teil.maxPoints} Punkte',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                if (last != null)
                  _ScoreBadge(
                    text:
                        '≈ ${formatPoints(last.pointsFor(teil))}/${teil.maxPoints}',
                    pass: last.fraction >= passFraction,
                  ),
              ],
            ),
            if (marked.length >= 2) ...[
              const SizedBox(height: 12),
              _Trend(
                fractions: [
                  for (final a in marked.take(10).toList().reversed)
                    a.marking!.fraction,
                ],
              ),
            ],
            const SizedBox(height: 12),
            FilledButton.tonalIcon(
              onPressed: onNew,
              icon: const Icon(Icons.edit_note),
              label: const Text('Neue Aufgabe'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bars for the latest scores (oldest left), with the 60% pass line.
class _Trend extends StatelessWidget {
  final List<double> fractions;
  const _Trend({required this.fractions});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const height = 48.0;
    return Semantics(
      label:
          'Last ${fractions.length} scores: '
          '${fractions.map((f) => '${(f * 100).round()}%').join(', ')}',
      child: SizedBox(
        height: height,
        child: Stack(
          children: [
            Positioned(
              left: 0,
              right: 0,
              bottom: height * passFraction,
              child: Container(height: 1, color: theme.colorScheme.outline),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final f in fractions)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: Container(
                        height: (height * f).clamp(2, height),
                        decoration: BoxDecoration(
                          color: f >= passFraction
                              ? Colors.green.shade600
                              : theme.colorScheme.error,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ScoreBadge extends StatelessWidget {
  final String text;
  final bool pass;
  const _ScoreBadge({required this.text, required this.pass});

  @override
  Widget build(BuildContext context) {
    final color = pass
        ? Colors.green.shade700
        : Theme.of(context).colorScheme.error;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        style: TextStyle(color: color, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _AttemptTile extends StatelessWidget {
  final SchreibenAttempt attempt;
  final ValueChanged<SchreibenAttempt> onTap;
  const _AttemptTile({required this.attempt, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final a = attempt;
    final m = a.marking;
    final d = a.started;
    final date = '${d.day}.${d.month}.${d.year}';
    final (String trailing, IconData icon) = switch (a.status) {
      AttemptStatus.draft => ('Weiterschreiben', Icons.edit_outlined),
      AttemptStatus.submitted => ('Jetzt bewerten', Icons.hourglass_empty),
      AttemptStatus.marked => (
        '≈ ${formatPoints(m!.pointsFor(a.teil))}/${a.teil.maxPoints}',
        Icons.check_circle_outline,
      ),
    };
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon),
      title: Text('${a.teil.label} · ${a.task.topic}'),
      subtitle: Text('$date · ${a.wordCount} Wörter'),
      trailing: Text(trailing),
      onTap: () => onTap(a),
    );
  }
}

class _OfficialLinks extends StatelessWidget {
  const _OfficialLinks();

  static const _links = [
    (
      'Modellsatz (PDF)',
      'https://www.goethe.de/pro/relaunch/prf/materialien/B1/b1_modellsatz_erwachsene.pdf',
    ),
    (
      'Übungssatz (PDF)',
      'https://www.goethe.de/pro/relaunch/prf/materialien/B1/B1_Uebungssatz_Erwachsene.pdf',
    ),
    ('Online-Training', 'https://www.goethe.de/de/spr/prf/ueb/pb1.html'),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Offizielle Übungstests', style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        Text(
          'For a full mock exam, do an official practice test about 2–3 weeks '
          'before the exam. Its sample answers are also a good check of how '
          'well the app\'s estimates match.',
          style: theme.textTheme.bodySmall,
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final (label, url) in _links)
              ActionChip(
                avatar: const Icon(Icons.open_in_new, size: 16),
                label: Text(label),
                onPressed: () async {
                  final ok = await launchUrl(
                    Uri.parse(url),
                    mode: LaunchMode.externalApplication,
                  );
                  if (!ok && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Could not open $url')),
                    );
                  }
                },
              ),
          ],
        ),
      ],
    );
  }
}

class _TaskOptions {
  final String? topic;
  final bool timed;
  const _TaskOptions(this.topic, this.timed);
}

class _NewTaskSheet extends StatefulWidget {
  final SchreibenTeil teil;
  const _NewTaskSheet({required this.teil});

  @override
  State<_NewTaskSheet> createState() => _NewTaskSheetState();
}

class _NewTaskSheetState extends State<_NewTaskSheet> {
  final _topic = TextEditingController();
  bool _timed = false;

  @override
  void dispose() {
    _topic.dispose();
    super.dispose();
  }

  void _submit() => Navigator.pop(
    context,
    _TaskOptions(
      _topic.text.trim().isEmpty ? null : _topic.text.trim(),
      _timed,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = widget.teil;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        20 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('${t.label} · ${t.title}', style: theme.textTheme.titleLarge),
          const SizedBox(height: 16),
          TextField(
            controller: _topic,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(
              labelText: 'Eigenes Thema (optional)',
              hintText: 'Leave empty for a random B1 topic',
              border: OutlineInputBorder(),
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('Mit Zeitlimit (${t.minutes} Min)'),
            subtitle: const Text('Like in the exam'),
            value: _timed,
            onChanged: (v) => setState(() => _timed = v),
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: _submit,
            child: const Text('Aufgabe erstellen'),
          ),
        ],
      ),
    );
  }
}

/// Waits for task generation; pops with the task, or shows the error.
class _GeneratingDialog<T> extends StatefulWidget {
  final Future<T> future;
  const _GeneratingDialog({required this.future});

  @override
  State<_GeneratingDialog<T>> createState() => _GeneratingDialogState<T>();
}

class _GeneratingDialogState<T> extends State<_GeneratingDialog<T>> {
  Object? _error;

  @override
  void initState() {
    super.initState();
    widget.future.then(
      (t) {
        if (mounted) Navigator.pop(context, t);
      },
      onError: (Object e) {
        if (mounted) setState(() => _error = e);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    if (error != null) {
      return AlertDialog(
        title: const Text('Keine Aufgabe'),
        content: Text(friendlyError(error)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      );
    }
    return const AlertDialog(
      content: Row(
        children: [
          SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          SizedBox(width: 16),
          Expanded(child: Text('Gemini schreibt eine Aufgabe…')),
        ],
      ),
    );
  }
}
