import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:action_gem/core/errors/app_exception.dart';
import 'package:action_gem/core/errors/error_mapper.dart';
import 'package:action_gem/features/ai_orchestrator/models/ai_fix_plan.dart';
import 'package:action_gem/features/fix_chat/presentation/fix_chat_panel.dart';
import 'package:action_gem/features/github_repo/data/github_api_client.dart';
import 'package:action_gem/features/github_repo/presentation/repo_explorer_view.dart';
import 'package:action_gem/features/settings/presentation/settings_page.dart';
import 'package:action_gem/shared/widgets/error_banner.dart';
import 'package:action_gem/shared/widgets/repo_file_editor.dart';

import '../models/pending_change.dart';

class CommitReviewState {
  final String commitMessage;
  final String summary;
  final String modelUsed;
  final List<PendingChange> changes;
  final Set<String> confirmedPaths;
  final int activePreviewIndex;
  final bool isPushing;
  final CommitPushResult? lastPushResult;
  final AppException? error;

  const CommitReviewState({
    this.commitMessage = '',
    this.summary = '',
    this.modelUsed = '',
    this.changes = const [],
    this.confirmedPaths = const {},
    this.activePreviewIndex = 0,
    this.isPushing = false,
    this.lastPushResult,
    this.error,
  });

  bool isConfirmed(String path) => confirmedPaths.contains(path);

  List<PendingChange> get readyToPushChanges => changes
      .where((c) => c.selected && confirmedPaths.contains(c.path))
      .toList();

  int get selectedCount => changes.where((c) => c.selected).length;

  int get readyToPushCount => readyToPushChanges.length;

  PendingChange? get activeChange {
    if (changes.isEmpty) return null;
    final idx = activePreviewIndex.clamp(0, changes.length - 1);
    return changes[idx];
  }

  CommitReviewState copyWith({
    String? commitMessage,
    String? summary,
    String? modelUsed,
    List<PendingChange>? changes,
    Set<String>? confirmedPaths,
    int? activePreviewIndex,
    bool? isPushing,
    CommitPushResult? lastPushResult,
    bool clearLastPush = false,
    AppException? error,
    bool clearError = false,
  }) {
    return CommitReviewState(
      commitMessage: commitMessage ?? this.commitMessage,
      summary: summary ?? this.summary,
      modelUsed: modelUsed ?? this.modelUsed,
      changes: changes ?? this.changes,
      confirmedPaths: confirmedPaths ?? this.confirmedPaths,
      activePreviewIndex: activePreviewIndex ?? this.activePreviewIndex,
      isPushing: isPushing ?? this.isPushing,
      lastPushResult:
          clearLastPush ? null : (lastPushResult ?? this.lastPushResult),
      error: clearError ? null : (error ?? this.error),
    );
  }
}

AiFixGenerationResult? _extractLatestResult(Object? state) {
  if (state == null) return null;
  try {
    final dynamic dyn = state;
    final candidate = dyn.latestResult;
    if (candidate is AiFixGenerationResult) return candidate;
  } catch (_) {}
  return null;
}

int _extractRevision(Object? state) {
  if (state == null) return 0;
  try {
    final dynamic dyn = state;
    final candidate = dyn.generationRevision;
    if (candidate is int) return candidate;
  } catch (_) {}
  return 0;
}

class CommitReviewController extends Notifier<CommitReviewState> {
  @override
  CommitReviewState build() {
    ref.listen<Object?>(fixChatControllerProvider, (prev, next) {
      final res = _extractLatestResult(next);
      final prevRes = _extractLatestResult(prev);
      final rev = _extractRevision(next);
      final prevRev = _extractRevision(prev);
      if (res != null && (res != prevRes || rev != prevRev)) {
        loadFromAiResult(res);
      }
    });

    final initialFix =
        _extractLatestResult(ref.read(fixChatControllerProvider));
    if (initialFix != null) {
      return _stateFromAiResult(initialFix);
    }

    return const CommitReviewState();
  }

