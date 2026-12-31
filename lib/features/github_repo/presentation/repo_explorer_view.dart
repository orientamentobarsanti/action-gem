import 'package:action_gem/app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:action_gem/core/errors/app_exception.dart';
import 'package:action_gem/core/errors/error_mapper.dart';
import 'package:action_gem/core/storage/secure_secrets_store.dart';
import 'package:action_gem/features/settings/presentation/settings_page.dart';
import 'package:action_gem/shared/widgets/error_banner.dart';
import 'package:action_gem/shared/widgets/repo_file_editor.dart';

import '../data/descriptor_parser.dart';
import '../data/github_api_client.dart';
import '../data/sync_repo_map_bootstrap.dart';
import '../models/repo_models.dart';
import 'workflow_runner_sheet.dart';

final githubApiClientProvider = Provider<GithubApiClient>((ref) {
  return GithubApiClient();
});

class RepoExplorerState {
  final bool isLoading;
  final bool isLoadingFile;
  final bool isPushingDrafts;
  final String selectedBranch;
  final List<BranchInfo> branches;
  final List<CommitInfo> commits;
  final List<TreeEntry> tree;
  final List<WorkflowFile> workflows;
  final RepoDescriptor? descriptor;
  final String? selectedFilePath;
  final String? selectedFileContent;
  final bool selectedIsNewFile;
  final Map<String, String> stagedFiles;
  final Set<String> newFilePaths;
  final String searchQuery;
  final String? lastPushSummary;
  final AppException? error;

  const RepoExplorerState({
    this.isLoading = false,
    this.isLoadingFile = false,
    this.isPushingDrafts = false,
    this.selectedBranch = 'main',
    this.branches = const [],
    this.commits = const [],
    this.tree = const [],
    this.workflows = const [],
    this.descriptor,
    this.selectedFilePath,
    this.selectedFileContent,
    this.selectedIsNewFile = false,
    this.stagedFiles = const {},
    this.newFilePaths = const {},
    this.searchQuery = '',
    this.lastPushSummary,
    this.error,
  });

