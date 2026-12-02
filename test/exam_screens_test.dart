import 'package:deutsch_lesen/screens/exam_screen.dart';
import 'package:deutsch_lesen/screens/feedback_screen.dart';
import 'package:deutsch_lesen/screens/writing_screen.dart';
import 'package:deutsch_lesen/services/exam_models.dart';
import 'package:deutsch_lesen/services/exam_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

SchreibenAttempt _attempt(String id, int day, {Marking? marking}) =>
    SchreibenAttempt(
      id: id,
      task: const SchreibenTask(
        teil: SchreibenTeil.teil2,
        topic: 'Handyverbot',
        situation: 'Sie haben eine Sendung gesehen.',
        stimulus: 'Handys sollten in Schulen verboten sein. – Jana',
        points: ['Schreiben Sie nun Ihre Meinung.'],
      ),
      text: 'Ich finde, dass Handys nützlich sind.',
      status: marking == null ? AttemptStatus.draft : AttemptStatus.marked,
      started: DateTime(2026, 11, day),
      updated: DateTime(2026, 11, day),
      marking: marking,
    );

Marking _marking(String band) => Marking(
  criteria: [
    for (final k in schreibenCriteria.keys)
      CriterionResult(k, Band.parse(band), 'Comment.'),
  ],
  summary: 'Good structure.',
  correctedText: 'Ich finde, dass Handys nützlich sind.',
  mistakes: const [
    Mistake(
      original: 'Ich freue mich über deinen Besuch.',
      correction: 'Ich freue mich auf deinen Besuch.',
      explanation: 'sich freuen auf = look forward to',
      category: 'Präposition',
      cardFront: 'Ich freue mich ___ deinen Besuch.',
      cardAnswer: 'auf',
    ),
  ],
  model: 'm',
  markedAt: DateTime(2026, 11, 3),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Prüfung tab shows Teile, trend, drafts and history', (t) async {
    final store = ExamStore();
    await store.save(_attempt('1', 1, marking: _marking('C')));
    await store.save(_attempt('2', 2, marking: _marking('B')));
    await store.save(_attempt('3', 3));
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: ExamScreen())));
    await t.pumpAndSettle();
    expect(find.text('Teil 1 · E-Mail an einen Freund'), findsOneWidget);
    expect(find.text('≈ 30/40'), findsWidgets);
    await t.scrollUntilVisible(find.text('Weiterschreiben'), 200);
    expect(find.text('Weiterschreiben'), findsOneWidget);
    expect(find.text('Nicht fertig'), findsOneWidget);
  });

  testWidgets('feedback shows score, criteria and mistake card button', (
    t,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        home: FeedbackScreen(attempt: _attempt('1', 1, marking: _marking('B'))),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('≈ 30 / 40 Punkte'), findsOneWidget);
    expect(find.text('Kohärenz'), findsOneWidget);
    await t.tap(find.text('Als Karte lernen'));
    await t.pumpAndSettle();
    expect(find.text('Karte gespeichert'), findsOneWidget);
  });

  testWidgets('writing screen counts words', (t) async {
    await t.pumpWidget(
      MaterialApp(home: WritingScreen(attempt: _attempt('9', 1))),
    );
    await t.pump();
    expect(find.text('6 / ~80 Wörter'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'Eins zwei drei');
    await t.pump();
    expect(find.text('3 / ~80 Wörter'), findsOneWidget);
    await t.pump(const Duration(seconds: 1)); // let the auto-save fire
  });
}
