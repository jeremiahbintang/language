import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'exam_models.dart';

/// Writing attempts, stored on the device as one JSON list (newest first).
class ExamStore {
  static const _key = 'exam_schreiben_attempts_v1';

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  Future<List<SchreibenAttempt>> all() async {
    final raw = (await _prefs).getString(_key);
    if (raw == null) return [];
    final list = [
      for (final e in jsonDecode(raw) as List)
        SchreibenAttempt.fromJson(e as Map<String, dynamic>),
    ];
    list.sort((a, b) => b.started.compareTo(a.started));
    return list;
  }

  Future<SchreibenAttempt?> byId(String id) async =>
      (await all()).where((a) => a.id == id).firstOrNull;

  /// Inserts or replaces [attempt].
  Future<void> save(SchreibenAttempt attempt) async {
    final list = await all();
    final i = list.indexWhere((a) => a.id == attempt.id);
    if (i < 0) {
      list.insert(0, attempt);
    } else {
      list[i] = attempt;
    }
    await _write(list);
  }

  Future<void> remove(String id) async {
    final list = await all();
    list.removeWhere((a) => a.id == id);
    await _write(list);
  }

  Future<void> _write(List<SchreibenAttempt> list) async => (await _prefs)
      .setString(_key, jsonEncode(list.map((a) => a.toJson()).toList()));

  /// Topics of the latest attempts, so new tasks don't repeat them.
  Future<List<String>> recentTopics({int count = 10}) async => [
    for (final a in (await all()).take(count))
      if (a.task.topic.isNotEmpty) a.task.topic,
  ];
}
