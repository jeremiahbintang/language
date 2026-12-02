import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'gemini_client.dart';

/// Which exam module a comprehension quiz trains.
enum QuizKind {
  lesen('Lesen', 'text'),
  hoeren('Hören', 'recording');

  final String label;

  /// How the prompt refers to the material.
  final String material;
  const QuizKind(this.label, this.material);
}

enum QuestionType { richtigFalsch, multipleChoice }

/// One Goethe-style question: a richtig/falsch statement or a/b/c choice.
class QuizQuestion {
  final QuestionType type;

  /// The statement (richtig/falsch) or question stem (a/b/c), in German.
  final String prompt;

  /// Answer options; ["Richtig", "Falsch"] for richtig/falsch.
  final List<String> options;
  final int correct;

  /// Short English explanation of the right answer.
  final String explanation;

  /// The sentence from the text that decides it (German, verbatim).
  final String evidence;

  const QuizQuestion({
    required this.type,
    required this.prompt,
    required this.options,
    required this.correct,
    required this.explanation,
    required this.evidence,
  });

  Map<String, dynamic> toJson() => {
    'type': type.name,
    'prompt': prompt,
    'options': options,
    'correct': correct,
    'explanation': explanation,
    'evidence': evidence,
  };

  factory QuizQuestion.fromJson(Map<String, dynamic> j) => QuizQuestion(
    type: QuestionType.values.firstWhere(
      (t) => t.name == j['type'],
      orElse: () => QuestionType.multipleChoice,
    ),
    prompt: j['prompt'] as String? ?? '',
    options: (j['options'] as List? ?? []).cast<String>(),
    correct: (j['correct'] as num?)?.toInt() ?? 0,
    explanation: j['explanation'] as String? ?? '',
    evidence: j['evidence'] as String? ?? '',
  );

  /// Validates and normalises one question from Gemini; null if unusable.
  static QuizQuestion? fromGemini(Map<String, dynamic> j) {
    final prompt = (j['prompt'] as String? ?? '').trim();
    if (prompt.isEmpty) return null;
    final explanation = (j['explanation'] as String? ?? '').trim();
    final evidence = (j['evidence'] as String? ?? '').trim();
    if (j['type'] == 'richtig_falsch') {
      final answer = j['answer'];
      final isTrue =
          answer == true ||
          (answer is String &&
              ['richtig', 'true', 'r'].contains(answer.toLowerCase().trim()));
      return QuizQuestion(
        type: QuestionType.richtigFalsch,
        prompt: prompt,
        options: const ['Richtig', 'Falsch'],
        correct: isTrue ? 0 : 1,
        explanation: explanation,
        evidence: evidence,
      );
    }
    final options = [
      for (final o in (j['options'] as List? ?? []))
        if ('$o'.trim().isNotEmpty) '$o'.trim(),
    ];
    final correct = (j['correctIndex'] as num?)?.toInt() ?? -1;
    if (options.length < 2 || correct < 0 || correct >= options.length) {
      return null;
    }
    return QuizQuestion(
      type: QuestionType.multipleChoice,
      prompt: prompt,
      options: options,
      correct: correct,
      explanation: explanation,
      evidence: evidence,
    );
  }
}

/// A finished quiz: what was asked, what was answered.
class QuizResult {
  final String id;
  final QuizKind kind;
  final String title;
  final String source;
  final DateTime date;
  final List<QuizQuestion> questions;
  final List<int> answers;

  const QuizResult({
    required this.id,
    required this.kind,
    required this.title,
    required this.source,
    required this.date,
    required this.questions,
    required this.answers,
  });

  int get correctCount => [
    for (var i = 0; i < questions.length; i++)
      if (i < answers.length && answers[i] == questions[i].correct) i,
  ].length;

  double get fraction =>
      questions.isEmpty ? 0 : correctCount / questions.length;

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.name,
    'title': title,
    'source': source,
    'date': date.toIso8601String(),
    'questions': questions.map((q) => q.toJson()).toList(),
    'answers': answers,
  };

  factory QuizResult.fromJson(Map<String, dynamic> j) => QuizResult(
    id: j['id'] as String,
    kind: QuizKind.values.firstWhere(
      (k) => k.name == j['kind'],
      orElse: () => QuizKind.lesen,
    ),
    title: j['title'] as String? ?? '',
    source: j['source'] as String? ?? '',
    date: DateTime.tryParse(j['date'] as String? ?? '') ?? DateTime.now(),
    questions: [
      for (final q in (j['questions'] as List? ?? []))
        QuizQuestion.fromJson(q as Map<String, dynamic>),
    ],
    answers: (j['answers'] as List? ?? [])
        .cast<num>()
        .map((n) => n.toInt())
        .toList(),
  );
}

