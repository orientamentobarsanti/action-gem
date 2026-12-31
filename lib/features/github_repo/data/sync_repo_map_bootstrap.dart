import 'package:flutter/services.dart';

import 'package:action_gem/features/github_repo/models/repo_models.dart';

class SyncRepoMapBootstrap {
  const SyncRepoMapBootstrap._();

  static const String generateScriptPath = 'scripts/generate_repo_map.py';
  static const String enrichScriptPath = 'scripts/enrich_repo_map.py';
  static const String workflowPath = '.github/workflows/sync-repo-map.yml';
  static const String docPath = 'docs/sync-repo-map.md';

  static const Map<String, String> assetByRepoPath = <String, String>{
    generateScriptPath: 'assets/templates/sync_repo_map/generate_repo_map.py',
    enrichScriptPath: 'assets/templates/sync_repo_map/enrich_repo_map.py',
    workflowPath: 'assets/templates/sync_repo_map/sync-repo-map.yml',
    docPath: 'assets/templates/sync_repo_map/sync-repo-map.md',
  };

  static List<String> requiredPaths() => assetByRepoPath.keys.toList();

  static List<String> missingPaths(List<TreeEntry> tree) {
    final existing = tree.map((e) => e.path).toSet();
    return assetByRepoPath.keys.where((p) => !existing.contains(p)).toList();
  }

  static Future loadFilesToInsert({
    AssetBundle? bundle,
  }) async {
    final activeBundle = bundle ?? rootBundle;
    final result = <String, String>{};

    for (final entry in assetByRepoPath.entries) {
      result[entry.key] = await activeBundle.loadString(entry.value);
    }

    return result;
  }

  static String updateReadmeWithSyncDoc(String currentReadme) {
    const line =
        '- [Sincronizza la Repo Map JSON](docs/sync-repo-map.md) — workflow manuale `workflow_dispatch` per aggiornare `repo_map.json`.';
    if (currentReadme.contains('docs/sync-repo-map.md')) {
      return currentReadme;
    }

    const anchor = '- [File descrittore: repo_map.json]';
    if (currentReadme.contains(anchor)) {
      return currentReadme.replaceFirst(anchor, '$line\n$anchor');
    }

    final trimmed = currentReadme.trimRight();
    return '$trimmed\n\n$line\n';
  }
}