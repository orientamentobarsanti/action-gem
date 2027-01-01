import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:action_gem/app.dart';
import 'package:action_gem/core/errors/app_exception.dart';
import 'package:action_gem/core/errors/error_mapper.dart';
import 'package:action_gem/shared/widgets/error_banner.dart';

import '../data/settings_repository.dart';
import '../models/app_settings.dart';

final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  final store = ref.watch(secureSecretsStoreProvider);
  return SettingsRepository(store);
});

class SettingsState {
  final bool isLoading;
  final bool isSaving;
  final bool isResetting;
  final AppSettings settings;
  final SecretsBundle secrets;
  final AppException? error;
  final String? statusMessage;

  const SettingsState({
    this.isLoading = true,
    this.isSaving = false,
    this.isResetting = false,
    this.settings = const AppSettings(),
    this.secrets = const SecretsBundle(),
    this.error,
    this.statusMessage,
  });

  SettingsState copyWith({
    bool? isLoading,
    bool? isSaving,
    bool? isResetting,
    AppSettings? settings,
    SecretsBundle? secrets,
    AppException? error,
    bool clearError = false,
    String? statusMessage,
    bool clearStatus = false,
  }) {
    return SettingsState(
      isLoading: isLoading ?? this.isLoading,
      isSaving: isSaving ?? this.isSaving,
      isResetting: isResetting ?? this.isResetting,
      settings: settings ?? this.settings,
      secrets: secrets ?? this.secrets,
      error: clearError ? null : (error ?? this.error),
      statusMessage: clearStatus ? null : (statusMessage ?? this.statusMessage),
    );
  }
}

class SettingsController extends Notifier<SettingsState> {
  SettingsRepository get _repository => ref.read(settingsRepositoryProvider);

  @override
  SettingsState build() {
    Future.microtask(() => load());
    return const SettingsState();
  }

  void clearError() {
    state = state.copyWith(clearError: true);
  }

  void clearStatus() {
    state = state.copyWith(clearStatus: true);
  }

  Future<void> load({bool forceReload = false}) async {
    state =
        state.copyWith(isLoading: true, clearError: true, clearStatus: true);
    try {
      final settings = await _repository.loadSettings(forceReload: forceReload);
      final secrets = await _repository.loadSecrets(forceReload: forceReload);
      state = state.copyWith(
        isLoading: false,
        settings: settings,
        secrets: secrets,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: ErrorMapper.fromAny(e, context: 'SettingsController.load'),
      );
    }
  }

  Future<void> saveAll({
    required AppSettings settings,
    required SecretsBundle secrets,
  }) async {
    state = state.copyWith(isSaving: true, clearError: true, clearStatus: true);
    try {
      await _repository.saveSettings(settings);
      await _repository.saveSecrets(secrets);
      final reloadedSecrets = await _repository.loadSecrets(forceReload: true);
      state = state.copyWith(
        isSaving: false,
        settings: settings,
        secrets: reloadedSecrets,
        statusMessage: 'Impostazioni e chiavi salvate in sicurezza.',
      );
    } catch (e) {
      state = state.copyWith(
        isSaving: false,
        error: ErrorMapper.fromAny(e, context: 'SettingsController.saveAll'),
      );
    }
  }

  Future<void> resetAll() async {
    state =
        state.copyWith(isResetting: true, clearError: true, clearStatus: true);
    try {
      await _repository.resetAllMemoryAndStorage();
      state = const SettingsState(
        isLoading: false,
        isSaving: false,
        isResetting: false,
        settings: AppSettings(),
        secrets: SecretsBundle(),
        statusMessage:
            'Reset completato: tutte le chiavi e la memoria sono state cancellate.',
      );
    } catch (e) {
      state = state.copyWith(
        isResetting: false,
        error: ErrorMapper.fromAny(e, context: 'SettingsController.resetAll'),
      );
    }
  }
}