/// Generates comprehension questions with Gemini.
class QuizService {
  final GeminiClient _gemini;
  QuizService({GeminiClient? gemini}) : _gemini = gemini ?? GeminiClient();

  static const questionCount = 6;

  static String _system(QuizKind kind) =>
      '''
You write comprehension questions for the Goethe-Zertifikat B1, module
${kind.label}, about the ${kind.material} the learner gives you. Write
exactly $questionCount questions in German at B1 level, in the order the
information appears: 3 of type "richtig_falsch" (a statement that is clearly
right or clearly wrong according to the ${kind.material}) and 3 of type
"multiple_choice" (a question or sentence start with exactly three options
a/b/c, one correct, the others plausible but contradicted by the
${kind.material}). Mix them like the exam. Test the main points and
important details, not trivia like exact numbers unless they matter. Never
ask about anything the ${kind.material} doesn't say.
For each question:
- prompt: the statement or question (German),
- answer: for richtig_falsch, "richtig" or "falsch",
- options and correctIndex (0–2): for multiple_choice,
- evidence: the sentence from the ${kind.material} that decides it, verbatim,
- explanation: one short English sentence why.''';

  static const _schema = {
    'type': 'OBJECT',
    'properties': {
      'questions': {
        'type': 'ARRAY',
        'items': {
          'type': 'OBJECT',
          'properties': {
            'type': {
              'type': 'STRING',
              'enum': ['richtig_falsch', 'multiple_choice'],
            },
            'prompt': {'type': 'STRING'},
            'answer': {
              'type': 'STRING',
              'enum': ['richtig', 'falsch'],
            },
            'options': {
              'type': 'ARRAY',
              'items': {'type': 'STRING'},
            },
            'correctIndex': {'type': 'INTEGER'},
            'evidence': {'type': 'STRING'},
            'explanation': {'type': 'STRING'},
          },
          'required': ['type', 'prompt', 'evidence', 'explanation'],
        },
      },
    },
    'required': ['questions'],
  };

  /// Longest text sent to Gemini; longer texts are cut (rare for news).
  static const _maxChars = 12000;

  Future<List<QuizQuestion>> generate({
    required String apiKey,
    required String model,
    required QuizKind kind,
    required String title,
    required List<String> paragraphs,
  }) async {
    var body = paragraphs.join('\n\n');
    if (body.length > _maxChars) body = body.substring(0, _maxChars);
    final text = await _gemini.generate(
      apiKey: apiKey,
      model: model,
      system: _system(kind),
      prompt: 'TITLE: $title\n\n$body',
      responseSchema: _schema,
      maxOutputTokens: 8192,
      temperature: 0.4,
    );
    final j = GeminiClient.decodeJson(text);
    final questions = [
      for (final q in (j['questions'] as List? ?? []))
        if (QuizQuestion.fromGemini(q as Map<String, dynamic>) case final x?) x,
    ];
    if (questions.length < 3) {
      throw GeminiException(
        'Gemini sent too few usable questions — try again.',
      );
    }
    return questions;
  }
}

/// Finished quizzes, stored on the device (newest first).
class QuizStore {
  static const _key = 'exam_quiz_results_v1';

  Future<List<QuizResult>> all({QuizKind? kind}) async {
    final raw = (await SharedPreferences.getInstance()).getString(_key);
    if (raw == null) return [];
    final list = [
      for (final e in jsonDecode(raw) as List)
        QuizResult.fromJson(e as Map<String, dynamic>),
    ]..sort((a, b) => b.date.compareTo(a.date));
    return kind == null ? list : list.where((r) => r.kind == kind).toList();
  }

  Future<void> save(QuizResult r) async {
    final list = (await all())..removeWhere((x) => x.id == r.id);
    list.insert(0, r);
    await (await SharedPreferences.getInstance()).setString(
      _key,
      jsonEncode(list.map((x) => x.toJson()).toList()),
    );
  }
}
