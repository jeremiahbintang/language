import 'exam_models.dart';
import 'gemini_client.dart';

/// B1 themes from the Goethe-Zertifikat B1 exam description. Tasks pick one
/// at random unless the learner gives their own topic.
const b1Themes = [
  'Arbeit und Beruf',
  'Wohnen',
  'Freizeit und Hobbys',
  'Reisen und Verkehr',
  'Gesundheit',
  'Essen und Trinken',
  'Einkaufen',
  'Medien und Internet',
  'Schule und Ausbildung',
  'Familie und Freunde',
  'Feste und Feiern',
  'Umwelt und Natur',
  'Sport',
  'Kultur',
  'Dienstleistungen und Behörden',
  'Wetter und Jahreszeiten',
];

/// Generates Goethe B1 writing tasks and marks the learner's texts.
class ExamService {
  final GeminiClient _gemini;
  ExamService({GeminiClient? gemini}) : _gemini = gemini ?? GeminiClient();

  // --- Tasks --------------------------------------------------------------

  static const _taskSystem = '''
You write practice tasks for the Goethe-Zertifikat B1, module Schreiben,
exactly in the style of the real exam paper. Write the task in German at B1
level. Formats:
Teil 1: An informal email to a friend. "situation" describes what happened
(1–3 sentences, addressed to the candidate with "Sie"). "points" are exactly
three Leitpunkte, e.g. "Beschreiben Sie: …", "Begründen Sie: …",
"Machen Sie einen Vorschlag für …". About 80 words, 20 minutes.
Teil 2: A forum post / guest book entry for an online discussion. "situation"
names the discussion topic (e.g. "Sie haben im Fernsehen eine Diskussionssendung
zum Thema … gesehen. Im Online-Gästebuch der Sendung finden Sie folgende
Meinung:"). "stimulus" is that opinion: a short comment (3–5 sentences) by a
named person. "points" is one item: "Schreiben Sie nun Ihre Meinung (circa
80 Wörter)." About 80 words, 25 minutes.
Teil 3: A short polite message to someone you know only formally (course
leader, boss, landlord, neighbour you're on "Sie" terms with). "situation"
describes the reason (e.g. you can't come to an appointment). "points" are
exactly two short items (e.g. "Entschuldigen Sie sich höflich", "Berichten
Sie, warum …"). About 40 words, 15 minutes.
"topic" is a 1–3 word German label for the concrete topic.''';

  static const _taskSchema = {
    'type': 'OBJECT',
    'properties': {
      'topic': {'type': 'STRING'},
      'situation': {'type': 'STRING'},
      'stimulus': {'type': 'STRING'},
      'points': {
        'type': 'ARRAY',
        'items': {'type': 'STRING'},
      },
    },
    'required': ['topic', 'situation', 'points'],
  };

  Future<SchreibenTask> generateTask({
    required String apiKey,
    required String model,
    required SchreibenTeil teil,
    String? ownTopic,
    List<String> avoidTopics = const [],
    String? theme,
  }) async {
    final topicLine = (ownTopic != null && ownTopic.trim().isNotEmpty)
        ? 'The learner wants this topic: ${ownTopic.trim()}'
        : 'Theme: ${theme ?? (List.of(b1Themes)..shuffle()).first}. '
              'Choose a concrete, everyday situation within it.';
    final avoid = avoidTopics.isEmpty
        ? ''
        : '\nDo not reuse these recent topics: ${avoidTopics.join(', ')}.';
    final text = await _gemini.generate(
      apiKey: apiKey,
      model: model,
      system: _taskSystem,
      prompt: 'Write a task for ${teil.label}.\n$topicLine$avoid',
      responseSchema: _taskSchema,
      temperature: 1.0,
    );
    final j = GeminiClient.decodeJson(text)..['teil'] = teil.number;
    final task = SchreibenTask.fromJson(j);
    if (task.situation.isEmpty || task.points.isEmpty) {
      throw GeminiException('Gemini sent an incomplete task — try again.');
    }
    return task;
  }

  // --- Marking ------------------------------------------------------------

