import 'exam_models.dart';

/// The two practice formats for Goethe-Zertifikat B1 Sprechen.
enum SprechenType {
  /// Teil 1: plan something together with a partner (Gemini).
  planen(
    title: 'Gemeinsam etwas planen',
    label: 'Teil 1',
    description: 'Plan something with a partner, about 6 turns',
  ),

  /// Teil 2 (presentation) followed by Teil 3 (questions about it).
  praesentation(
    title: 'Präsentation + Fragen',
    label: 'Teil 2 + 3',
    description: 'Present a topic (~3 min), then answer a question',
  );

  final String title;
  final String label;
  final String description;
  const SprechenType({
    required this.title,
    required this.label,
    required this.description,
  });
}

/// Points of each part in the 100-point Sprechen module. Aussprache
/// (pronunciation) is judged across the whole exam.
const sprechenTeilPoints = {1: 28, 2: 40, 3: 16};
const ausspracheMaxPoints = 16;

/// The task for a session.
class SprechenTask {
  final SprechenType type;
  final String topic;

  /// Teil 1: the situation ("Sie möchten mit … planen."). Teil 2: the
  /// presentation question.
  final String situation;

  /// Teil 1: the planning points (Wann? Wo? …). Teil 2: the five slides.
  final List<String> points;

  /// Teil 1: the partner's name and opening line.
  final String? partnerName;
  final String? partnerOpening;

  const SprechenTask({
    required this.type,
    required this.topic,
    required this.situation,
    required this.points,
    this.partnerName,
    this.partnerOpening,
  });

  Map<String, dynamic> toJson() => {
    'type': type.name,
    'topic': topic,
    'situation': situation,
    'points': points,
    'partnerName': partnerName,
    'partnerOpening': partnerOpening,
  };

  factory SprechenTask.fromJson(Map<String, dynamic> j) => SprechenTask(
    type: SprechenType.values.firstWhere(
      (t) => t.name == j['type'],
      orElse: () => SprechenType.praesentation,
    ),
    topic: (j['topic'] as String? ?? '').trim(),
    situation: (j['situation'] as String? ?? '').trim(),
    points: [
      for (final p in (j['points'] as List? ?? []))
        if ('$p'.trim().isNotEmpty) '$p'.trim(),
    ],
    partnerName: _nonEmpty(j['partnerName'] as String?),
    partnerOpening: _nonEmpty(j['partnerOpening'] as String?),
  );
}

enum Speaker { user, partner, examiner }

/// One utterance. The learner's turns have a recording; their text is the
/// transcript Gemini made of it (empty until transcribed).
class SpeechTurn {
  final Speaker speaker;
  final String text;
  final String? audioPath;
  final Duration? duration;

  const SpeechTurn(this.speaker, this.text, {this.audioPath, this.duration});

  SpeechTurn withText(String t) =>
      SpeechTurn(speaker, t, audioPath: audioPath, duration: duration);

  Map<String, dynamic> toJson() => {
    'speaker': speaker.name,
    'text': text,
    'audioPath': audioPath,
    'durationMs': duration?.inMilliseconds,
  };

  factory SpeechTurn.fromJson(Map<String, dynamic> j) => SpeechTurn(
    Speaker.values.firstWhere(
      (s) => s.name == j['speaker'],
      orElse: () => Speaker.user,
    ),
    j['text'] as String? ?? '',
    audioPath: j['audioPath'] as String?,
    duration: j['durationMs'] == null
        ? null
        : Duration(milliseconds: (j['durationMs'] as num).toInt()),
  );
}

/// Marks for one exam part.
class PartResult {
  final int teil;
  final List<CriterionResult> criteria;
  const PartResult(this.teil, this.criteria);

  int get maxPoints => sprechenTeilPoints[teil] ?? 0;

  double get fraction => criteria.isEmpty
      ? 0
      : criteria.map((c) => c.band.share).reduce((a, b) => a + b) /
            criteria.length;

  double get points => (fraction * maxPoints * 2).round() / 2;

  Map<String, dynamic> toJson() => {
    'teil': teil,
    'criteria': criteria.map((c) => c.toJson()).toList(),
  };

  factory PartResult.fromJson(Map<String, dynamic> j) =>
      PartResult((j['teil'] as num?)?.toInt() ?? 0, [
        for (final c in (j['criteria'] as List? ?? []))
          CriterionResult.fromJson(c as Map<String, dynamic>),
      ]);
}

