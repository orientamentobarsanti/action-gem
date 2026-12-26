import 'package:action_gem/app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:action_gem/core/errors/app_exception.dart';
import 'package:action_gem/core/errors/error_mapper.dart';
import 'package:action_gem/core/storage/secure_secrets_store.dart';
import 'package:action_gem/features/settings/presentation/settings_page.dart';

import '../data/descriptor_parser.dart';
import '../data/github_api_client.dart';
import '../models/repo_models.dart';
import 'workflow_runner_sheet.dart';

final githubApiClientProvider = Provider<GithubApiClient>((ref) {
  return GithubApiClient();
});

class RepoExplorerState {
  final bool isLoading;
  final bool isLoadingFile;
  final String selectedBranch;
  final List<BranchInfo> branches;
  final List<CommitInfo> commits;
  final List<TreeEntry> tree;
  final List<WorkflowFile> workflows;
  final RepoDescriptor? descriptor;
  final String? selectedFilePath;
  final String? selectedFileContent;
  final String searchQuery;
  final AppException? error;

  const RepoExplorerState({
    this.isLoading = false,
    this.isLoadingFile = false,
    this.selectedBranch = 'main',
    this.branches = const [],
    this.commits = const [],
    this.tree = const [],
    this.workflows = const [],
    this.descriptor,
    this.selectedFilePath,
    this.selectedFileContent,
    this.searchQuery = '',
    this.error,
  });

