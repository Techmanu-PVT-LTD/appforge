import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// User-supplied secrets (API keys, tokens) live in secure storage;
/// plain preferences live in shared preferences.
class SettingsRepository {
  SettingsRepository(this._prefs);

  static const _secure = FlutterSecureStorage();
  static const _anthropicKey = 'anthropic_api_key';
  static const _githubToken = 'github_token';
  static const _autoCommitKey = 'auto_commit';
  static const _modelKey = 'model';

  static const defaultModel = 'claude-opus-5-5';

  final SharedPreferences _prefs;

  Future<String?> anthropicKey() => _read(_anthropicKey);
  Future<void> setAnthropicKey(String? value) => _write(_anthropicKey, value);

  Future<String?> githubToken() => _read(_githubToken);
  Future<void> setGithubToken(String? value) => _write(_githubToken, value);

  bool get autoCommit => _prefs.getBool(_autoCommitKey) ?? true;
  Future<void> setAutoCommit(bool value) =>
      _prefs.setBool(_autoCommitKey, value);

  String get model => _prefs.getString(_modelKey) ?? defaultModel;
  Future<void> setModel(String value) => _prefs.setString(_modelKey, value);

  Future<String?> _read(String key) async {
    final value = await _secure.read(key: key);
    return (value == null || value.isEmpty) ? null : value;
  }

  Future<void> _write(String key, String? value) async {
    final trimmed = value?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      await _secure.delete(key: key);
    } else {
      await _secure.write(key: key, value: trimmed);
    }
  }
}
