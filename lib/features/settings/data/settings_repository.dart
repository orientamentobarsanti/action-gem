import 'dart:convert';

import 'package:action_gem/core/errors/app_exception.dart';
import 'package:action_gem/core/errors/error_mapper.dart';
import 'package:action_gem/core/storage/secure_secrets_store.dart';

import '../models/app_settings.dart';

class SettingsRepository {
  static const String _settingsStorageKey = 'action_gem_app_settings_json';

  final SecureSecretsStore _secretsStore;
  AppSettings _memorySettings = const AppSettings();

  SettingsRepository(this._secretsStore);

  AppSettings get currentSettings => _memorySettings;

  Future<AppSettings> loadSettings({bool forceReload = false}) async {
    try {
      if (!forceReload && _memorySettings != const AppSettings()) {
        return _memorySettings;
      }

      final raw = await _secretsStore.readRaw(_settingsStorageKey);
      if (raw == null || raw.trim().isEmpty) {
        _memorySettings = const AppSettings();
        return _memorySettings;
      }

      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        throw const AppException(
          category: AppErrorCategory.parsing,
          code: 'SETTINGS_CORRUPT',
          userMessage: 'Impostazioni salvate non leggibili.',
          suggestion:
              'Usa il Reset totale per ripristinare i valori predefiniti.',
        );
      }

      _memorySettings = AppSettings.fromJson(decoded);
      return _memorySettings;
    } catch (e, st) {
      throw ErrorMapper.fromAny(e, context: 'loadSettings', stackTrace: st);
    }
  }

  Future<void> saveSettings(AppSettings settings) async {
    try {
      _validateSettings(settings);
      final encoded = jsonEncode(settings.toJson());
      await _secretsStore.writeRaw(_settingsStorageKey, encoded);
      _memorySettings = settings;
    } catch (e, st) {
      throw ErrorMapper.fromAny(e, context: 'saveSettings', stackTrace: st);
    }
  }

  Future<SecretsBundle> loadSecrets({bool forceReload = false}) async {
    try {
      // Nota: forceReload non deve mai cancellare lo storage prima della lettura.
      final _ = forceReload;
      final githubPat = await _secretsStore.read(SecretKey.githubPat) ?? '';
      final gemini = await _secretsStore.read(SecretKey.geminiApiKey) ?? '';
      final openai = await _secretsStore.read(SecretKey.openaiApiKey) ?? '';
      final anthropic =
          await _secretsStore.read(SecretKey.anthropicApiKey) ?? '';

      return SecretsBundle(
        githubPat: githubPat,
        geminiApiKey: gemini,
        openAiApiKey: openai,
        anthropicApiKey: anthropic,
      );
    } catch (e, st) {
      throw ErrorMapper.fromAny(e, context: 'loadSecrets', stackTrace: st);
    }
  }

  Future<void> saveSecrets(SecretsBundle bundle) async {
    try {
      await _secretsStore.write(SecretKey.githubPat, bundle.githubPat);
      await _secretsStore.write(SecretKey.geminiApiKey, bundle.geminiApiKey);
      await _secretsStore.write(SecretKey.openaiApiKey, bundle.openAiApiKey);
      await _secretsStore.write(
        SecretKey.anthropicApiKey,
        bundle.anthropicApiKey,
      );
    } catch (e, st) {
      throw ErrorMapper.fromAny(e, context: 'saveSecrets', stackTrace: st);
    }
  }

  /// Cancella completamente tutte le chiavi e le impostazioni sia in memoria che su storage.
  Future<void> resetAllMemoryAndStorage() async {
    try {
      _memorySettings = const AppSettings();
      await _secretsStore.wipeAllMemoryAndStorage();
    } catch (e, st) {
      throw ErrorMapper.fromAny(
        e,
        context: 'resetAllMemoryAndStorage',
        stackTrace: st,
      );
    }
  }

  void _validateSettings(AppSettings settings) {
    final owner = settings.owner.trim();
    final repo = settings.repo.trim();
    if (owner.isNotEmpty && owner.contains('/')) {
      throw const AppException(
        category: AppErrorCategory.validation,
        code: 'INVALID_REPO_OWNER',
        userMessage: 'Il campo Owner non deve contenere "/".',
        suggestion: 'Inserisci solo il nome utente o organizzazione GitHub.',
      );
    }
    if (repo.isNotEmpty && repo.contains('/')) {
      throw const AppException(
        category: AppErrorCategory.validation,
        code: 'INVALID_REPO_NAME',
        userMessage: 'Il campo Repository non deve contenere "/".',
        suggestion: 'Inserisci solo il nome del repository.',
      );
    }
    if (settings.descriptorPath.trim().isEmpty) {
      throw const AppException(
        category: AppErrorCategory.validation,
        code: 'EMPTY_DESCRIPTOR_PATH',
        userMessage: 'Il percorso del file descrittore non può essere vuoto.',
        suggestion: 'Usa ad esempio repo_map.json o docs/repo_descriptor.yaml.',
      );
    }
  }
}