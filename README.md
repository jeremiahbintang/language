# Deutsch Lesen

A personal German reading app (Flutter, Android + web). Read daily news or a
fairy tale, tap any word to see its dictionary meaning and grammatical form,
and ask Gemini to explain the grammar of the sentence. Saved words are kept
on the device as flashcards. The Prüfung tab practises the Goethe-Zertifikat
B1: exam-style Lesen questions on any text you read, Hören with Deutsche Welle
podcasts, Schreiben tasks marked on the official criteria, and Sprechen:
a voice dialogue with a Gemini partner (Teil 1) and a recorded presentation
with an examiner's question (Teil 2 + 3). No login; everything is stored
locally.

## Sources

| What | Source | Notes |
|---|---|---|
| News | [tagesschau.de API](https://www.tagesschau.de/api2u/news/) | No CORS, so news works in the APK only (web needs a proxy) |
| Stories | Brüder Grimm, 1857 edition, via [de.wikisource.org](https://de.wikisource.org) | Public domain, old spelling ("daß"); cached on device after first load |
| Dictionary | [de.wiktionary.org](https://de.wiktionary.org) (+ en.wiktionary fallback) | CC BY-SA; article, plural, verb forms, English translations |
| Common words | [FrequencyWords](https://github.com/hermitdave/FrequencyWords) (OpenSubtitles 2018) | CC BY-SA 4.0; forms reduced to base words via Wiktionary |
| Flashcards | [FSRS](https://github.com/open-spaced-repetition/dart-fsrs) scheduler | 90% target retention; review history kept for later optimisation |
| Grammar, exam tasks | Google Gemini API (`gemini-flash-lite-latest`, free tier) | Optional; needs a free API key from aistudio.google.com in Settings |
| Hören | [DW Deutsch lernen](https://learngerman.dw.com) podcasts: Top-Thema (B1), Langsam gesprochene Nachrichten (B2) | Audio from the RSS feeds; scripts from the episode pages |
| Sprechen | Microphone recordings (WAV) sent to Gemini; partner/examiner voice via the phone's text-to-speech | Android only; on the free tier Google may use recordings to improve its models |
| Exam marking | Google Gemini API (`gemini-flash-latest`, free tier) | Smaller free quota; scores are estimates |

More vocabulary sources (Leipzig Corpora, DWDS, DeReWo, Goethe lists, Tatoeba…) with licences and integration notes: [docs/vocabulary-sources.md](docs/vocabulary-sources.md).

## Run

```sh
flutter pub get
flutter run                    # on a connected Android device / emulator
flutter run -d chrome          # web
flutter build apk --release    # → build/app/outputs/flutter-apk/app-release.apk
flutter build web --release    # → build/web
```

## Layout

- `lib/services/` – news, stories, dictionary, Gemini client and grammar,
  B1 exam tasks/marking (`exam_*`), comprehension quizzes (`quiz.dart`),
  DW podcasts (`dw_service.dart`), Sprechen (`sprechen_*`, `tts.dart`,
  `audio_files.dart`), local storage
- `lib/screens/` – news list, stories, reader, saved words, Prüfung (exam
  tab, writing, feedback, listening, speaking), settings
- `lib/widgets/word_sheet.dart` – the bottom sheet shown when a word is tapped