  CommitReviewState _stateFromAiResult(AiFixGenerationResult result) {
    final mapped = result.changes
        .map(
          (c) => PendingChange(
            path: c.path,
            type: c.action == AiChangeAction.create
                ? PendingChangeType.create
                : PendingChangeType.modify,
            content: c.content,
            reason: c.reason,
            selected: true,
          ),
        )
        .toList();

    return CommitReviewState(
      commitMessage: result.commitMessage,
      summary: result.summary,
      modelUsed: result.modelUsed,
      changes: mapped,
      confirmedPaths: const {},
      activePreviewIndex: 0,
    );
  }

  void loadFromAiResult(AiFixGenerationResult result) {
    if (state.changes.isEmpty) {
      state = _stateFromAiResult(result);
      return;
    }

    final mergedByPath = <String, PendingChange>{
      for (final existing in state.changes) existing.path: existing,
    };
    final updatedPaths = <String>{};

    for (final c in result.changes) {
      final previous = mergedByPath[c.path];
      final nextType = c.action == AiChangeAction.create
          ? PendingChangeType.create
          : PendingChangeType.modify;
      mergedByPath[c.path] = PendingChange(
        path: c.path,
        type: previous?.type == PendingChangeType.create &&
                c.action == AiChangeAction.modify
            ? PendingChangeType.create
            : nextType,
        content: c.content,
        reason: c.reason.isNotEmpty ? c.reason : (previous?.reason ?? ''),
        selected: previous?.selected ?? true,
      );
      updatedPaths.add(c.path);
    }

    final mergedList = mergedByPath.values.toList();
    final nextConfirmed = state.confirmedPaths.difference(updatedPaths);

    int nextActiveIndex = state.activePreviewIndex;
    if (result.changes.isNotEmpty) {
      final firstUpdatedPath = result.changes.first.path;
      final foundIdx =
          mergedList.indexWhere((item) => item.path == firstUpdatedPath);
      if (foundIdx != -1) {
        nextActiveIndex = foundIdx;
      }
    } else if (mergedList.isEmpty) {
      nextActiveIndex = 0;
    } else {
      nextActiveIndex = nextActiveIndex.clamp(0, mergedList.length - 1);
    }

    state = state.copyWith(
      commitMessage: result.commitMessage.trim().isNotEmpty
          ? result.commitMessage
          : state.commitMessage,
      summary: result.summary.trim().isNotEmpty ? result.summary : state.summary,
      modelUsed:
          result.modelUsed.trim().isNotEmpty ? result.modelUsed : state.modelUsed,
      changes: mergedList,
      confirmedPaths: nextConfirmed,
      activePreviewIndex: nextActiveIndex,
      clearError: true,
    );
  }

  void clearError() {
    state = state.copyWith(clearError: true);
  }

  void setCommitMessage(String message) {
    state = state.copyWith(commitMessage: message, clearError: true);
  }

  void selectPreview(int index) {
    state = state.copyWith(activePreviewIndex: index);
  }

  void toggleChange(int index, bool selected) {
    if (index < 0 || index >= state.changes.length) return;
    final updated = [...state.changes];
    updated[index] = updated[index].copyWith(selected: selected);
    state = state.copyWith(changes: updated, clearError: true);
  }

  void confirmChangeAt(int index, String editedContent) {
    if (index < 0 || index >= state.changes.length) return;
    final target = state.changes[index];
    final updated = [...state.changes];
    updated[index] = target.copyWith(
      content: editedContent,
      selected: true,
    );
    final nextConfirmed = <String>{...state.confirmedPaths, target.path};
    state = state.copyWith(
      changes: updated,
      confirmedPaths: nextConfirmed,
      clearError: true,
    );
  }

  void clearQueue() {
    state = const CommitReviewState();
  }