final settingsControllerProvider =
    NotifierProvider<SettingsController, SettingsState>(
  SettingsController.new,
);

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  final _formKey = GlobalKey<FormState>();

  final _ownerController = TextEditingController();
  final _repoController = TextEditingController();
  final _branchController = TextEditingController();
  final _descriptorController = TextEditingController();
  final _modelController = TextEditingController();

  final _githubPatController = TextEditingController();
  final _geminiKeyController = TextEditingController();
  final _openAiKeyController = TextEditingController();
  final _anthropicKeyController = TextEditingController();

  AiProviderKind _provider = AiProviderKind.gemini;
  bool _autoFallback = true;
  bool _obscureSecrets = true;
  bool _hydratedFromState = false;

  @override
  void dispose() {
    _ownerController.dispose();
    _repoController.dispose();
    _branchController.dispose();
    _descriptorController.dispose();
    _modelController.dispose();
    _githubPatController.dispose();
    _geminiKeyController.dispose();
    _openAiKeyController.dispose();
    _anthropicKeyController.dispose();
    super.dispose();
  }

  void _hydrateControllers(SettingsState state) {
    _ownerController.text = state.settings.owner;
    _repoController.text = state.settings.repo;
    _branchController.text = state.settings.branch;
    _descriptorController.text = state.settings.descriptorPath;
    _modelController.text = state.settings.preferredModel;
    _provider = state.settings.preferredProvider;
    _autoFallback = state.settings.autoFallbackOnQuota;

    _githubPatController.text = state.secrets.githubPat;
    _geminiKeyController.text = state.secrets.geminiApiKey;
    _openAiKeyController.text = state.secrets.openAiApiKey;
    _anthropicKeyController.text = state.secrets.anthropicApiKey;
    _hydratedFromState = true;
  }

  Future<void> _onSave() async {
    if (!_formKey.currentState!.validate()) return;

    final nextSettings = AppSettings(
      owner: _ownerController.text,
      repo: _repoController.text,
      branch: _branchController.text,
      descriptorPath: _descriptorController.text,
      preferredProvider: _provider,
      preferredModel: _modelController.text,
      autoFallbackOnQuota: _autoFallback,
    );

    final nextSecrets = SecretsBundle(
      githubPat: _githubPatController.text,
      geminiApiKey: _geminiKeyController.text,
      openAiApiKey: _openAiKeyController.text,
      anthropicApiKey: _anthropicKeyController.text,
    );

    await ref.read(settingsControllerProvider.notifier).saveAll(
          settings: nextSettings,
          secrets: nextSecrets,
        );
  }

  Future<void> _onConfirmReset() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset totale memoria e chiavi'),
        content: const Text(
          'Verranno cancellate tutte le API key, il PAT GitHub e le impostazioni '
          'salvate in memoria e nello storage sicuro. Dovrai reinserirle.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annulla'),
          ),
          FilledButton.tonal(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.errorContainer,
              foregroundColor: Theme.of(ctx).colorScheme.onErrorContainer,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Cancella tutto'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    await ref.read(settingsControllerProvider.notifier).resetAll();
    if (!mounted) return;
    _hydratedFromState = false;
    _hydrateControllers(ref.read(settingsControllerProvider));
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(settingsControllerProvider);
    final controller = ref.read(settingsControllerProvider.notifier);
    final themeMode = ref.watch(themeModeProvider);

    if (!state.isLoading && !_hydratedFromState) {
      _hydrateControllers(state);
    }

    if (state.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final theme = Theme.of(context);
    final isBusy = state.isSaving || state.isResetting;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 780),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (state.error != null) ...[
                  ErrorBanner(
                    error: state.error!,
                    onRetry: isBusy ? null : () => controller.load(forceReload: true),
                    onDismiss: controller.clearError,
                  ),
                  const SizedBox(height: 16),
                ],
                if (state.statusMessage != null) ...[
                  _FeedbackBanner(
                    isError: false,
                    title: 'Stato',
                    message: state.statusMessage!,
                    onDismiss: controller.clearStatus,
                  ),
                  const SizedBox(height: 16),
                ],
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Aspetto e tema', style: theme.textTheme.titleMedium),
                        const SizedBox(height: 12),
                        SegmentedButton<ThemeMode>(
                          segments: const [
                            ButtonSegment(
                              value: ThemeMode.system,
                              label: Text('Sistema'),
                              icon: Icon(Icons.brightness_auto),
                            ),
                            ButtonSegment(
                              value: ThemeMode.light,
                              label: Text('Chiaro'),
                              icon: Icon(Icons.light_mode_outlined),
                            ),
                            ButtonSegment(
                              value: ThemeMode.dark,
                              label: Text('Scuro'),
                              icon: Icon(Icons.dark_mode_outlined),
                            ),
                          ],
                          selected: <ThemeMode>{themeMode},
                          onSelectionChanged: (selection) {
                            ref
                                .read(themeModeProvider.notifier)
                                .set(selection.first);
                          },
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Repository GitHub',
                            style: theme.textTheme.titleMedium),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _ownerController,
                                decoration: const InputDecoration(
                                  labelText: 'Owner / Org',
                                  hintText: 'orientamentobarsanti',
                                  border: OutlineInputBorder(),
                                ),
                                validator: (v) {
                                  if (v != null && v.contains('/')) {
                                    return 'Non includere "/"';
                                  }
                                  return null;
                                },
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                controller: _repoController,
                                decoration: const InputDecoration(
                                  labelText: 'Repository',
                                  hintText: 'incubator-action-gem',
                                  border: OutlineInputBorder(),
                                ),
                                validator: (v) {
                                  if (v != null && v.contains('/')) {
                                    return 'Non includere "/"';
                                  }
                                  return null;
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _branchController,
                                decoration: const InputDecoration(
                                  labelText: 'Branch predefinito',
                                  hintText: 'main',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                controller: _descriptorController,
                                decoration: const InputDecoration(
                                  labelText: 'File descrittore repo',
                                  hintText: 'repo_map.json',
                                  border: OutlineInputBorder(),
                                ),
                                validator: (v) {
                                  if (v == null || v.trim().isEmpty) {
                                    return 'Percorso obbligatorio';
                                  }
                                  return null;
                                },
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Chiavi API (Salvate in locale)',
                                style: theme.textTheme.titleMedium,
                              ),
                            ),
                            IconButton(
                              tooltip: _obscureSecrets
                                  ? 'Mostra chiavi'
                                  : 'Nascondi chiavi',
                              onPressed: () => setState(
                                  () => _obscureSecrets = !_obscureSecrets),
                              icon: Icon(
                                _obscureSecrets
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        _SecretField(
                          controller: _githubPatController,
                          label: 'GitHub Fine-Grained PAT',
                          hint: 'github_pat_...',
                          obscure: _obscureSecrets,
                        ),
                        const SizedBox(height: 12),
                        _SecretField(
                          controller: _geminiKeyController,
                          label: 'Gemini API Key',
                          hint: 'AIza...',
                          obscure: _obscureSecrets,
                        ),
                        const SizedBox(height: 12),
                        _SecretField(
                          controller: _openAiKeyController,
                          label: 'OpenAI API Key (Fallback)',
                          hint: 'sk-...',
                          obscure: _obscureSecrets,
                        ),
                        const SizedBox(height: 12),
                        _SecretField(
                          controller: _anthropicKeyController,
                          label: 'Anthropic API Key (Fallback)',
                          hint: 'sk-ant-...',
                          obscure: _obscureSecrets,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Routing AI & Fallback',
                            style: theme.textTheme.titleMedium),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<AiProviderKind>(
                                key: ValueKey<AiProviderKind>(_provider),
                                initialValue: _provider,
                                decoration: const InputDecoration(
                                  labelText: 'Provider principale',
                                  border: OutlineInputBorder(),
                                ),
                                items: AiProviderKind.values
                                    .map(
                                      (p) => DropdownMenuItem(
                                        value: p,
                                        child: Text(p.label),
                                      ),
                                    )
                                    .toList(),
                                onChanged: (val) {
                                  if (val != null) {
                                    setState(() => _provider = val);
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                controller: _modelController,
                                decoration: const InputDecoration(
                                  labelText: 'Modello preferito',
                                  hintText: 'gemini-flash-latest',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text(
                              'Fallback automatico su quota/token esauriti'),
                          subtitle: const Text(
                            'Passa in automatico a modelli/provider di riserva in caso di 429 o quota.',
                          ),
                          value: _autoFallback,
                          onChanged: (v) => setState(() => _autoFallback = v),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  runSpacing: 12,
                  children: [
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: theme.colorScheme.error,
                        side: BorderSide(color: theme.colorScheme.error),
                      ),
                      onPressed: isBusy ? null : _onConfirmReset,
                      icon: state.isResetting
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.delete_forever_outlined),
                      label: const Text('Reset totale memoria'),
                    ),
                    FilledButton.icon(
                      onPressed: isBusy ? null : _onSave,
                      icon: state.isSaving
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.save_outlined),
                      label: const Text('Salva impostazioni e chiavi'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SecretField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String hint;
  final bool obscure;

  const _SecretField({
    required this.controller,
    required this.label,
    required this.hint,
    required this.obscure,
  });

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      obscureText: obscure,
      autocorrect: false,
      enableSuggestions: false,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        border: const OutlineInputBorder(),
      ),
    );
  }
}

class _FeedbackBanner extends StatelessWidget {
  final bool isError;
  final String title;
  final String message;
  final VoidCallback? onDismiss;

  const _FeedbackBanner({
    required this.isError,
    required this.title,
    required this.message,
    this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = isError ? scheme.errorContainer : scheme.primaryContainer;
    final fg = isError ? scheme.onErrorContainer : scheme.onPrimaryContainer;

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              isError ? Icons.error_outline : Icons.check_circle_outline,
              color: fg,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: TextStyle(fontWeight: FontWeight.bold, color: fg)),
                  const SizedBox(height: 2),
                  Text(message, style: TextStyle(color: fg)),
                ],
              ),
            ),
            if (onDismiss != null)
              IconButton(
                onPressed: onDismiss,
                icon: Icon(Icons.close, size: 18, color: fg),
                tooltip: 'Chiudi',
              ),
          ],
        ),
      ),
    );
  }
}