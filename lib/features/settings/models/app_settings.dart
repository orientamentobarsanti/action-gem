import 'dart:convert';

enum AiProviderKind {
  gemini('Gemini'),
  openai('OpenAI'),
  anthropic('Anthropic');

  final String label;
  const AiProviderKind(this.label);
}

class SecretsBundle {
  final String githubPat;
  final String geminiApiKey;
  final String openAiApiKey;
  final String anthropicApiKey;

  const SecretsBundle({
    this.githubPat = '',
    this.geminiApiKey = '',
    this.openAiApiKey = '',
    this.anthropicApiKey = '',
  });
  bool get hasAnyAiKey =>
      geminiApiKey.trim().isNotEmpty ||
      openAiApiKey.trim().isNotEmpty ||
      anthropicApiKey.trim().isNotEmpty;
}

class AppSettings {
  final String owner;
  final String repo;
  final String branch;
  final String descriptorPath;
  final AiProviderKind preferredProvider;
  final String preferredModel;
  final bool autoFallbackOnQuota;

  const AppSettings({
    this.owner = '',
    this.repo = '',
    this.branch = 'main',
    this.descriptorPath = 'repo_map.json',
    this.preferredProvider = AiProviderKind.gemini,
    this.preferredModel = 'gemini-flash-latest',
    this.autoFallbackOnQuota = true,
  });

  bool get hasValidRepoTarget {
    final o = owner.trim();
    final r = repo.trim();
    return o.isNotEmpty && r.isNotEmpty && !o.contains('/') && !r.contains('/');
  }

  factory AppSettings.defaults() => const AppSettings();

  AppSettings copyWith({
    String? owner,
    String? repo,
    String? branch,
    String? descriptorPath,
    AiProviderKind? preferredProvider,
    String? preferredModel,
    bool? autoFallbackOnQuota,
  }) {
    return AppSettings(
      owner: owner ?? this.owner,
      repo: repo ?? this.repo,
      branch: branch ?? this.branch,
      descriptorPath: descriptorPath ?? this.descriptorPath,
      preferredProvider: preferredProvider ?? this.preferredProvider,
      preferredModel: preferredModel ?? this.preferredModel,
      autoFallbackOnQuota: autoFallbackOnQuota ?? this.autoFallbackOnQuota,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'owner': owner,
        'repo': repo,
        'branch': branch,
        'descriptorPath': descriptorPath,
        'preferredProvider': preferredProvider.name,
        'preferredModel': preferredModel,
        'autoFallbackOnQuota': autoFallbackOnQuota,
      };

  String toJsonString() => jsonEncode(toJson());

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    final rawProvider = (json['preferredProvider'] as String? ?? 'gemini').toLowerCase();
    final provider = AiProviderKind.values.firstWhere(
      (p) => p.name == rawProvider,
      orElse: () => AiProviderKind.gemini,
    );

    return AppSettings(
      owner: json['owner'] as String? ?? '',
      repo: json['repo'] as String? ?? '',
      branch: json['branch'] as String? ?? 'main',
      descriptorPath: json['descriptorPath'] as String? ?? 'repo_map.json',
      preferredProvider: provider,
      preferredModel: json['preferredModel'] as String? ?? 'gemini-3.5-flash-lite',
      autoFallbackOnQuota: json['autoFallbackOnQuota'] as bool? ?? true,
    );
  }

  factory AppSettings.fromJsonString(String raw) {
    if (raw.trim().isEmpty) return AppSettings.defaults();
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) return AppSettings.defaults();
    return AppSettings.fromJson(decoded);
  }
}