  Future<void> pushSelected({required String branchOverride}) async {
    final selected = state.changes.where((c) => c.selected).toList();
    if (selected.isEmpty) {
      state = state.copyWith(
        error: const AppException(
          category: AppErrorCategory.validation,
          code: 'NO_FILES_SELECTED',
          userMessage: 'Seleziona almeno un file da includere in Commit AI Fix.',
        ),
      );
      return;
    }

    final unconfirmedSelected =
        selected.where((c) => !state.isConfirmed(c.path)).toList();
    if (unconfirmedSelected.isNotEmpty) {
      state = state.copyWith(
        error: AppException(
          category: AppErrorCategory.validation,
          code: 'UNCONFIRMED_AI_CHANGES',
          userMessage:
              'Conferma nell\'editor tutti i file AI selezionati prima del push '
              '(${unconfirmedSelected.length} in attesa).',
        ),
      );
      return;
    }

    final message = state.commitMessage.trim();
    if (message.isEmpty) {
      state = state.copyWith(
        error: const AppException(
          category: AppErrorCategory.validation,
          code: 'EMPTY_COMMIT_MESSAGE',
          userMessage: 'Inserisci un messaggio di commit prima del push.',
        ),
      );
      return;
    }

    final settingsState = ref.read(settingsControllerProvider);
    final settings = settingsState.settings;
    final token = settingsState.secrets.githubPat;

    if (!settings.hasValidRepoTarget) {
      state = state.copyWith(
        error: const AppException(
          category: AppErrorCategory.validation,
          code: 'REPO_NOT_CONFIGURED',
          userMessage: 'Repository GitHub non configurato.',
          suggestion: 'Imposta owner e nome repository in Impostazioni.',
        ),
      );
      return;
    }

    state = state.copyWith(
      isPushing: true,
      clearError: true,
      clearLastPush: true,
    );

    try {
      final filesMap = <String, String>{
        for (final item in selected) item.path: item.content,
      };

      final result = await ref.read(githubApiClientProvider).pushAtomicChanges(
            token: token,
            owner: settings.owner,
            repo: settings.repo,
            branch: branchOverride.trim().isEmpty
                ? settings.branch
                : branchOverride.trim(),
            message: message,
            fileContentsByPath: filesMap,
          );

      final pushedPaths = filesMap.keys.toSet();
      final remainingChanges =
          state.changes.where((c) => !pushedPaths.contains(c.path)).toList();
      final remainingConfirmed =
          state.confirmedPaths.difference(pushedPaths);

      state = state.copyWith(
        isPushing: false,
        changes: remainingChanges,
        confirmedPaths: remainingConfirmed,
        activePreviewIndex: 0,
        lastPushResult: result,
      );

      await ref
          .read(repoExplorerControllerProvider.notifier)
          .refreshRepo(branchOverride: result.branch);
    } catch (e) {
      state = state.copyWith(
        isPushing: false,
        error: ErrorMapper.fromAny(
          e,
          context: 'CommitReviewController.pushSelected',
        ),
      );
    }
  }
}

final commitReviewControllerProvider =
    NotifierProvider<CommitReviewController, CommitReviewState>(
  CommitReviewController.new,
);

class CommitReviewDrawer extends ConsumerStatefulWidget {
  final bool isDrawer;

  const CommitReviewDrawer({super.key, this.isDrawer = false});

  @override
  ConsumerState<CommitReviewDrawer> createState() => _CommitReviewDrawerState();
}

class _CommitReviewDrawerState extends ConsumerState<CommitReviewDrawer> {
  final _messageController = TextEditingController();
  String? _branchOverride;
  String? _lastHydratedMessage;

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(commitReviewControllerProvider);
    final controller = ref.read(commitReviewControllerProvider.notifier);
    final repoState = ref.watch(repoExplorerControllerProvider);
    final settings = ref.watch(settingsControllerProvider).settings;
    final theme = Theme.of(context);

    if (state.commitMessage != _lastHydratedMessage &&
        _messageController.text != state.commitMessage) {
      _messageController.text = state.commitMessage;
      _lastHydratedMessage = state.commitMessage;
    }

