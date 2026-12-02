import 'dart:convert';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

import 'audio_files.dart';
import 'exam_models.dart';
import 'exam_service.dart' show b1Themes;
import 'gemini_client.dart';
import 'sprechen_models.dart';

/// Reads a recording's bytes; replaceable in tests.
typedef RecordingReader = Future<Uint8List> Function(String path);

/// Goethe B1 Sprechen practice with Gemini: tasks, the examiner's question,
/// the partner's replies, and marking from the learner's recordings.
class SprechenService {
  final GeminiClient _gemini;
  final RecordingReader _read;

  SprechenService({GeminiClient? gemini, RecordingReader? read})
    : _gemini = gemini ?? GeminiClient(),
      _read = read ?? readRecording;

  // --- Tasks --------------------------------------------------------------

  static const _taskSystem = '''
You write practice tasks for the Goethe-Zertifikat B1, module Sprechen, in
German at B1 level, exactly like the real exam.
Teil 1 "Gemeinsam etwas planen": "situation" says what the candidate and
their partner want to plan, addressed with "Sie" (e.g. "Sie möchten mit
Ihrem Kollegen / Ihrer Kollegin eine Abschiedsfeier für Ihre Chefin
organisieren."). "points" are exactly four short planning questions
(e.g. "Wann?", "Wo?", "Was essen und trinken?", "Wer kauft was ein?").
"partnerName" is a German first name; "partnerOpening" is the partner's
friendly first line (du-form, 1–2 sentences) starting the conversation.
Teil 2 "Ein Thema präsentieren": "situation" is the presentation question
(e.g. "Sollten Kinder schon in der Grundschule ein Smartphone haben?").
"points" are exactly the five slides, each a short German slide title with
a hint, in this order: 1) introduce the topic and say what you'll talk
about, 2) your personal experience, 3) the situation in your home country,
4) advantages and disadvantages and your opinion, 5) conclusion and thanks.
"topic" is a 1–3 word German label.''';

  static const _taskSchema = {
    'type': 'OBJECT',
    'properties': {
      'topic': {'type': 'STRING'},
      'situation': {'type': 'STRING'},
      'points': {
        'type': 'ARRAY',
        'items': {'type': 'STRING'},
      },
      'partnerName': {'type': 'STRING'},
      'partnerOpening': {'type': 'STRING'},
    },
    'required': ['topic', 'situation', 'points'],
  };

  Future<SprechenTask> generateTask({
    required String apiKey,
    required String model,
    required SprechenType type,
    String? ownTopic,
    List<String> avoidTopics = const [],
  }) async {
    final which = type == SprechenType.planen ? 'Teil 1' : 'Teil 2';
    final topicLine = (ownTopic != null && ownTopic.trim().isNotEmpty)
        ? 'The learner wants this topic: ${ownTopic.trim()}'
        : 'Theme: ${(List.of(b1Themes)..shuffle()).first}.';
    final avoid = avoidTopics.isEmpty
        ? ''
        : '\nDo not reuse these recent topics: ${avoidTopics.join(', ')}.';
    final text = await _gemini.generate(
      apiKey: apiKey,
      model: model,
      system: _taskSystem,
      prompt: 'Write a task for $which.\n$topicLine$avoid',
      responseSchema: _taskSchema,
      temperature: 1.0,
    );
    final j = GeminiClient.decodeJson(text)..['type'] = type.name;
    final task = SprechenTask.fromJson(j);
    final complete =
        task.situation.isNotEmpty &&
        task.points.length >= 3 &&
        (type != SprechenType.planen || task.partnerOpening != null);
    if (!complete) {
      throw GeminiException('Gemini sent an incomplete task — try again.');
    }
    return task;
  }

  // --- Teil 3: the examiner's question --------------------------------------

  static const _examinerSystem = '''
You are the examiner in the Goethe-Zertifikat B1 Sprechen exam. The
candidate has just given their presentation (Teil 2); you hear the
recording. First transcribe exactly what they said in German (keep their
mistakes; don't correct). Then, as Teil 3, ask ONE short, friendly follow-up
question in German (B1 level, Sie-form) about something they said in their
presentation, which they can answer in 30–60 seconds.''';