  RepoExplorerState copyWith({
    bool? isLoading,
    bool? isLoadingFile,
    String? selectedBranch,
    List<BranchInfo>? branches,
    List<CommitInfo>? commits,
    List<TreeEntry>? tree,
    List<WorkflowFile>? workflows,
    RepoDescriptor? descriptor,
    String? selectedFilePath,
    String? selectedFileContent,
    String? searchQuery,
    AppException? error,
    bool clearError = false,
  }) {
    return RepoExplorerState(
      isLoading: isLoading ?? this.isLoading,
      isLoadingFile: isLoadingFile ?? this.isLoadingFile,
      selectedBranch: selectedBranch ?? this.selectedBranch,
      branches: branches ?? this.branches,
      commits: commits ?? this.commits,
      tree: tree ?? this.tree,
      workflows: workflows ?? this.workflows,
      descriptor: descriptor ?? this.descriptor,
      selectedFilePath: selectedFilePath ?? this.selectedFilePath,
      selectedFileContent: selectedFileContent ?? this.selectedFileContent,
      searchQuery: searchQuery ?? this.searchQuery,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class RepoExplorerController extends StateNotifier<RepoExplorerState> {
  final Ref _ref;

  RepoExplorerController(this._ref) : super(const RepoExplorerState());

  Future<void> refreshRepo({String? branchOverride}) async {
    final settingsState = _ref.read(settingsControllerProvider);
    final settings = settingsState.settings;
    if (!settings.hasValidRepoTarget) {
      state = state.copyWith(
        error: const AppException(
          category: AppErrorCategory.validation,
          code: 'REPO_NOT_CONFIGURED',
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
      final secrets = _ref.read(settingsControllerProvider).secrets;
      final token = secrets.githubPat.isNotEmpty
          ? secrets.githubPat
          : (await _ref
                  .read(secureSecretsStoreProvider)
                  .read(SecretKey.githubPat)) ??
              '';

      final api = _ref.read(githubApiClientProvider);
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
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: ErrorMapper.fromAny(e,
            context: 'RepoExplorerController.refreshRepo'),
      );
    }
  }

  Future<void> openFile(String path) async {
    final settings = _ref.read(settingsControllerProvider).settings;
    final token = _ref.read(settingsControllerProvider).secrets.githubPat;
    if (!settings.hasValidRepoTarget) return;

    state = state.copyWith(
      isLoadingFile: true,
      selectedFilePath: path,
      clearError: true,
    );
    try {
      final content = await _ref.read(githubApiClientProvider).getFileContent(
            token: token,
            owner: settings.owner,
            repo: settings.repo,
            path: path,
            ref: state.selectedBranch,
          );
      state = state.copyWith(
        isLoadingFile: false,
        selectedFileContent: content,
      );
    } catch (e) {
      state = state.copyWith(
        isLoadingFile: false,
        error: ErrorMapper.fromAny(e, context: 'openFile'),
      );
    }
  }

  Future<void> dispatchWorkflow({
    required String workflowPathOrId,
    required String branch,
    required Map<String, String> inputs,
  }) async {
    final settings = _ref.read(settingsControllerProvider).settings;
    final token = _ref.read(settingsControllerProvider).secrets.githubPat;
    await _ref.read(githubApiClientProvider).dispatchWorkflow(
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
    StateNotifierProvider<RepoExplorerController, RepoExplorerState>((ref) {
  return RepoExplorerController(ref);
});

class RepoExplorerView extends ConsumerStatefulWidget {
  const RepoExplorerView({super.key});

  @override
  ConsumerState<RepoExplorerView> createState() => _RepoExplorerViewState();
}

class _RepoExplorerViewState extends ConsumerState<RepoExplorerView> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(repoExplorerControllerProvider.notifier).refreshRepo();
    });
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
    final theme = Theme.of(context);
    final isWide = MediaQuery.sizeOf(context).width >= 1000;

    final dropdownValue =
        state.branches.any((b) => b.name == state.selectedBranch)
            ? state.selectedBranch
            : null;

    final filteredFiles = state.tree.where((entry) {
      if (!entry.isFile) return false;
      if (state.searchQuery.trim().isEmpty) return true;
      return entry.path.toLowerCase().contains(state.searchQuery.toLowerCase());
    }).toList();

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
                  initialValue: dropdownValue,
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
                width: 260,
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
              if (state.descriptor != null)
                Chip(
                  avatar: const Icon(Icons.schema_outlined, size: 18),
                  label: Text(
                      'Descrittore: ${state.descriptor!.files.length} file'),
                ),
            ],
          ),
        ),
        if (state.error != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Material(
              color: theme.colorScheme.errorContainer,
              borderRadius: BorderRadius.circular(10),
              child: ListTile(
                leading: Icon(Icons.error_outline,
                    color: theme.colorScheme.onErrorContainer),
                title: Text(state.error!.code),
                subtitle: Text(state.error!.userMessage),
              ),
            ),
          ),
        const Divider(height: 1),
        Expanded(
          child: isWide
              ? Row(
                  children: [
                    SizedBox(
                      width: 360,
                      child: _TreeAndCommitsPanel(
                        files: filteredFiles,
                        commits: state.commits,
                        selectedPath: state.selectedFilePath,
                        descriptor: state.descriptor,
                        onSelectFile: controller.openFile,
                      ),
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(
                      child: _FilePreviewPanel(
                        path: state.selectedFilePath,
                        content: state.selectedFileContent,
                        isLoading: state.isLoadingFile,
                        descriptorMapping: state.selectedFilePath == null
                            ? null
                            : state.descriptor?.files[state.selectedFilePath],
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
                          Tab(text: 'Albero & Commit'),
                          Tab(text: 'Anteprima File'),
                        ],
                      ),
                      Expanded(
                        child: TabBarView(
                          children: [
                            _TreeAndCommitsPanel(
                              files: filteredFiles,
                              commits: state.commits,
                              selectedPath: state.selectedFilePath,
                              descriptor: state.descriptor,
                              onSelectFile: controller.openFile,
                            ),
                            _FilePreviewPanel(
                              path: state.selectedFilePath,
                              content: state.selectedFileContent,
                              isLoading: state.isLoadingFile,
                              descriptorMapping: state.selectedFilePath == null
                                  ? null
                                  : state.descriptor
                                      ?.files[state.selectedFilePath],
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

class _TreeAndCommitsPanel extends StatelessWidget {
  final List<TreeEntry> files;
  final List<CommitInfo> commits;
  final String? selectedPath;
  final RepoDescriptor? descriptor;
  final ValueChanged<String> onSelectFile;

  const _TreeAndCommitsPanel({
    required this.files,
    required this.commits,
    required this.selectedPath,
    required this.descriptor,
    required this.onSelectFile,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      children: [
        const ListTile(
          dense: true,
          title: Text('FILE NEL REPOSITORY',
              style: TextStyle(fontWeight: FontWeight.bold)),
        ),
        for (final entry in files.take(250))
          ListTile(
            dense: true,
            selected: entry.path == selectedPath,
            leading: const Icon(Icons.description_outlined, size: 18),
            title: Text(entry.path, overflow: TextOverflow.ellipsis),
            subtitle: descriptor?.files[entry.path] == null
                ? null
                : Text(
                    descriptor!.files[entry.path]!.role,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
            onTap: () => onSelectFile(entry.path),
          ),
        const Divider(),
        const ListTile(
          dense: true,
          title: Text('ULTIMI COMMIT',
              style: TextStyle(fontWeight: FontWeight.bold)),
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

class _FilePreviewPanel extends StatelessWidget {
  final String? path;
  final String? content;
  final bool isLoading;
  final DescriptorFileMapping? descriptorMapping;

  const _FilePreviewPanel({
    required this.path,
    required this.content,
    required this.isLoading,
    required this.descriptorMapping,
  });

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (path == null) {
      return const Center(child: Text('Seleziona un file per visualizzarlo.'));
    }

    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(path!, style: Theme.of(context).textTheme.titleMedium),
          if (descriptorMapping != null) ...[
            const SizedBox(height: 6),
            Text(
              'Ruolo: ${descriptorMapping!.role}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          const Divider(),
          Expanded(
            child: SingleChildScrollView(
              child: SelectableText(
                content ?? '',
                style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
              ),
            ),
          ),
        ],
      ),
    );
  }
}