/// Gemini's feedback on a speaking session. Scores are estimates.
class SprechenFeedback {
  final List<PartResult> parts;

  /// Pronunciation, judged roughly from the recordings.
  final CriterionResult aussprache;
  final String summary;
  final List<Mistake> mistakes;

  /// Better ways to say things the learner said ("Statt … besser: …").
  final List<String> betterPhrases;
  final String model;
  final DateTime markedAt;

  const SprechenFeedback({
    required this.parts,
    required this.aussprache,
    required this.summary,
    required this.mistakes,
    required this.betterPhrases,
    required this.model,
    required this.markedAt,
  });

  double get points =>
      parts.fold(0.0, (s, p) => s + p.points) +
      (aussprache.band.share * ausspracheMaxPoints * 2).round() / 2;

  int get maxPoints =>
      parts.fold(0, (s, p) => s + p.maxPoints) + ausspracheMaxPoints;

  double get fraction => maxPoints == 0 ? 0 : points / maxPoints;

  Map<String, dynamic> toJson() => {
    'parts': parts.map((p) => p.toJson()).toList(),
    'aussprache': aussprache.toJson(),
    'summary': summary,
    'mistakes': mistakes.map((m) => m.toJson()).toList(),
    'betterPhrases': betterPhrases,
    'model': model,
    'markedAt': markedAt.toIso8601String(),
  };

  factory SprechenFeedback.fromJson(Map<String, dynamic> j) => SprechenFeedback(
    parts: [
      for (final p in (j['parts'] as List? ?? []))
        PartResult.fromJson(p as Map<String, dynamic>),
    ],
    aussprache: CriterionResult.fromJson(
      (j['aussprache'] as Map<String, dynamic>?) ?? const {},
    ),
    summary: j['summary'] as String? ?? '',
    mistakes: [
      for (final m in (j['mistakes'] as List? ?? []))
        Mistake.fromJson(m as Map<String, dynamic>),
    ],
    betterPhrases: (j['betterPhrases'] as List? ?? []).cast<String>(),
    model: j['model'] as String? ?? '',
    markedAt:
        DateTime.tryParse(j['markedAt'] as String? ?? '') ?? DateTime.now(),
  );
}

/// One speaking practice: the task, everything said, and the feedback.
class SprechenSession {
  final String id;
  final SprechenTask task;
  final List<SpeechTurn> turns;

  /// The learner has finished speaking; waiting for (or has) feedback.
  final bool finished;
  final DateTime started;
  final SprechenFeedback? feedback;

  const SprechenSession({
    required this.id,
    required this.task,
    this.turns = const [],
    this.finished = false,
    required this.started,
    this.feedback,
  });

  SprechenType get type => task.type;
  bool get marked => feedback != null;

  List<SpeechTurn> get userTurns =>
      turns.where((t) => t.speaker == Speaker.user).toList();

  SprechenSession copyWith({
    List<SpeechTurn>? turns,
    bool? finished,
    SprechenFeedback? feedback,
  }) => SprechenSession(
    id: id,
    task: task,
    turns: turns ?? this.turns,
    finished: finished ?? this.finished,
    started: started,
    feedback: feedback ?? this.feedback,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'task': task.toJson(),
    'turns': turns.map((t) => t.toJson()).toList(),
    'finished': finished,
    'started': started.toIso8601String(),
    'feedback': feedback?.toJson(),
  };

  factory SprechenSession.fromJson(Map<String, dynamic> j) => SprechenSession(
    id: j['id'] as String,
    task: SprechenTask.fromJson(j['task'] as Map<String, dynamic>),
    turns: [
      for (final t in (j['turns'] as List? ?? []))
        SpeechTurn.fromJson(t as Map<String, dynamic>),
    ],
    finished: j['finished'] as bool? ?? false,
    started: DateTime.tryParse(j['started'] as String? ?? '') ?? DateTime.now(),
    feedback: j['feedback'] == null
        ? null
        : SprechenFeedback.fromJson(j['feedback'] as Map<String, dynamic>),
  );
}

String? _nonEmpty(String? s) {
  final t = s?.trim();
  return (t == null || t.isEmpty) ? null : t;
}