  static const _markSystem = '''
You are an experienced, strict but encouraging examiner for the
Goethe-Zertifikat B1, module Schreiben. Mark the candidate's text with the
official B1 criteria, each rated with a band A (fully meets B1), B, C, D or
E (not assessable / far below B1):
- erfuellung (Erfüllung): all task points covered, appropriate length, text
  type and register (du/Sie, greeting and closing, matching formality).
- kohaerenz (Kohärenz): logical structure, connectors (weil, deshalb, aber,
  dass, obwohl…), references between sentences.
- wortschatz (Wortschatz): range and accuracy of vocabulary for B1.
- strukturen (Strukturen): grammar accuracy and range (verb position, cases,
  articles and endings, tenses, subordinate clauses).
Be realistic: a text that ignores a task point cannot get A in Erfüllung;
far too short texts lose points in Erfüllung. Spelling mistakes that don't
hinder understanding count only a little.

Write "summary" and every "comment" and "explanation" in English (the
learner is English-speaking), short and concrete. "correctedText" is the
candidate's text with all mistakes fixed, keeping their content and style.

"mistakes": the real errors, most important first, at most 12. For each:
- original: the learner's sentence or phrase containing the error (verbatim),
- correction: the corrected phrase,
- explanation: the rule in one or two sentences,
- category: one German label (Artikel, Kasus, Adjektivendung, Präposition,
  Verbform, Wortstellung, Wortschatz, Rechtschreibung, Register, …),
- cardFront: the corrected sentence (or a short clause from it) with the
  key corrected part replaced by "___" so it can be practised as a flashcard,
- cardAnswer: exactly what belongs in the gap.
Do not list stylistic preferences as mistakes.''';

  static const _markSchema = {
    'type': 'OBJECT',
    'properties': {
      'criteria': {
        'type': 'ARRAY',
        'items': {
          'type': 'OBJECT',
          'properties': {
            'key': {
              'type': 'STRING',
              'enum': ['erfuellung', 'kohaerenz', 'wortschatz', 'strukturen'],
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
      'summary': {'type': 'STRING'},
      'correctedText': {'type': 'STRING'},
      'mistakes': {
        'type': 'ARRAY',
        'items': {
          'type': 'OBJECT',
          'properties': {
            'original': {'type': 'STRING'},
            'correction': {'type': 'STRING'},
            'explanation': {'type': 'STRING'},
            'category': {'type': 'STRING'},
            'cardFront': {'type': 'STRING'},
            'cardAnswer': {'type': 'STRING'},
          },
          'required': [
            'original',
            'correction',
            'explanation',
            'category',
            'cardFront',
            'cardAnswer',
          ],
        },
      },
    },
    'required': ['criteria', 'summary', 'correctedText', 'mistakes'],
  };

  Future<Marking> mark({
    required String apiKey,
    required String model,
    required SchreibenAttempt attempt,
    DateTime? now,
  }) async {
    final t = attempt.task;
    final prompt = StringBuffer()
      ..writeln('TASK (${t.teil.label}, about ${t.teil.targetWords} words):')
      ..writeln(t.situation);
    if (t.stimulus != null) prompt.writeln('\n${t.stimulus}');
    for (final p in t.points) {
      prompt.writeln('- $p');
    }
    prompt
      ..writeln('\nCANDIDATE\'S TEXT (${attempt.wordCount} words):')
      ..writeln(attempt.text.trim());

    final text = await _gemini.generate(
      apiKey: apiKey,
      model: model,
      system: _markSystem,
      prompt: prompt.toString(),
      responseSchema: _markSchema,
      maxOutputTokens: 16384,
      temperature: 0.2,
    );
    return parseMarking(GeminiClient.decodeJson(text), model: model, now: now);
  }

  /// Builds a [Marking] from Gemini's JSON; one result per criterion, in the
  /// official order (missing ones count as E).
  static Marking parseMarking(
    Map<String, dynamic> j, {
    required String model,
    DateTime? now,
  }) {
    final byKey = <String, CriterionResult>{
      for (final c in (j['criteria'] as List? ?? []))
        if (CriterionResult.fromJson(c as Map<String, dynamic>) case final r
            when schreibenCriteria.containsKey(r.key))
          r.key: r,
    };
    if (byKey.isEmpty) {
      throw GeminiException('Gemini sent no marks — try again.');
    }
    final m = Marking.fromJson(j);
    return Marking(
      criteria: [
        for (final k in schreibenCriteria.keys)
          byKey[k] ?? CriterionResult(k, Band.e, 'Not assessed.'),
      ],
      summary: m.summary,
      correctedText: m.correctedText,
      mistakes: m.mistakes,
      model: model,
      markedAt: now ?? DateTime.now(),
    );
  }
}
