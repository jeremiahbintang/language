import 'dart:convert';

import 'package:deutsch_lesen/services/gemini_client.dart';
import 'package:deutsch_lesen/services/quiz.dart';
import 'package:deutsch_lesen/widgets/quiz_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Gemini's JSON answer: 2 richtig/falsch + 1 a/b/c, plus one broken item.
final _geminiQuestions = {
  'questions': [
    {
      'type': 'richtig_falsch',
      'prompt': 'SpaceX darf ein Netzwerk aus Satelliten aufbauen.',
      'answer': 'richtig',
      'evidence': 'Das Unternehmen SpaceX darf … aufbauen.',
      'explanation': 'The text says SpaceX is allowed to build it.',
    },
    {
      'type': 'richtig_falsch',
      'prompt': 'Das Projekt ist gut für die Umwelt.',
      'answer': 'falsch',
      'evidence': 'Doch was bedeutet das für die Umwelt?',
      'explanation': 'The text raises environmental concerns.',
    },
    {
      'type': 'multiple_choice',
      'prompt': 'Die Satelliten sollen …',
      'options': [
        'Wetter messen.',
        'als Rechenzentren dienen.',
        'Fotos machen.',
      ],
      'correctIndex': 1,
      'evidence': '… die als KI-Rechenzentren dienen sollen.',
      'explanation': 'They are meant to work as AI data centres.',
    },
    {
      // Unusable: answer index out of range.
      'type': 'multiple_choice',
      'prompt': 'Kaputt',
      'options': ['a', 'b'],
      'correctIndex': 5,
      'evidence': '',
      'explanation': '',
    },
  ],
};

http.Client _gemini(void Function(Map<String, dynamic> body) onRequest) =>
    MockClient((req) async {
      onRequest(jsonDecode(req.body) as Map<String, dynamic>);
      return http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'text': jsonEncode(_geminiQuestions)},
                  ],
                },
                'finishReason': 'STOP',
              },
            ],
          }),
        ),
        200,
      );
    });

void main() {
  group('QuizQuestion.fromGemini', () {
    test('richtig/falsch becomes a two-option question', () {
      final q = QuizQuestion.fromGemini({
        'type': 'richtig_falsch',
        'prompt': 'X',
        'answer': 'Falsch',
      })!;
      expect(q.type, QuestionType.richtigFalsch);
      expect(q.options, ['Richtig', 'Falsch']);
      expect(q.correct, 1);
    });

    test('a/b/c needs options and a valid answer index', () {
      expect(
        QuizQuestion.fromGemini({
          'type': 'multiple_choice',
          'prompt': 'X',
          'options': ['a', 'b', 'c'],
          'correctIndex': 2,
        })?.correct,
        2,
      );
      expect(
        QuizQuestion.fromGemini({
          'type': 'multiple_choice',
          'prompt': 'X',
          'options': ['a', 'b', 'c'],
        }),
        isNull,
      );
      expect(
        QuizQuestion.fromGemini({'type': 'richtig_falsch', 'prompt': ' '}),
        isNull,
      );
    });
  });

  test('QuizService sends the text and drops unusable questions', () async {
    late Map<String, dynamic> sent;
    final qs =
        await QuizService(
          gemini: GeminiClient(httpClient: _gemini((b) => sent = b)),
        ).generate(
          apiKey: 'K',
          model: 'lite',
          kind: QuizKind.hoeren,
          title: 'Starmind',
          paragraphs: ['Erster Absatz.', 'Zweiter Absatz.'],
        );
    expect(qs, hasLength(3));
    expect(qs.map((q) => q.correct), [0, 1, 1]);
    final system = sent['system_instruction']['parts'][0]['text'] as String;
    expect(system, contains('Hören'));
    expect(system, contains('recording'));
    final prompt = sent['contents'][0]['parts'][0]['text'] as String;
    expect(prompt, contains('TITLE: Starmind'));
    expect(prompt, contains('Erster Absatz.\n\nZweiter Absatz.'));
  });

  test('QuizResult counts correct answers and survives storage', () async {
    SharedPreferences.setMockInitialValues({});
    final qs = [
      for (final q in _geminiQuestions['questions']!.take(3))
        QuizQuestion.fromGemini(q)!,
    ];
    final r = QuizResult(
      id: '1',
      kind: QuizKind.lesen,
      title: 'T',
      source: 'S',
      date: DateTime(2026, 12, 2),
      questions: qs,
      answers: [0, 0, 1],
    );
    expect(r.correctCount, 2);
    await QuizStore().save(r);
    final back = await QuizStore().all(kind: QuizKind.lesen);
    expect(back.single.correctCount, 2);
    expect(back.single.questions[2].options, hasLength(3));
    expect(await QuizStore().all(kind: QuizKind.hoeren), isEmpty);
  });

  testWidgets('QuizSection: generate, answer, check, save', (t) async {
    SharedPreferences.setMockInitialValues({'gemini_api_key': 'K'});
    var checked = false;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              QuizSection(
                kind: QuizKind.lesen,
                title: 'Starmind',
                source: 'DW',
                paragraphs: const ['Text.'],
                service: QuizService(
                  gemini: GeminiClient(httpClient: _gemini((_) {})),
                ),
                onChecked: () => checked = true,
              ),
            ],
          ),
        ),
      ),
    );
    await t.tap(find.text('Fragen erstellen'));
    await t.pumpAndSettle();
    expect(find.text('Beantworte alle Fragen (0/3)'), findsOneWidget);

    // Answer: 1 richtig (right), 2 richtig (wrong), 3 b (right).
    await t.tap(find.text('Richtig').first);
    await t.tap(find.text('Richtig').at(1));
    await t.tap(find.text('b) als Rechenzentren dienen.'));
    await t.pump();
    await t.tap(find.text('Antworten prüfen'));
    await t.pumpAndSettle();

    expect(find.textContaining('2 / 3 richtig'), findsOneWidget);
    expect(find.text('✗ Leider falsch'), findsOneWidget);
    expect(
      find.text('The text raises environmental concerns.'),
      findsOneWidget,
    );
    expect(checked, isTrue);
    final saved = await QuizStore().all();
    expect(saved.single.answers, [0, 0, 1]);
  });
}