  static const _examinerSchema = {
    'type': 'OBJECT',
    'properties': {
      'transcript': {'type': 'STRING'},
      'question': {'type': 'STRING'},
    },
    'required': ['transcript', 'question'],
  };

  /// Transcribes the presentation and returns the examiner's question.
  Future<({String transcript, String question})> examinerQuestion({
    required String apiKey,
    required String model,
    required SprechenTask task,
    required String presentationPath,
  }) async {
    final text = await _gemini.generate(
      apiKey: apiKey,
      model: model,
      system: _examinerSystem,
      prompt: 'Presentation topic: ${task.situation}',
      audio: [GeminiAudio('The presentation:', await _read(presentationPath))],
      responseSchema: _examinerSchema,
      temperature: 0.5,
    );
    final j = GeminiClient.decodeJson(text);
    final question = (j['question'] as String? ?? '').trim();
    if (question.isEmpty) {
      throw GeminiException('Gemini sent no question — try again.');
    }
    return (
      transcript: (j['transcript'] as String? ?? '').trim(),
      question: question,
    );
  }

  // --- Teil 1: the partner --------------------------------------------------

  /// The learner may speak this many times before the dialogue wraps up.
  static const maxUserTurns = 6;

  static String _partnerSystem(SprechenTask t) =>
      '''
You are ${t.partnerName ?? 'the partner'}, the candidate's partner in the
Goethe-Zertifikat B1 Sprechen exam, Teil 1 "Gemeinsam etwas planen".
Situation: ${t.situation}
Points to plan: ${t.points.join(' / ')}
You hear the candidate's latest turn as a recording. First transcribe
exactly what they said in German (keep their mistakes). Then reply as the
partner: natural spoken German at B1 level, du-form, 1–3 short sentences.
Make suggestions, react to theirs, sometimes disagree politely so they have
to negotiate, and move on to points not yet discussed. Don't correct their
German. Set "finished" to true only when all points are settled or the
candidate clearly ends the conversation; then your reply closes it warmly.''';

  static const _partnerSchema = {
    'type': 'OBJECT',
    'properties': {
      'transcript': {'type': 'STRING'},
      'reply': {'type': 'STRING'},
      'finished': {'type': 'BOOLEAN'},
    },
    'required': ['transcript', 'reply', 'finished'],
  };

  /// Transcribes the learner's latest turn and returns the partner's reply.
  /// [history] is the conversation so far (the latest turn not included).
  Future<({String transcript, String reply, bool finished})> partnerTurn({
    required String apiKey,
    required String model,
    required SprechenTask task,
    required List<SpeechTurn> history,
    required String turnPath,
    required int userTurnNumber,
  }) async {
    final lines = [
      for (final t in history)
        '${t.speaker == Speaker.user ? 'Candidate' : 'You'}: ${t.text}',
    ].join('\n');
    final wrapUp = userTurnNumber >= maxUserTurns
        ? '\nThis is the candidate\'s last turn: close the conversation now.'
        : '';
    final text = await _gemini.generate(
      apiKey: apiKey,
      model: model,
      system: _partnerSystem(task),
      prompt: 'Conversation so far:\n$lines$wrapUp',
      audio: [
        GeminiAudio('The candidate\'s latest turn:', await _read(turnPath)),
      ],
      responseSchema: _partnerSchema,
      temperature: 0.8,
    );
    final j = GeminiClient.decodeJson(text);
    final reply = (j['reply'] as String? ?? '').trim();
    if (reply.isEmpty) {
      throw GeminiException('Your partner didn\'t answer — try again.');
    }
    return (
      transcript: (j['transcript'] as String? ?? '').trim(),
      reply: reply,
      finished: j['finished'] == true || userTurnNumber >= maxUserTurns,
    );
  }

  // --- Marking --------------------------------------------------------------

