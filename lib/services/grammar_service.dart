import 'gemini_client.dart';

export 'gemini_client.dart' show GeminiException;

/// Explains the grammar of a German sentence via the Google Gemini API.
class GrammarService {
  static const defaultModel = GeminiClient.defaultModel;

  final _gemini = GeminiClient();

  static const _system = '''
You are a patient German tutor for an English-speaking learner (around A2–B1).
The learner tapped a word while reading and wants to understand it in context.
Answer in English, concise, using Markdown-free plain text with short headings
in CAPS and "-" bullets. Cover:
WORD: the base form (with article and plural for nouns; infinitive and
principal parts for verbs), and its exact form here (case, number, gender,
person, tense, mood, as relevant) and why it has that form.
MEANING: what it means in this sentence.
SENTENCE: a natural English translation.
GRAMMAR: the structure — verb position, separable verbs, cases triggered by
prepositions or verbs, subordinate clauses, word order, idioms. Only what is
actually present; keep it short.
If the text uses older spelling (e.g. "daß", "Thür"), mention the modern spelling.''';

  Future<String> explain({
    required String apiKey,
    required String word,
    required String sentence,
    String model = defaultModel,
  }) => _gemini.generate(
    apiKey: apiKey,
    model: model,
    system: _system,
    prompt: 'Sentence: $sentence\nTapped word: $word',
  );
}
