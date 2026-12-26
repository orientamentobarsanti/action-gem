import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

enum SecretKey {
  githubPat('action_gem_github_pat'),
  geminiApiKey('action_gem_gemini_api_key'),
  openaiApiKey('action_gem_openai_api_key'),
  anthropicApiKey('action_gem_anthropic_api_key'),
  settingsJson('action_gem_settings_json');

  final String storageKey;
  const SecretKey(this.storageKey);
}

class SecureSecretsStore {
  final FlutterSecureStorage _storage;
  final Map<String, String> _memoryCache = <String, String>{};

  SecureSecretsStore({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
            );

  Future<String?> read(SecretKey key) async {
    final cached = _memoryCache[key.storageKey];
    if (cached != null) {
      return cached;
    }
    final value = await _storage.read(key: key.storageKey);
    if (value != null) {
      _memoryCache[key.storageKey] = value;
    }
    return value;
  }

  Future<void> write(SecretKey key, String value) async {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      await delete(key);
      return;
    }
    _memoryCache[key.storageKey] = trimmed;
    await _storage.write(key: key.storageKey, value: trimmed);
  }

  Future<void> delete(SecretKey key) async {
    _memoryCache.remove(key.storageKey);
    await _storage.delete(key: key.storageKey);
  }

  Future<String?> readRaw(String key) async {
    if (_memoryCache.containsKey(key)) {
      return _memoryCache[key];
    }
    final value = await _storage.read(key: key);
    if (value != null) {
      _memoryCache[key] = value;
    }
    return value;
  }

  Future<void> writeRaw(String key, String value) async {
    _memoryCache[key] = value;
    await _storage.write(key: key, value: value);
  }

  Future<void> wipeAllMemoryAndStorage() async {
    _memoryCache.clear();
    await _storage.deleteAll();
  }
}