  static const _markSystem = '''
You are an experienced, fair examiner for the Goethe-Zertifikat B1, module
Sprechen. You get the task, the conversation, and the candidate's recordings
in order. Judge ONLY the candidate.
For each exam part listed, rate the criteria with a band A (fully meets
B1), B, C, D or E:
- erfuellung: task done (all points / slides covered, reacting to the
  partner or examiner, appropriate length and register),
- kohaerenz: logical, connected speech (connectors, structure, turn-taking),
- wortschatz: range and accuracy of vocabulary,
- strukturen: grammar accuracy and range.
Also rate "aussprache" (pronunciation and intonation) from the recordings:
be honest but remember a foreign accent is fine at B1 as long as it is easy
to understand.
"transcripts": one entry per recording, in order: exactly what the
candidate said, keeping their mistakes.
Write "summary", every "comment" and "explanation" in English, short and
concrete. "mistakes": the most important real errors (at most 10), each
with original (what they said), correction, explanation, category (German
label), cardFront (the corrected sentence with the key part replaced by
"___") and cardAnswer (what fills the gap). "betterPhrases": up to 5
useful, more natural B1 phrases for things they tried to say, like
"Statt »…« besser: »…«".''';

  static Map<String, dynamic> _markSchema(List<int> parts) => {
    'type': 'OBJECT',
    'properties': {
      'transcripts': {
        'type': 'ARRAY',
        'items': {'type': 'STRING'},
      },
      'parts': {
        'type': 'ARRAY',
        'items': {
          'type': 'OBJECT',
          'properties': {
            'teil': {'type': 'INTEGER'},
            'criteria': {
              'type': 'ARRAY',
              'items': {
                'type': 'OBJECT',
                'properties': {
                  'key': {
                    'type': 'STRING',
                    'enum': schreibenCriteria.keys.toList(),
                  },
                  'band': {
                    'type': 'STRING',
                    'enum': ['A', 'B', 'C', 'D', 'E'],
                  },
                  'comment': {'type': 'STRING'},
                },
                'required': ['key', 'band', 'comment'],
              },
            },
          },
          'required': ['teil', 'criteria'],
        },
      },
      'aussprache': {
        'type': 'OBJECT',
        'properties': {
          'band': {
            'type': 'STRING',
            'enum': ['A', 'B', 'C', 'D', 'E'],
          },
          'comment': {'type': 'STRING'},
        },
        'required': ['band', 'comment'],
      },
      'summary': {'type': 'STRING'},
      'mistakes': {
        'type': 'ARRAY',
        'items': {
          'type': 'OBJECT',
          'properties': {
            for (final k in [
              'original',
              'correction',
              'explanation',
              'category',
              'cardFront',
              'cardAnswer',
            ])
              k: {'type': 'STRING'},
          },
          'required': [
            'original',
            'correction',
            'explanation',
            'cardFront',
            'cardAnswer',
          ],
        },
      },
      'betterPhrases': {
        'type': 'ARRAY',
        'items': {'type': 'STRING'},
      },
    },
    'required': ['transcripts', 'parts', 'aussprache', 'summary', 'mistakes'],
  };

  /// Exam parts covered by a session type.
  static List<int> partsFor(SprechenType type) =>
      type == SprechenType.planen ? const [1] : const [2, 3];

  /// Marks the session; returns it with feedback and Gemini's transcripts.
  Future<SprechenSession> mark({
    required String apiKey,
    required String model,
    required SprechenSession session,
    DateTime? now,
  }) async {
    final t = session.task;
    final parts = partsFor(t.type);
    final prompt = StringBuffer()
      ..writeln('EXAM PARTS TO MARK: ${parts.map((p) => 'Teil $p').join(', ')}')
      ..writeln('TASK (${t.type.label}, ${t.type.title}):')
      ..writeln(t.situation);
    for (final p in t.points) {
      prompt.writeln('- $p');
    }
    if (t.type == SprechenType.praesentation) {
      prompt.writeln(
        '\nRecording 1 is the presentation (Teil 2); recording 2 answers '
        'the examiner\'s question (Teil 3).',
      );
    }
    prompt.writeln('\nCONVERSATION (candidate turns are the recordings):');
    var n = 0;
    final audio = <GeminiAudio>[];
    for (final turn in session.turns) {
      if (turn.speaker == Speaker.user && turn.audioPath != null) {
        n++;
        prompt.writeln('Candidate: [recording $n]');
        audio.add(GeminiAudio('Recording $n:', await _read(turn.audioPath!)));
      } else {
        final who = turn.speaker == Speaker.examiner ? 'Examiner' : 'Partner';
        prompt.writeln('$who: ${turn.text}');
      }
    }
    if (audio.isEmpty) {
      throw GeminiException('No recordings to mark.');
    }

    final text = await _gemini.generate(
      apiKey: apiKey,
      model: model,
      system: _markSystem,
      prompt: prompt.toString(),
      audio: audio,
      responseSchema: _markSchema(parts),
      maxOutputTokens: 16384,
      temperature: 0.2,
    );
    final j = GeminiClient.decodeJson(text);
    return applyMarking(session, j, model: model, now: now);
  }