    final branchNames = repoState.branches.map((b) => b.name).toSet().toList();
    final currentBranch = _branchOverride ??
        (repoState.selectedBranch.isNotEmpty
            ? repoState.selectedBranch
            : settings.branch);
    if (currentBranch.isNotEmpty && !branchNames.contains(currentBranch)) {
      branchNames.insert(0, currentBranch);
    }
    final dropdownValue = currentBranch.isEmpty ? null : currentBranch;

    final active = state.activeChange;
    final activeIndex = state.changes.isEmpty
        ? 0
        : state.activePreviewIndex.clamp(0, state.changes.length - 1);
    final isWide = MediaQuery.sizeOf(context).width >= 960 && !widget.isDrawer;

    final body = SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
            child: Row(
              children: [
                const Icon(Icons.auto_fix_high, size: 20),
                const SizedBox(width: 8),
                Text(
                  'Commit AI Fix',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(width: 10),
                Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text(
                    'Confermati: ${state.readyToPushCount}/${state.selectedCount}',
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final branchField = SizedBox(
                  width: 210,
                  child: DropdownButtonFormField<String>(
                    key: ValueKey<String?>(dropdownValue),
                    initialValue: dropdownValue,
                    decoration: const InputDecoration(
                      labelText: 'Branch di push',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    items: branchNames
                        .map((b) => DropdownMenuItem(value: b, child: Text(b)))
                        .toList(),
                    onChanged: (val) => setState(() => _branchOverride = val),
                  ),
                );

                final messageField = TextField(
                  controller: _messageController,
                  onChanged: controller.setCommitMessage,
                  decoration: const InputDecoration(
                    labelText: 'Messaggio di commit',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                );

                final pushButton = FilledButton.icon(
                  onPressed: state.isPushing || state.readyToPushCount == 0
                      ? null
                      : () =>
                          controller.pushSelected(branchOverride: currentBranch),
                  icon: state.isPushing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.cloud_upload_outlined),
                  label: Text('Commit & Push (${state.readyToPushCount})'),
                );

                final clearButton = state.changes.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Svuota coda AI Fix',
                        onPressed:
                            state.isPushing ? null : controller.clearQueue,
                        icon: const Icon(Icons.clear_all),
                      );

                if (constraints.maxWidth < 720) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          branchField,
                          pushButton,
                          if (clearButton != null) clearButton,
                        ],
                      ),
                      const SizedBox(height: 10),
                      messageField,
                    ],
                  );
                }

                return Row(
                  children: [
                    branchField,
                    const SizedBox(width: 10),
                    Expanded(child: messageField),
                    const SizedBox(width: 10),
                    pushButton,
                    if (clearButton != null) ...[
                      const SizedBox(width: 6),
                      clearButton,
                    ],
                  ],
                );
              },
            ),
          ),
          if (state.error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: ErrorBanner(
                error: state.error!,
                onRetry: state.isPushing
                    ? null
                    : () =>
                        controller.pushSelected(branchOverride: currentBranch),
                onDismiss: controller.clearError,
              ),
            ),
          if (state.lastPushResult != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Material(
                color: theme.colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(10),
                child: ListTile(
                  leading: Icon(
                    Icons.check_circle_outline,
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                  title: Text(
                    'Push AI Fix completato su ${state.lastPushResult!.branch} '
                    '(${state.lastPushResult!.filesCount} file)',
                  ),
                  subtitle: Text(
                    'Commit: ${state.lastPushResult!.commitSha.substring(0, 7)}',
                  ),
                ),
              ),
            ),
          const Divider(height: 1),
          Expanded(
            child: state.changes.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Nessun file in Commit AI Fix.\n'
                        'Genera una fix in Fix Chat per modificarla e confermarla qui.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : isWide
                    ? Row(
                        children: [
                          SizedBox(
                            width: 340,
                            child: _ChangesList(
                              state: state,
                              onSelect: controller.selectPreview,
                              onToggle: controller.toggleChange,
                            ),
                          ),
                          const VerticalDivider(width: 1),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: _ChangeEditorPreview(
                                change: active,
                                isConfirmed: active != null &&
                                    state.isConfirmed(active.path),
                                onConfirm: (content) {
                                  controller.confirmChangeAt(
                                      activeIndex, content);
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'AI Fix confermato: ${active!.path}',
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                        ],
                      )
                    : DefaultTabController(
                        length: 2,
                        child: Column(
                          children: [
                            TabBar(
                              tabs: [
                                Tab(text: 'File (${state.changes.length})'),
                                const Tab(text: 'Editor'),
                              ],
                            ),
                            Expanded(
                              child: TabBarView(
                                children: [
                                  Builder(
                                    builder: (tabCtx) => _ChangesList(
                                      state: state,
                                      onSelect: (index) {
                                        controller.selectPreview(index);
                                        DefaultTabController.of(tabCtx)
                                            .animateTo(1);
                                      },
                                      onToggle: controller.toggleChange,
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: _ChangeEditorPreview(
                                      change: active,
                                      isConfirmed: active != null &&
                                          state.isConfirmed(active.path),
                                      onConfirm: (content) {
                                        controller.confirmChangeAt(
                                            activeIndex, content);
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              'AI Fix confermato: ${active!.path}',
                                            ),
                                          ),
                                        );
                                      },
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
      ),
    );

    if (!widget.isDrawer) return body;

    return Drawer(
      width: 560,
      child: body,
    );
  }
}

class _ChangesList extends StatelessWidget {
  final CommitReviewState state;
  final ValueChanged<int> onSelect;
  final void Function(int index, bool selected) onToggle;

  const _ChangesList({
    required this.state,
    required this.onSelect,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView.builder(
      itemCount: state.changes.length,
      itemBuilder: (context, index) {
        final item = state.changes[index];
        final isNew = item.isNewFile;
        final confirmed = state.isConfirmed(item.path);
        return CheckboxListTile(
          value: item.selected,
          selected: index == state.activePreviewIndex,
          onChanged: (v) => onToggle(index, v ?? false),
          secondary: Chip(
            visualDensity: VisualDensity.compact,
            backgroundColor: isNew
                ? theme.colorScheme.secondaryContainer
                : theme.colorScheme.surfaceContainerHighest,
            label: Text(
              isNew ? 'NEW' : 'MOD',
              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold),
            ),
          ),
          title: InkWell(
            onTap: () => onSelect(index),
            child: Text(item.path, overflow: TextOverflow.ellipsis),
          ),
          subtitle: Text(
            confirmed
                ? 'Confermato • ${item.reason.isEmpty ? "Pronto per push" : item.reason}'
                : 'Da confermare nell\'editor',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: confirmed
                  ? const Color(0xFF1B7F4B)
                  : theme.colorScheme.tertiary,
              fontWeight: confirmed ? FontWeight.w600 : FontWeight.normal,
            ),
          ),
        );
      },
    );
  }
}

class _ChangeEditorPreview extends StatelessWidget {
  final PendingChange? change;
  final bool isConfirmed;
  final ValueChanged<String> onConfirm;

  const _ChangeEditorPreview({
    required this.change,
    required this.isConfirmed,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
    final current = change;
    if (current == null) {
      return const Center(
        child: Text('Seleziona un file per aprirlo nell\'editor.'),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            children: [
              Chip(
                label: Text(
                  isConfirmed ? 'CONFERMATO AI FIX' : 'BOZZA AI DA CONFERMARE',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              if (current.reason.isNotEmpty) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    current.reason,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: RepoFileEditor(
            path: current.path,
            initialContent: current.content,
            isNewFile: current.isNewFile,
            onConfirmDraft: onConfirm,
          ),
        ),
      ],
    );
  }
}
