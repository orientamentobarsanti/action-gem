import 'package:action_gem/app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:action_gem/core/errors/app_exception.dart';
import 'package:action_gem/core/errors/error_mapper.dart';
import 'package:action_gem/core/storage/secure_secrets_store.dart';
import 'package:action_gem/features/editor/presentation/editor_page.dart';
import 'package:action_gem/features/settings/presentation/settings_page.dart';
import 'package:action_gem/shared/widgets/error_banner.dart';

import '../data/descriptor_parser.dart';
import '../data/github_api_client.dart';
import '../data/sync_repo_map_bootstrap.dart';
import '../models/repo_models.dart';
import 'workflow_runner_sheet.dart';

final githubApiClientProvider = Provider<GithubApiClient>((ref) {
  return GithubApiClient();
});

enum DraftChangeKind {
  added,
  modified,
  deleted,
}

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
  final Set<String> deletedFilePaths;
  final Set<String> confirmedDraftPaths;
  final bool onlyDraftsFilter;
  final String searchQuery;
  final String? lastPushSummary;
  final String? branchBanner;
  final bool branchBannerIsError;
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
    this.deletedFilePaths = const {},
    this.confirmedDraftPaths = const {},
    this.onlyDraftsFilter = false,
    this.searchQuery = '',
    this.lastPushSummary,
    this.branchBanner,
    this.branchBannerIsError = false,
    this.error,
  });

  Map<String, String> get confirmedStagedFiles => <String, String>{
        for (final entry in stagedFiles.entries)
          if (confirmedDraftPaths.contains(entry.key)) entry.key: entry.value,
      };

  Set<String> get confirmedNewFilePaths =>
      newFilePaths.intersection(confirmedDraftPaths);

  Set<String> get confirmedDeletedFilePaths =>
      deletedFilePaths.intersection(confirmedDraftPaths);

  int get confirmedTotalCount =>
      confirmedStagedFiles.length + confirmedDeletedFilePaths.length;

  Set<String> get unconfirmedDraftPaths {
    final allDrafts = <String>{
      ...stagedFiles.keys,
      ...deletedFilePaths,
    };
    return allDrafts.difference(confirmedDraftPaths);
  }

  int get unconfirmedDraftCount => unconfirmedDraftPaths.length;

  DraftChangeKind? draftKindFor(String path) {
    if (deletedFilePaths.contains(path)) return DraftChangeKind.deleted;
    if (newFilePaths.contains(path)) return DraftChangeKind.added;
    if (stagedFiles.containsKey(path)) return DraftChangeKind.modified;
    return null;
  }

  bool isConfirmed(String path) => confirmedDraftPaths.contains(path);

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
    Set<String>? deletedFilePaths,
    Set<String>? confirmedDraftPaths,
    bool? onlyDraftsFilter,
    String? searchQuery,
    String? lastPushSummary,
    bool clearLastPushSummary = false,
    String? branchBanner,
    bool clearBranchBanner = false,
    bool? branchBannerIsError,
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
      deletedFilePaths: deletedFilePaths ?? this.deletedFilePaths,
      confirmedDraftPaths: confirmedDraftPaths ?? this.confirmedDraftPaths,
      onlyDraftsFilter: onlyDraftsFilter ?? this.onlyDraftsFilter,
      searchQuery: searchQuery ?? this.searchQuery,
      lastPushSummary: clearLastPushSummary
          ? null
          : (lastPushSummary ?? this.lastPushSummary),
      branchBanner:
          clearBranchBanner ? null : (branchBanner ?? this.branchBanner),
      branchBannerIsError: clearBranchBanner
          ? false
          : (branchBannerIsError ?? this.branchBannerIsError),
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

  void clearBranchBanner() {
    if (state.branchBanner == null) return;
    state = state.copyWith(clearBranchBanner: true);
  }

  void toggleOnlyDraftsFilter() {
    state = state.copyWith(onlyDraftsFilter: !state.onlyDraftsFilter);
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
    final settingsState = ref.read(settingsControllerProvider);
    if (settingsState.isLoading) return;

    final settings = settingsState.settings;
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

  Future<String> createAndPushBranch({required String newBranchName}) async {
    final settings = ref.read(settingsControllerProvider).settings;
    if (!settings.hasValidRepoTarget) {
      const ex = AppException(
        code: 'REPO_NOT_CONFIGURED',
        category: AppErrorCategory.validation,
        userMessage: 'Owner o repository GitHub non impostati.',
      );
      state = state.copyWith(error: ex);
      throw ex;
    }

    final trimmed = newBranchName.trim();
    if (trimmed.isEmpty) {
      const ex = AppException(
        code: 'INVALID_BRANCH_NAME',
        category: AppErrorCategory.validation,
        userMessage: 'Inserisci un nome valido per il nuovo branch.',
      );
      state = state.copyWith(error: ex);
      throw ex;
    }

    state = state.copyWith(
      isLoading: true,
      clearError: true,
      clearLastPushSummary: true,
    );

    try {
      final token = await _resolveToken();
      final created =
          await ref.read(githubApiClientProvider).createBranchFromRef(
                owner: settings.owner,
                repo: settings.repo,
                token: token,
                sourceBranch: state.selectedBranch,
                newBranch: trimmed,
              );

      final summary =
          'Branch "$created" creato e pushato da ${state.selectedBranch}.';
      state = state.copyWith(
        lastPushSummary: summary,
        branchBanner: summary,
        branchBannerIsError: false,
      );
      await refreshRepo(branchOverride: created);
      return summary;
    } catch (e, st) {
      final mapped = ErrorMapper.fromAny(
        e,
        context: 'RepoExplorerController.createAndPushBranch',
        stackTrace: st,
      );
      state = state.copyWith(
        isLoading: false,
        error: mapped,
        branchBanner: 'Errore creazione branch: ${mapped.userMessage}',
        branchBannerIsError: true,
      );
      rethrow;
    }
  }

  Future<String> deleteBranch({required String branchName}) async {
    final settings = ref.read(settingsControllerProvider).settings;
    if (!settings.hasValidRepoTarget) {
      const ex = AppException(
        code: 'REPO_NOT_CONFIGURED',
        category: AppErrorCategory.validation,
        userMessage: 'Owner o repository GitHub non impostati.',
      );
      state = state.copyWith(
        error: ex,
        branchBanner: ex.userMessage,
        branchBannerIsError: true,
      );
      throw ex;
    }

    final target = branchName.trim();
    if (target.isEmpty) {
      const ex = AppException(
        code: 'INVALID_BRANCH_NAME',
        category: AppErrorCategory.validation,
        userMessage: 'Nome branch da eliminare non valido.',
      );
      state = state.copyWith(
        error: ex,
        branchBanner: ex.userMessage,
        branchBannerIsError: true,
      );
      throw ex;
    }

    if (state.branches.length <= 1) {
      const ex = AppException(
        code: 'CANNOT_DELETE_LAST_BRANCH',
        category: AppErrorCategory.validation,
        userMessage: 'Impossibile eliminare l\'unico branch del repository.',
      );
      state = state.copyWith(
        error: ex,
        branchBanner: ex.userMessage,
        branchBannerIsError: true,
      );
      throw ex;
    }

    state = state.copyWith(
      isLoading: true,
      clearError: true,
      clearLastPushSummary: true,
    );

    try {
      final token = await _resolveToken();
      await ref.read(githubApiClientProvider).deleteBranch(
            owner: settings.owner,
            repo: settings.repo,
            token: token,
            branch: target,
          );

      final remaining = state.branches.where((b) => b.name != target).toList();
      final fallbackBranch = state.selectedBranch == target
          ? (remaining.any((b) => b.name == settings.branch)
              ? settings.branch
              : remaining.first.name)
          : state.selectedBranch;

      final summary = 'Branch "$target" eliminato con successo.';
      state = state.copyWith(
        lastPushSummary: summary,
        branchBanner: summary,
        branchBannerIsError: false,
      );
      await refreshRepo(branchOverride: fallbackBranch);
      return summary;
    } catch (e, st) {
      final mapped = ErrorMapper.fromAny(
        e,
        context: 'RepoExplorerController.deleteBranch',
        stackTrace: st,
      );
      state = state.copyWith(
        isLoading: false,
        error: mapped,
        branchBanner: 'Errore eliminazione branch "$target": ${mapped.userMessage}',
        branchBannerIsError: true,
      );
      rethrow;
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

    if (state.deletedFilePaths.contains(normalized)) {
      state = state.copyWith(
        isLoadingFile: false,
        selectedFilePath: normalized,
        selectedFileContent: '',
        selectedIsNewFile: false,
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

  Future<void> openFileInEditor(String path) async {
    final editorController = ref.read(editorControllerProvider.notifier);
    editorController.startLoading(source: EditorSource.repoFile, path: path);
    ref.read(selectedTabProvider.notifier).set(AppTabIndex.editor);

    await openFile(path);
    final resolvedPath = state.selectedFilePath ?? path;
    if (state.error != null) {
      editorController.setError(state.error!);
      return;
    }

    editorController.openRepoFile(
      path: resolvedPath,
      content:
          state.stagedFiles[resolvedPath] ?? state.selectedFileContent ?? '',
      isNewFile: state.draftKindFor(resolvedPath) == DraftChangeKind.added ||
          state.selectedIsNewFile,
    );
  }

  void createDraftFile(String rawPath, {String initialContent = ''}) {
    final path = _normalizePath(rawPath);
    if (path.isEmpty) return;

    final nextStaged = <String, String>{
      ...state.stagedFiles,
      path: state.stagedFiles[path] ?? initialContent,
    };
    final nextNew = <String>{...state.newFilePaths, path};
    final nextDeleted = <String>{...state.deletedFilePaths}..remove(path);
    final nextConfirmed = <String>{...state.confirmedDraftPaths}..remove(path);

    state = state.copyWith(
      selectedFilePath: path,
      selectedFileContent: nextStaged[path],
      selectedIsNewFile: true,
      stagedFiles: nextStaged,
      newFilePaths: nextNew,
      deletedFilePaths: nextDeleted,
      confirmedDraftPaths: nextConfirmed,
      clearError: true,
    );
  }

  void confirmDraftFile(String path, String content, {bool isNew = false}) {
    final normalized = _normalizePath(path);
    if (normalized.isEmpty) return;

    final existsInRepo = state.tree.any((e) => e.isFile && e.path == normalized);
    final nextStaged = <String, String>{
      ...state.stagedFiles,
      normalized: content,
    };
    final nextNew = <String>{...state.newFilePaths};
    if (isNew || !existsInRepo) {
      nextNew.add(normalized);
    } else {
      nextNew.remove(normalized);
    }

    final nextDeleted = <String>{...state.deletedFilePaths}..remove(normalized);
    final nextConfirmed = <String>{...state.confirmedDraftPaths, normalized};

    state = state.copyWith(
      selectedFilePath: normalized,
      selectedFileContent: content,
      stagedFiles: nextStaged,
      newFilePaths: nextNew,
      deletedFilePaths: nextDeleted,
      confirmedDraftPaths: nextConfirmed,
      clearError: true,
    );
  }

  void markFileForDeletion(String path) {
    final normalized = _normalizePath(path);
    if (normalized.isEmpty) return;

    final nextStaged = <String, String>{...state.stagedFiles}
      ..remove(normalized);
    final nextNew = <String>{...state.newFilePaths}..remove(normalized);
    final nextDeleted = <String>{...state.deletedFilePaths, normalized};
    final nextConfirmed = <String>{...state.confirmedDraftPaths, normalized};

    state = state.copyWith(
      stagedFiles: nextStaged,
      newFilePaths: nextNew,
      deletedFilePaths: nextDeleted,
      confirmedDraftPaths: nextConfirmed,
      clearError: true,
    );
  }

  void removeDraft(String path) {
    final normalized = _normalizePath(path);
    final nextStaged = <String, String>{...state.stagedFiles}
      ..remove(normalized);
    final nextNew = <String>{...state.newFilePaths}..remove(normalized);
    final nextDeleted = <String>{...state.deletedFilePaths}
      ..remove(normalized);
    final nextConfirmed = <String>{...state.confirmedDraftPaths}
      ..remove(normalized);

    state = state.copyWith(
      stagedFiles: nextStaged,
      newFilePaths: nextNew,
      deletedFilePaths: nextDeleted,
      confirmedDraftPaths: nextConfirmed,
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
      final nextConfirmed = <String>{
        ...state.confirmedDraftPaths,
        ...templateFiles.keys,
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
      nextConfirmed.add('README.md');

      state = state.copyWith(
        stagedFiles: nextStaged,
        newFilePaths: nextNew,
        confirmedDraftPaths: nextConfirmed,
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

  Future<void> pushAllConfirmed({required String message}) async {
    final trimmedMessage = message.trim();
    final filesToPush = state.confirmedStagedFiles;
    final deletedToPush = state.confirmedDeletedFilePaths;

    if (filesToPush.isEmpty && deletedToPush.isEmpty) {
      state = state.copyWith(
        error: const AppException(
          code: 'NO_CONFIRMED_DRAFTS',
          category: AppErrorCategory.validation,
          userMessage:
              'Nessun file confermato da inviare. Premi "Conferma" sulle bozze prima del push unico.',
        ),
      );
      return;
    }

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

    if (deletedToPush.isNotEmpty && filesToPush.isEmpty) {
      state = state.copyWith(
        error: const AppException(
          code: 'DELETE_NOT_SUPPORTED_YET',
          category: AppErrorCategory.validation,
          userMessage:
              'Le eliminazioni confermate (DEL) non sono ancora supportate da pushAtomicChanges.',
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
                fileContentsByPath: filesToPush,
              );

      final pushedKeys = filesToPush.keys.toSet();
      final remainingStaged = <String, String>{
        for (final entry in state.stagedFiles.entries)
          if (!pushedKeys.contains(entry.key)) entry.key: entry.value,
      };
      final remainingNew = state.newFilePaths.difference(pushedKeys);
      final remainingDeleted = state.deletedFilePaths.difference(deletedToPush);
      final remainingConfirmed = state.confirmedDraftPaths
          .difference(pushedKeys)
          .difference(deletedToPush);

      state = state.copyWith(
        isPushingDrafts: false,
        stagedFiles: remainingStaged,
        newFilePaths: remainingNew,
        deletedFilePaths: remainingDeleted,
        confirmedDraftPaths: remainingConfirmed,
        lastPushSummary:
            'Commit unico ${result.commitSha.substring(0, 7)} su ${result.branch} (${result.filesCount} file)',
      );

      await refreshRepo(branchOverride: result.branch);
    } catch (e, st) {
      state = state.copyWith(
        isPushingDrafts: false,
        error: ErrorMapper.fromAny(
          e,
          context: 'RepoExplorerController.pushAllConfirmed',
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

  Future<List<WorkflowRunInfo>> listWorkflowRuns({String? branch}) async {
    final settings = ref.read(settingsControllerProvider).settings;
    final token = await _resolveToken();
    return ref.read(githubApiClientProvider).listWorkflowRuns(
          owner: settings.owner,
          repo: settings.repo,
          token: token,
          branch: branch,
          perPage: 10,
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

Color _draftColor(BuildContext context, DraftChangeKind kind) {
  final scheme = Theme.of(context).colorScheme;
  switch (kind) {
    case DraftChangeKind.added:
      return const Color(0xFF1B7F4B);
    case DraftChangeKind.modified:
      return const Color(0xFFB26A00);
    case DraftChangeKind.deleted:
      return scheme.error;
  }
}

String _draftLabel(DraftChangeKind kind) {
  switch (kind) {
    case DraftChangeKind.added:
      return 'NEW';
    case DraftChangeKind.modified:
      return 'MOD';
    case DraftChangeKind.deleted:
      return 'DEL';
  }
}

class RepoExplorerView extends ConsumerStatefulWidget {
  const RepoExplorerView({super.key});

  @override
  ConsumerState<RepoExplorerView> createState() => _RepoExplorerViewState();
}

class _RepoExplorerViewState extends ConsumerState<RepoExplorerView> {
  final _commitController =
      TextEditingController(text: 'chore: aggiorna file e sync repo map');
  String? _lastLoadedRepoKey;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _maybeRefreshFromSettings(ref.read(settingsControllerProvider));
    });
  }

  void _maybeRefreshFromSettings(SettingsState settingsState) {
    if (settingsState.isLoading) return;
    final s = settingsState.settings;
    if (!s.hasValidRepoTarget) return;
    final key = '${s.owner}/${s.repo}@${s.branch}';
    final repoState = ref.read(repoExplorerControllerProvider);
    if (_lastLoadedRepoKey != key && !repoState.isLoading) {
      _lastLoadedRepoKey = key;
      ref.read(repoExplorerControllerProvider.notifier).refreshRepo();
    }
  }

  @override
  void dispose() {
    _commitController.dispose();
    super.dispose();
  }

  Future<void> _promptNewBranch(String sourceBranch) async {
    final controller = TextEditingController();
    final branchName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nuovo branch'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            labelText: 'Nome branch (da $sourceBranch)',
            hintText: 'feat/nuova-funzione',
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: const Text('Crea e pusha'),
          ),
        ],
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      controller.dispose();
    });
    if (!mounted || branchName == null || branchName.trim().isEmpty) return;

    try {
      await ref
          .read(repoExplorerControllerProvider.notifier)
          .createAndPushBranch(newBranchName: branchName);
    } catch (_) {
      // L'esito dettagliato viene mostrato nel banner persistente del tab Repo.
    }
  }

  Future<void> _confirmDeleteBranch(String branchName) async {
    final target = branchName.trim();
    if (target.isEmpty) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Elimina branch'),
        content: Text(
          'Vuoi davvero eliminare definitivamente il branch "$target" dal repository remoto?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('OK, elimina'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;

    try {
      await ref
          .read(repoExplorerControllerProvider.notifier)
          .deleteBranch(branchName: target);
    } catch (_) {
      // L'errore dettagliato viene mostrato nel banner persistente del tab Repo.
    }
  }

  Future<void> _openFileInDedicatedEditor(String path) {
    return ref
        .read(repoExplorerControllerProvider.notifier)
        .openFileInEditor(path);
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      controller.dispose();
    });
    if (!mounted || path == null || path.trim().isEmpty) return;
    final controller2 = ref.read(repoExplorerControllerProvider.notifier);
    controller2.createDraftFile(path);
    final updated = ref.read(repoExplorerControllerProvider);
    final createdPath = updated.selectedFilePath ?? path.trim();
    ref.read(editorControllerProvider.notifier).openRepoFile(
          path: createdPath,
          content: updated.stagedFiles[createdPath] ?? '',
          isNewFile: true,
        );
    ref.read(selectedTabProvider.notifier).set(AppTabIndex.editor);
  }

  void _openWorkflowSheet(RepoExplorerState state) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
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
        onLoadRuns: ({branch}) => ref
            .read(repoExplorerControllerProvider.notifier)
            .listWorkflowRuns(branch: branch),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<SettingsState>(settingsControllerProvider, (prev, next) {
      _maybeRefreshFromSettings(next);
    });

    final state = ref.watch(repoExplorerControllerProvider);
    final controller = ref.read(repoExplorerControllerProvider.notifier);
    final missingBootstrap = SyncRepoMapBootstrap.missingPaths(state.tree);

    final dropdownValue =
        state.branches.any((b) => b.name == state.selectedBranch)
            ? state.selectedBranch
            : null;

    final repoPaths = state.tree
        .where((e) => e.isFile)
        .map((e) => e.path)
        .where((p) {
      if (state.onlyDraftsFilter && !state.isConfirmed(p)) {
        return false;
      }
      if (state.searchQuery.trim().isEmpty) return true;
      return p.toLowerCase().contains(state.searchQuery.toLowerCase());
    }).toList()
      ..sort();

    final confirmedCount = state.confirmedTotalCount;
    final confirmedNewCount = state.confirmedNewFilePaths.length;
    final confirmedModCount =
        (state.confirmedStagedFiles.length - confirmedNewCount).clamp(0, 9999);
    final confirmedDelCount = state.confirmedDeletedFilePaths.length;

    return SafeArea(
      child: Column(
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
                        .map((b) => DropdownMenuItem(
                            value: b.name, child: Text(b.name)))
                        .toList(),
                    onChanged: (branch) {
                      if (branch != null) {
                        controller.refreshRepo(branchOverride: branch);
                      }
                    },
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: state.isLoading
                      ? null
                      : () => _promptNewBranch(state.selectedBranch),
                  icon: const Icon(Icons.call_split),
                  label: const Text('Nuovo branch'),
                ),
                IconButton(
                  tooltip: 'Elimina branch "${state.selectedBranch}"',
                  onPressed: (state.isLoading || state.branches.length <= 1)
                      ? null
                      : () => _confirmDeleteBranch(state.selectedBranch),
                  icon: Icon(
                    Icons.delete_outline,
                    color: (state.isLoading || state.branches.length <= 1)
                        ? null
                        : Theme.of(context).colorScheme.error,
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
                FilterChip(
                  selected: state.onlyDraftsFilter,
                  onSelected: (_) => controller.toggleOnlyDraftsFilter(),
                  label: Text('Solo confermati ($confirmedCount)'),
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
          if (confirmedCount > 0 || state.unconfirmedDraftCount > 0)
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
                        backgroundColor:
                            Theme.of(context).colorScheme.primaryContainer,
                        label: Text(
                          'Confermati: $confirmedCount '
                          '(+$confirmedNewCount NEW · '
                          '~$confirmedModCount MOD · '
                          '-$confirmedDelCount DEL)',
                        ),
                      ),
                      if (state.unconfirmedDraftCount > 0)
                        Chip(
                          backgroundColor: Theme.of(context)
                              .colorScheme
                              .surfaceContainerHigh,
                          label: Text(
                            'Bozze non confermate: ${state.unconfirmedDraftCount}',
                          ),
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
                        onPressed:
                            (state.isPushingDrafts || confirmedCount == 0)
                                ? null
                                : () => controller.pushAllConfirmed(
                                      message: _commitController.text,
                                    ),
                        icon: state.isPushingDrafts
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.cloud_upload_outlined),
                        label: Text('Push unico ($confirmedCount)'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (state.branchBanner != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Material(
                color: state.branchBannerIsError
                    ? Theme.of(context).colorScheme.errorContainer
                    : Theme.of(context).colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(10),
                child: ListTile(
                  dense: true,
                  leading: Icon(
                    state.branchBannerIsError
                        ? Icons.error_outline
                        : Icons.check_circle_outline,
                    color: state.branchBannerIsError
                        ? Theme.of(context).colorScheme.onErrorContainer
                        : Theme.of(context).colorScheme.onPrimaryContainer,
                  ),
                  title: Text(
                    state.branchBanner!,
                    style: TextStyle(
                      color: state.branchBannerIsError
                          ? Theme.of(context).colorScheme.onErrorContainer
                          : Theme.of(context).colorScheme.onPrimaryContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  trailing: IconButton(
                    tooltip: 'Chiudi messaggio',
                    onPressed: controller.clearBranchBanner,
                    icon: const Icon(Icons.close, size: 18),
                  ),
                ),
              ),
            ),
          if (state.lastPushSummary != null && state.branchBanner == null)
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
                onRetry:
                    state.isLoading ? null : () => controller.refreshRepo(),
                onDismiss: controller.clearError,
              ),
            ),
          const Divider(height: 1),
          Expanded(
            child: _TreeStagedAndCommitsPanel(
              state: state,
              repoPaths: repoPaths,
              onSelectFile: _openFileInDedicatedEditor,
              onRemoveDraft: controller.removeDraft,
              onMarkDelete: controller.markFileForDeletion,
            ),
          ),
        ],
      ),
    );
  }
}

class _FolderNode {
  final String name;
  final String fullPath;
  final Map<String, _FolderNode> folders = {};
  final List<String> files = [];

  _FolderNode({required this.name, required this.fullPath});

  int get totalFilesCount {
    var count = files.length;
    for (final child in folders.values) {
      count += child.totalFilesCount;
    }
    return count;
  }
}

_FolderNode _buildFolderTree(List<String> paths) {
  final root = _FolderNode(name: '', fullPath: '');
  for (final rawPath in paths) {
    final parts = rawPath.split('/').where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) continue;

    var current = root;
    var prefix = '';
    for (var i = 0; i < parts.length - 1; i++) {
      final segment = parts[i];
      prefix = prefix.isEmpty ? segment : '$prefix/$segment';
      current = current.folders.putIfAbsent(
        prefix,
        () => _FolderNode(name: segment, fullPath: prefix),
      );
    }
    current.files.add(rawPath);
  }
  return root;
}

class _TreeStagedAndCommitsPanel extends StatefulWidget {
  final RepoExplorerState state;
  final List<String> repoPaths;
  final ValueChanged<String> onSelectFile;
  final ValueChanged<String> onRemoveDraft;
  final ValueChanged<String> onMarkDelete;

  const _TreeStagedAndCommitsPanel({
    required this.state,
    required this.repoPaths,
    required this.onSelectFile,
    required this.onRemoveDraft,
    required this.onMarkDelete,
  });

  @override
  State<_TreeStagedAndCommitsPanel> createState() =>
      _TreeStagedAndCommitsPanelState();
}

class _TreeStagedAndCommitsPanelState
    extends State<_TreeStagedAndCommitsPanel> {
  final Set<String> _expandedFolders = <String>{};

  void _toggleFolder(String folderPath) {
    setState(() {
      if (_expandedFolders.contains(folderPath)) {
        _expandedFolders.remove(folderPath);
      } else {
        _expandedFolders.add(folderPath);
      }
    });
  }

  List<Widget> _buildFolderWidgets(
    BuildContext context,
    _FolderNode node, {
    required int depth,
    required bool expandAllForSearch,
  }) {
    final widgets = <Widget>[];
    final sortedFolders = node.folders.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final sortedFiles = [...node.files]
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

    for (final folder in sortedFolders) {
      final isExpanded =
          expandAllForSearch || _expandedFolders.contains(folder.fullPath);
      final hasSelectedDescendant = widget.state.selectedFilePath != null &&
          widget.state.selectedFilePath!.startsWith('${folder.fullPath}/');

      widgets.add(
        Padding(
          padding: EdgeInsets.only(left: depth * 12.0),
          child: Material(
            color: hasSelectedDescendant
                ? Theme.of(context)
                    .colorScheme
                    .surfaceContainerHighest
                    .withValues(alpha: 0.45)
                : Colors.transparent,
            child: InkWell(
              onTap: () => _toggleFolder(folder.fullPath),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  children: [
                    Icon(
                      isExpanded
                          ? Icons.keyboard_arrow_down
                          : Icons.keyboard_arrow_right,
                      size: 18,
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      isExpanded
                          ? Icons.folder_open_outlined
                          : Icons.folder_outlined,
                      size: 18,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        folder.name,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${folder.totalFilesCount}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      if (isExpanded) {
        widgets.addAll(
          _buildFolderWidgets(
            context,
            folder,
            depth: depth + 1,
            expandAllForSearch: expandAllForSearch,
          ),
        );
      }
    }

    for (final path in sortedFiles) {
      final fileName = path.split('/').last;
      final kind = widget.state.isConfirmed(path)
          ? widget.state.draftKindFor(path)
          : null;
      final color = kind == null ? null : _draftColor(context, kind);

      widgets.add(
        Padding(
          padding: EdgeInsets.only(left: depth * 12.0),
          child: ListTile(
            dense: true,
            selected: path == widget.state.selectedFilePath,
            leading: Icon(
              Icons.description_outlined,
              size: 18,
              color: color,
            ),
            title: Text(
              fileName,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                decoration: kind == DraftChangeKind.deleted
                    ? TextDecoration.lineThrough
                    : null,
              ),
            ),
            subtitle: kind != null
                ? Text(
                    '${_draftLabel(kind)} · Confermato',
                    style: TextStyle(color: color),
                  )
                : (widget.state.descriptor?.files[path] == null
                    ? null
                    : Text(
                        widget.state.descriptor!.files[path]!.role,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      )),
            trailing: kind != DraftChangeKind.deleted
                ? IconButton(
                    icon: const Icon(Icons.delete_outline, size: 16),
                    tooltip: 'Segna per eliminazione (DEL)',
                    onPressed: () => widget.onMarkDelete(path),
                  )
                : null,
            onTap: () => widget.onSelectFile(path),
          ),
        ),
      );
    }

    return widgets;
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final confirmedEntries = <String, DraftChangeKind>{
      for (final p in state.confirmedStagedFiles.keys)
        p: state.confirmedNewFilePaths.contains(p)
            ? DraftChangeKind.added
            : DraftChangeKind.modified,
      for (final p in state.confirmedDeletedFilePaths) p: DraftChangeKind.deleted,
    };

    final unconfirmedEntries = <String, DraftChangeKind>{
      for (final p in state.unconfirmedDraftPaths)
        p: state.draftKindFor(p) ?? DraftChangeKind.modified,
    };

    final limitedRepoPaths = widget.repoPaths.take(400).toList();
    final rootFolder = _buildFolderTree(limitedRepoPaths);
    final expandAllForSearch = state.searchQuery.trim().isNotEmpty;

    return ListView(
      children: [
        if (confirmedEntries.isNotEmpty) ...[
          const ListTile(
            dense: true,
            title: Text(
              'CONFERMATI (DA COMMITTARE)',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          for (final entry in confirmedEntries.entries)
            Builder(
              builder: (context) {
                final color = _draftColor(context, entry.value);
                return Container(
                  margin:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    border: Border(left: BorderSide(color: color, width: 4)),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Material(
                    color: color.withValues(alpha: 0.08),
                    clipBehavior: Clip.antiAlias,
                    borderRadius: const BorderRadius.horizontal(
                      right: Radius.circular(6),
                    ),
                    child: ListTile(
                      dense: true,
                      selected: entry.key == state.selectedFilePath,
                      leading: Icon(
                        entry.value == DraftChangeKind.added
                            ? Icons.add_circle_outline
                            : entry.value == DraftChangeKind.deleted
                                ? Icons.remove_circle_outline
                                : Icons.edit_outlined,
                        color: color,
                        size: 18,
                      ),
                      title: Text(
                        entry.key,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          decoration: entry.value == DraftChangeKind.deleted
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                      subtitle: Text(
                        '${_draftLabel(entry.value)} • Confermato',
                        style: TextStyle(
                          color: color,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.close, size: 16),
                        tooltip: 'Rimuovi dalla lista commit',
                        onPressed: () => widget.onRemoveDraft(entry.key),
                      ),
                      onTap: () => widget.onSelectFile(entry.key),
                    ),
                  ),
                );
              },
            ),
          const Divider(),
        ],
        if (unconfirmedEntries.isNotEmpty) ...[
          const ListTile(
            dense: true,
            title: Text(
              'BOZZE NON CONFERMATE (ESCLUSE DAL PUSH)',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          for (final entry in unconfirmedEntries.entries)
            Builder(
              builder: (context) {
                final color = _draftColor(context, entry.value);
                return ListTile(
                  dense: true,
                  selected: entry.key == state.selectedFilePath,
                  leading: Icon(
                    Icons.pending_actions_outlined,
                    color: color,
                    size: 18,
                  ),
                  title: Text(entry.key, overflow: TextOverflow.ellipsis),
                  subtitle: Text(
                    '${_draftLabel(entry.value)} • Premi Conferma nell\'editor',
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.close, size: 16),
                    tooltip: 'Scarta bozza',
                    onPressed: () => widget.onRemoveDraft(entry.key),
                  ),
                  onTap: () => widget.onSelectFile(entry.key),
                );
              },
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
        ..._buildFolderWidgets(
          context,
          rootFolder,
          depth: 0,
          expandAllForSearch: expandAllForSearch,
        ),
        const Divider(),
        const ListTile(
          dense: true,
          title: Text(
            'ULTIMI COMMIT',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
        for (final c in state.commits.take(15))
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