  /// Puts Gemini's marking JSON into the session: transcripts replace the
  /// learner turns' text (in order), parts get one result per criterion.
  static SprechenSession applyMarking(
    SprechenSession session,
    Map<String, dynamic> j, {
    required String model,
    DateTime? now,
  }) {
    final parts = partsFor(session.type);
    final byTeil = <int, PartResult>{
      for (final p in (j['parts'] as List? ?? []))
        if (PartResult.fromJson(p as Map<String, dynamic>) case final r
            when parts.contains(r.teil))
          r.teil: r,
    };
    if (byTeil.isEmpty) {
      throw GeminiException('Gemini sent no marks — try again.');
    }
    final results = [
      for (final teil in parts)
        PartResult(teil, [
          for (final k in schreibenCriteria.keys)
            byTeil[teil]?.criteria.where((c) => c.key == k).firstOrNull ??
                CriterionResult(k, Band.e, 'Not assessed.'),
        ]),
    ];
    final a = (j['aussprache'] as Map<String, dynamic>?) ?? const {};
    final feedback = SprechenFeedback(
      parts: results,
      aussprache: CriterionResult(
        'aussprache',
        Band.parse(a['band'] as String?),
        (a['comment'] as String? ?? '').trim(),
      ),
      summary: (j['summary'] as String? ?? '').trim(),
      mistakes: [
        for (final m in (j['mistakes'] as List? ?? []))
          Mistake.fromJson(m as Map<String, dynamic>),
      ],
      betterPhrases: [
        for (final p in (j['betterPhrases'] as List? ?? []))
          if ('$p'.trim().isNotEmpty) '$p'.trim(),
      ],
      model: model,
      markedAt: now ?? DateTime.now(),
    );

    final transcripts = (j['transcripts'] as List? ?? []).cast<String>();
    var i = 0;
    final turns = <SpeechTurn>[];
    for (final t in session.turns) {
      if (t.speaker == Speaker.user && t.audioPath != null) {
        final heard = i < transcripts.length ? transcripts[i].trim() : '';
        i++;
        turns.add(heard.isEmpty ? t : t.withText(heard));
      } else {
        turns.add(t);
      }
    }
    return session.copyWith(turns: turns, finished: true, feedback: feedback);
  }
}

/// Speaking sessions, stored on the device (newest first).
class SprechenStore {
  static const _key = 'exam_sprechen_sessions_v1';

  Future<List<SprechenSession>> all() async {
    final raw = (await SharedPreferences.getInstance()).getString(_key);
    if (raw == null) return [];
    return [
      for (final e in jsonDecode(raw) as List)
        SprechenSession.fromJson(e as Map<String, dynamic>),
    ]..sort((a, b) => b.started.compareTo(a.started));
  }

  Future<void> save(SprechenSession s) async {
    final list = (await all())..removeWhere((x) => x.id == s.id);
    list.insert(0, s);
    await _write(list);
  }

  Future<void> remove(String id) async {
    await _write((await all())..removeWhere((x) => x.id == id));
    try {
      await deleteRecordings(id);
    } catch (_) {
      // The session is gone either way; leftover files are harmless.
    }
  }

  Future<void> _write(List<SprechenSession> list) async =>
      (await SharedPreferences.getInstance()).setString(
        _key,
        jsonEncode(list.map((x) => x.toJson()).toList()),
      );

  Future<List<String>> recentTopics({int count = 10}) async => [
    for (final s in (await all()).take(count))
      if (s.task.topic.isNotEmpty) s.task.topic,
  ];
}