  RepoExplorerState copyWith({
    bool? isLoading,
    bool? isLoadingFile,
    bool? isPushingDrafts,
    String? selectedBranch,
    List<BranchInfo>? branches,
    List<CommitInfo>? commits,
    List<TreeEntry>? tree,
    List<WorkflowFile>? workflows,
    RepoDescriptor? descriptor,
    String? selectedFilePath,
    String? selectedFileContent,
    bool? selectedIsNewFile,
    Map<String, String>? stagedFiles,
    Set<String>? newFilePaths,
    String? searchQuery,
    String? lastPushSummary,
    bool clearLastPushSummary = false,
    AppException? error,
    bool clearError = false,
  }) {
    return RepoExplorerState(
      isLoading: isLoading ?? this.isLoading,
      isLoadingFile: isLoadingFile ?? this.isLoadingFile,
      isPushingDrafts: isPushingDrafts ?? this.isPushingDrafts,
      selectedBranch: selectedBranch ?? this.selectedBranch,
      branches: branches ?? this.branches,
      commits: commits ?? this.commits,
      tree: tree ?? this.tree,
      workflows: workflows ?? this.workflows,
      descriptor: descriptor ?? this.descriptor,
      selectedFilePath: selectedFilePath ?? this.selectedFilePath,
      selectedFileContent: selectedFileContent ?? this.selectedFileContent,
      selectedIsNewFile: selectedIsNewFile ?? this.selectedIsNewFile,
      stagedFiles: stagedFiles ?? this.stagedFiles,
      newFilePaths: newFilePaths ?? this.newFilePaths,
      searchQuery: searchQuery ?? this.searchQuery,
      lastPushSummary: clearLastPushSummary
          ? null
          : (lastPushSummary ?? this.lastPushSummary),
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class RepoExplorerController extends Notifier<RepoExplorerState> {
  @override
  RepoExplorerState build() => const RepoExplorerState();

  void clearError() {
    state = state.copyWith(clearError: true);
  }

  String _normalizePath(String raw) {
    return raw
        .trim()
        .replaceAll('\\', '/')
        .replaceAll(RegExp(r'^/+'), '')
        .replaceAll(RegExp(r'/+'), '/');
  }

  Future<String> _resolveToken() async {
    final secrets = ref.read(settingsControllerProvider).secrets;
    if (secrets.githubPat.trim().isNotEmpty) {
      return secrets.githubPat.trim();
    }
    final stored = await ref
        .read(secureSecretsStoreProvider)
        .read(SecretKey.githubPat);
    return (stored ?? '').trim();
  }

  Future<void> refreshRepo({String? branchOverride}) async {
    final settings = ref.read(settingsControllerProvider).settings;
    if (!settings.hasValidRepoTarget) {
      state = state.copyWith(
        error: const AppException(
          code: 'REPO_NOT_CONFIGURED',
          category: AppErrorCategory.validation,
          userMessage: 'Owner o repository GitHub non impostati.',
          suggestion: 'Configurali nella scheda Impostazioni.',
        ),
      );
      return;
    }

    final branch = (branchOverride ??
            (state.branches.isNotEmpty
                ? state.selectedBranch
                : settings.branch))
        .trim();

    state = state.copyWith(
      isLoading: true,
      selectedBranch: branch.isEmpty ? 'main' : branch,
      clearError: true,
    );

    try {
      final token = await _resolveToken();
      final api = ref.read(githubApiClientProvider);

      final branches = await api.listBranches(
        token: token,
        owner: settings.owner,
        repo: settings.repo,
      );
      final activeBranch = branches.any((b) => b.name == state.selectedBranch)
          ? state.selectedBranch
          : (branches.isNotEmpty ? branches.first.name : state.selectedBranch);

      final commits = await api.listCommits(
        token: token,
        owner: settings.owner,
        repo: settings.repo,
        branch: activeBranch,
      );
      final tree = await api.getRecursiveTree(
        token: token,
        owner: settings.owner,
        repo: settings.repo,
        treeShaOrBranch: activeBranch,
      );
      final workflows = await api.listDispatchWorkflows(
        token: token,
        owner: settings.owner,
        repo: settings.repo,
        ref: activeBranch,
      );

      RepoDescriptor? descriptor;
      if (tree.any((e) => e.path == settings.descriptorPath)) {
        try {
          final raw = await api.getFileContent(
            token: token,
            owner: settings.owner,
            repo: settings.repo,
            path: settings.descriptorPath,
            ref: activeBranch,
          );
          descriptor = DescriptorParser.parse(
            path: settings.descriptorPath,
            rawContent: raw,
          );
        } on AppException {
          descriptor = null;
        }
      }

      state = state.copyWith(
        isLoading: false,
        selectedBranch: activeBranch,
        branches: branches,
        commits: commits,
        tree: tree,
        workflows: workflows,
        descriptor: descriptor,
      );
    } catch (e, st) {
      state = state.copyWith(
        isLoading: false,
        error: ErrorMapper.fromAny(
          e,
          context: 'RepoExplorerController.refreshRepo',
          stackTrace: st,
        ),
      );
    }
  }

  Future<void> openFile(String path) async {
    final normalized = _normalizePath(path);
    if (normalized.isEmpty) return;

    if (state.stagedFiles.containsKey(normalized)) {
      state = state.copyWith(
        isLoadingFile: false,
        selectedFilePath: normalized,
        selectedFileContent: state.stagedFiles[normalized],
        selectedIsNewFile: state.newFilePaths.contains(normalized),
        clearError: true,
      );
      return;
    }

    final settings = ref.read(settingsControllerProvider).settings;
    if (!settings.hasValidRepoTarget) return;

    state = state.copyWith(
      isLoadingFile: true,
      selectedFilePath: normalized,
      selectedIsNewFile: false,
      clearError: true,
    );

    try {
      final token = await _resolveToken();
      final content = await ref.read(githubApiClientProvider).getFileContent(
            token: token,
            owner: settings.owner,
            repo: settings.repo,
            path: normalized,
            ref: state.selectedBranch,
          );
      state = state.copyWith(
        isLoadingFile: false,
        selectedFileContent: content,
      );
    } catch (e, st) {
      state = state.copyWith(
        isLoadingFile: false,
        error: ErrorMapper.fromAny(e, context: 'openFile', stackTrace: st),
      );
    }
  }

  void createDraftFile(String rawPath, {String initialContent = ''}) {
    final path = _normalizePath(rawPath);
    if (path.isEmpty) return;

    final nextStaged = <String, String>{
      ...state.stagedFiles,
      path: state.stagedFiles[path] ?? initialContent,
    };
    final nextNew = <String>{...state.newFilePaths, path};

    state = state.copyWith(
      selectedFilePath: path,
      selectedFileContent: nextStaged[path],
      selectedIsNewFile: true,
      stagedFiles: nextStaged,
      newFilePaths: nextNew,
      clearError: true,
    );
  }

  void confirmDraftFile(String path, String content, {bool isNew = false}) {
    final normalized = _normalizePath(path);
    if (normalized.isEmpty) return;

    final nextStaged = <String, String>{
      ...state.stagedFiles,
      normalized: content,
    };
    final nextNew = <String>{...state.newFilePaths};
    if (isNew) {
      nextNew.add(normalized);
    }

    state = state.copyWith(
      selectedFilePath: normalized,
      selectedFileContent: content,
      stagedFiles: nextStaged,
      newFilePaths: nextNew,
      clearError: true,
    );
  }

  void removeDraft(String path) {
    final nextStaged = <String, String>{...state.stagedFiles}..remove(path);
    final nextNew = <String>{...state.newFilePaths}..remove(path);
    state = state.copyWith(
      stagedFiles: nextStaged,
      newFilePaths: nextNew,
    );
  }

  Future<void> stageSyncRepoMapKit() async {
    final settings = ref.read(settingsControllerProvider).settings;
    if (!settings.hasValidRepoTarget) return;

    try {
      final templateFiles = await SyncRepoMapBootstrap.loadFilesToInsert();
      final missing = SyncRepoMapBootstrap.missingPaths(state.tree);

      final nextStaged = <String, String>{
        ...state.stagedFiles,
        ...templateFiles,
      };
      final nextNew = <String>{
        ...state.newFilePaths,
        ...missing,
      };

      try {
        final token = await _resolveToken();
        final currentReadme = state.stagedFiles['README.md'] ??
            await ref.read(githubApiClientProvider).getFileContent(
                  token: token,
                  owner: settings.owner,
                  repo: settings.repo,
                  path: 'README.md',
                  ref: state.selectedBranch,
                );
        nextStaged['README.md'] =
            SyncRepoMapBootstrap.updateReadmeWithSyncDoc(currentReadme);
      } catch (_) {
        nextStaged['README.md'] =
            SyncRepoMapBootstrap.updateReadmeWithSyncDoc('');
        nextNew.add('README.md');
      }

      state = state.copyWith(
        stagedFiles: nextStaged,
        newFilePaths: nextNew,
        clearError: true,
      );
    } catch (e, st) {
      state = state.copyWith(
        error: ErrorMapper.fromAny(
          e,
          context: 'RepoExplorerController.stageSyncRepoMapKit',
          stackTrace: st,
        ),
      );
    }
  }

  Future<void> pushAllStaged({required String message}) async {
    final trimmedMessage = message.trim();
    if (state.stagedFiles.isEmpty) return;

    if (trimmedMessage.isEmpty) {
      state = state.copyWith(
        error: const AppException(
          code: 'EMPTY_COMMIT_MESSAGE',
          category: AppErrorCategory.validation,
          userMessage: 'Inserisci un messaggio di commit prima del push.',
        ),
      );
      return;
    }

    final settings = ref.read(settingsControllerProvider).settings;
    if (!settings.hasValidRepoTarget) return;

    state = state.copyWith(
      isPushingDrafts: true,
      clearError: true,
      clearLastPushSummary: true,
    );

    try {
      final token = await _resolveToken();
      final result =
          await ref.read(githubApiClientProvider).pushAtomicChanges(
                token: token,
                owner: settings.owner,
                repo: settings.repo,
                branch: state.selectedBranch,
                message: trimmedMessage,
                fileContentsByPath: state.stagedFiles,
              );

      state = state.copyWith(
        isPushingDrafts: false,
        stagedFiles: const {},
        newFilePaths: const {},
        lastPushSummary:
            'Commit unico ${result.commitSha.substring(0, 7)} su ${result.branch} (${result.filesCount} file)',
      );

      await refreshRepo(branchOverride: result.branch);
    } catch (e, st) {
      state = state.copyWith(
        isPushingDrafts: false,
        error: ErrorMapper.fromAny(
          e,
          context: 'RepoExplorerController.pushAllStaged',
          stackTrace: st,
        ),
      );
    }
  }

  Future<void> dispatchWorkflow({
    required String workflowPathOrId,
    required String branch,
    required Map<String, String> inputs,
  }) async {
    final settings = ref.read(settingsControllerProvider).settings;
    final token = await _resolveToken();
    await ref.read(githubApiClientProvider).dispatchWorkflow(
          token: token,
          owner: settings.owner,
          repo: settings.repo,
          workflowPath: workflowPathOrId,
          ref: branch,
          inputs: inputs,
        );
  }

  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query);
  }
}

final repoExplorerControllerProvider =
    NotifierProvider<RepoExplorerController, RepoExplorerState>(
  RepoExplorerController.new,
);

class RepoExplorerView extends ConsumerStatefulWidget {
  const RepoExplorerView({super.key});

