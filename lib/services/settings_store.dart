import 'package:shared_preferences/shared_preferences.dart';

/// Local, on-device storage (no account). Everything lives in SharedPreferences.
class SettingsStore {
  static const _apiKeyKey = 'gemini_api_key';
  static const _modelKey = 'gemini_model';
  static const _markingModelKey = 'gemini_marking_model';
  static const _legacyAnthropicKey = 'anthropic_api_key';

  Future<String?> getApiKey() async {
    final p = await SharedPreferences.getInstance();
    final k = p.getString(_apiKeyKey);
    return (k == null || k.isEmpty) ? null : k;
  }

  Future<void> setApiKey(String? key) async {
    final p = await SharedPreferences.getInstance();
    // The app no longer uses Claude; don't keep an unused secret around.
    await p.remove(_legacyAnthropicKey);
    if (key == null || key.trim().isEmpty) {
      await p.remove(_apiKeyKey);
    } else {
      await p.setString(_apiKeyKey, key.trim());
    }
  }

  /// Null means "use the default model".
  Future<String?> getModel() async {
    final p = await SharedPreferences.getInstance();
    final m = p.getString(_modelKey);
    return (m == null || m.isEmpty) ? null : m;
  }

  Future<void> setModel(String? model) async {
    final p = await SharedPreferences.getInstance();
    if (model == null || model.trim().isEmpty) {
      await p.remove(_modelKey);
    } else {
      await p.setString(_modelKey, model.trim());
    }
  }

  /// Model for marking exam texts; null means the default.
  Future<String?> getMarkingModel() async {
    final p = await SharedPreferences.getInstance();
    final m = p.getString(_markingModelKey);
    return (m == null || m.isEmpty) ? null : m;
  }

  Future<void> setMarkingModel(String? model) async {
    final p = await SharedPreferences.getInstance();
    if (model == null || model.trim().isEmpty) {
      await p.remove(_markingModelKey);
    } else {
      await p.setString(_markingModelKey, model.trim());
    }
  }
}