  @override
  ConsumerState<RepoExplorerView> createState() => _RepoExplorerViewState();
}

class _RepoExplorerViewState extends ConsumerState<RepoExplorerView> {
  final _commitController =
      TextEditingController(text: 'chore: aggiorna file e sync repo map');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(repoExplorerControllerProvider.notifier).refreshRepo();
    });
  }

  @override
  void dispose() {
    _commitController.dispose();
    super.dispose();
  }

  Future<void> _promptNewFile() async {
    final controller = TextEditingController();
    final path = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nuovo file nel repository'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Percorso (crea cartelle automaticamente)',
            hintText: 'lib/features/nuova/helper.dart',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: const Text('Crea bozza'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (path == null || path.trim().isEmpty) return;
    ref.read(repoExplorerControllerProvider.notifier).createDraftFile(path);
  }

  void _openWorkflowSheet(RepoExplorerState state) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => WorkflowRunnerSheet(
        workflows: state.workflows,
        branches: state.branches,
        initialBranch: state.selectedBranch,
        onDispatch: ({
          required workflowPathOrId,
          required branch,
          required inputs,
        }) =>
            ref.read(repoExplorerControllerProvider.notifier).dispatchWorkflow(
                  workflowPathOrId: workflowPathOrId,
                  branch: branch,
                  inputs: inputs,
                ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(repoExplorerControllerProvider);
    final controller = ref.read(repoExplorerControllerProvider.notifier);
    final isWide = MediaQuery.sizeOf(context).width >= 1000;
    final missingBootstrap = SyncRepoMapBootstrap.missingPaths(state.tree);

    final dropdownValue =
        state.branches.any((b) => b.name == state.selectedBranch)
            ? state.selectedBranch
            : null;

    final allPaths = <String>{
      ...state.tree.where((e) => e.isFile).map((e) => e.path),
      ...state.stagedFiles.keys,
    }.where((p) {
      if (state.searchQuery.trim().isEmpty) return true;
      return p.toLowerCase().contains(state.searchQuery.toLowerCase());
    }).toList()
      ..sort();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 220,
                child: DropdownButtonFormField<String>(
                  key: ValueKey<String?>(dropdownValue),
                  value: dropdownValue,
                  hint: Text(state.selectedBranch),
                  decoration: const InputDecoration(
                    labelText: 'Branch',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  items: state.branches
                      .map((b) =>
                          DropdownMenuItem(value: b.name, child: Text(b.name)))
                      .toList(),
                  onChanged: (branch) {
                    if (branch != null) {
                      controller.refreshRepo(branchOverride: branch);
                    }
                  },
                ),
              ),
              SizedBox(
                width: 240,
                child: TextField(
                  onChanged: controller.setSearchQuery,
                  decoration: const InputDecoration(
                    labelText: 'Filtra file',
                    prefixIcon: Icon(Icons.search),
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              OutlinedButton.icon(
                onPressed: _promptNewFile,
                icon: const Icon(Icons.note_add_outlined),
                label: const Text('Nuovo file'),
              ),
              FilledButton.icon(
                onPressed:
                    state.isLoading ? null : () => controller.refreshRepo(),
                icon: state.isLoading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh),
                label: const Text('Aggiorna'),
              ),
              OutlinedButton.icon(
                onPressed: state.workflows.isEmpty
                    ? null
                    : () => _openWorkflowSheet(state),
                icon: const Icon(Icons.play_circle_outline),
                label: Text('Actions (${state.workflows.length})'),
              ),
            ],
          ),
        ),
        if (missingBootstrap.isNotEmpty && state.tree.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Card(
              color: Theme.of(context).colorScheme.secondaryContainer,
              child: ListTile(
                leading: const Icon(Icons.auto_fix_high_outlined),
                title: const Text('Kit Sync Repo Map non completo'),
                subtitle: Text('Mancanti: ${missingBootstrap.join(", ")}'),
                trailing: FilledButton.tonal(
                  onPressed: controller.stageSyncRepoMapKit,
                  child: const Text('Prepara kit + README'),
                ),
              ),
            ),
          ),
        if (state.stagedFiles.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Chip(
                      label: Text('Bozze pronte: ${state.stagedFiles.length}'),
                    ),
                    SizedBox(
                      width: 340,
                      child: TextField(
                        controller: _commitController,
                        decoration: const InputDecoration(
                          labelText: 'Messaggio commit unico',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: state.isPushingDrafts
                          ? null
                          : () => controller.pushAllStaged(
                                message: _commitController.text,
                              ),
                      icon: state.isPushingDrafts
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.cloud_upload_outlined),
                      label: Text('Push unico (${state.stagedFiles.length})'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (state.lastPushSummary != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Text(
              state.lastPushSummary!,
              style: TextStyle(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        if (state.error != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: ErrorBanner(
              error: state.error!,
              onRetry: state.isLoading ? null : () => controller.refreshRepo(),
              onDismiss: controller.clearError,
            ),
          ),
        const Divider(height: 1),
        Expanded(
          child: isWide
              ? Row(
                  children: [
                    SizedBox(
                      width: 360,
                      child: _TreeStagedAndCommitsPanel(
                        paths: allPaths,
                        stagedFiles: state.stagedFiles,
                        newFilePaths: state.newFilePaths,
                        commits: state.commits,
                        selectedPath: state.selectedFilePath,
                        descriptor: state.descriptor,
                        onSelectFile: controller.openFile,
                        onRemoveDraft: controller.removeDraft,
                      ),
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: _EditorArea(state: state, controller: controller),
                      ),
                    ),
                  ],
                )
              : DefaultTabController(
                  length: 2,
                  child: Column(
                    children: [
                      const TabBar(
                        tabs: [
                          Tab(text: 'Albero & Bozze'),
                          Tab(text: 'Editor File'),
                        ],
                      ),
                      Expanded(
                        child: TabBarView(
                          children: [
                            _TreeStagedAndCommitsPanel(
                              paths: allPaths,
                              stagedFiles: state.stagedFiles,
                              newFilePaths: state.newFilePaths,
                              commits: state.commits,
                              selectedPath: state.selectedFilePath,
                              descriptor: state.descriptor,
                              onSelectFile: controller.openFile,
                              onRemoveDraft: controller.removeDraft,
                            ),
                            Padding(
                              padding: const EdgeInsets.all(12),
                              child: _EditorArea(
                                state: state,
                                controller: controller,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

class _EditorArea extends StatelessWidget {
  final RepoExplorerState state;
  final RepoExplorerController controller;

  const _EditorArea({required this.state, required this.controller});

  @override
  Widget build(BuildContext context) {
    if (state.isLoadingFile) {
      return const Center(child: CircularProgressIndicator());
    }
    if (state.selectedFilePath == null) {
      return const Center(
        child: Text(
          'Seleziona un file o crea un nuovo file per aprirlo nell\'editor.',
        ),
      );
    }

    final path = state.selectedFilePath!;
    final isNew = state.newFilePaths.contains(path) || state.selectedIsNewFile;

    return RepoFileEditor(
      path: path,
      initialContent: state.stagedFiles[path] ?? state.selectedFileContent ?? '',
      isNewFile: isNew,
      onConfirmDraft: (content) {
        controller.confirmDraftFile(path, content, isNew: isNew);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Bozza confermata per $path')),
        );
      },
    );
  }
}

class _TreeStagedAndCommitsPanel extends StatelessWidget {
  final List<String> paths;
  final Map<String, String> stagedFiles;
  final Set<String> newFilePaths;
  final List<CommitInfo> commits;
  final String? selectedPath;
  final RepoDescriptor? descriptor;
  final ValueChanged<String> onSelectFile;
  final ValueChanged<String> onRemoveDraft;

  const _TreeStagedAndCommitsPanel({
    required this.paths,
    required this.stagedFiles,
    required this.newFilePaths,
    required this.commits,
    required this.selectedPath,
    required this.descriptor,
    required this.onSelectFile,
    required this.onRemoveDraft,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      children: [
        if (stagedFiles.isNotEmpty) ...[
          const ListTile(
            dense: true,
            title: Text(
              'BOZZE IN CODA (COMMIT UNICO)',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          for (final entry in stagedFiles.entries)
            ListTile(
              dense: true,
              selected: entry.key == selectedPath,
              leading: Icon(
                newFilePaths.contains(entry.key)
                    ? Icons.note_add_outlined
                    : Icons.edit_note,
                size: 18,
              ),
              title: Text(entry.key, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                newFilePaths.contains(entry.key) ? 'NEW' : 'MOD',
              ),
              trailing: IconButton(
                icon: const Icon(Icons.close, size: 16),
                tooltip: 'Rimuovi bozza',
                onPressed: () => onRemoveDraft(entry.key),
              ),
              onTap: () => onSelectFile(entry.key),
            ),
          const Divider(),
        ],
        const ListTile(
          dense: true,
          title: Text(
            'FILE NEL REPOSITORY',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
        for (final path in paths.take(250))
          ListTile(
            dense: true,
            selected: path == selectedPath,
            leading: const Icon(Icons.description_outlined, size: 18),
            title: Text(path, overflow: TextOverflow.ellipsis),
            subtitle: descriptor?.files[path] == null
                ? null
                : Text(
                    descriptor!.files[path]!.role,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
            onTap: () => onSelectFile(path),
          ),
        const Divider(),
        const ListTile(
          dense: true,
          title: Text(
            'ULTIMI COMMIT',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
        for (final c in commits.take(15))
          ListTile(
            dense: true,
            leading: const Icon(Icons.commit, size: 18),
            title:
                Text(c.firstLine, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text('${c.shortSha} • ${c.authorName}'),
          ),
      ],
    );
  }
}