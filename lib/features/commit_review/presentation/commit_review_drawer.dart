import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:action_gem/core/errors/app_exception.dart';
import 'package:action_gem/core/errors/error_mapper.dart';
import 'package:action_gem/features/ai_orchestrator/models/ai_fix_plan.dart';
import 'package:action_gem/features/fix_chat/presentation/fix_chat_panel.dart';
import 'package:action_gem/features/github_repo/data/github_api_client.dart';
import 'package:action_gem/features/github_repo/presentation/repo_explorer_view.dart';
import 'package:action_gem/features/settings/presentation/settings_page.dart';

import '../models/pending_change.dart';

class CommitReviewState {
  final String commitMessage;
  final String summary;
  final String modelUsed;
  final List<PendingChange> changes;
  final int activePreviewIndex;
  final bool isPushing;
  final CommitPushResult? lastPushResult;
  final AppException? error;

  const CommitReviewState({
    this.commitMessage = '',
    this.summary = '',
    this.modelUsed = '',
    this.changes = const [],
    this.activePreviewIndex = 0,
    this.isPushing = false,
    this.lastPushResult,
    this.error,
  });

  int get selectedCount => changes.where((c) => c.selected).length;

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
  } catch (_) {
    // Se lo stato non espone ancora latestResult durante la migrazione
  }
  return null;
}

class CommitReviewController extends Notifier<CommitReviewState> {
  @override
  CommitReviewState build() {
    ref.listen<Object?>(fixChatControllerProvider, (prev, next) {
      final res = _extractLatestResult(next);
      final prevRes = _extractLatestResult(prev);
      if (res != null && res != prevRes) {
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
      activePreviewIndex: 0,
    );
  }

  void loadFromAiResult(AiFixGenerationResult result) {
    state = _stateFromAiResult(result);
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
          userMessage: 'Seleziona almeno un file da includere nel commit.',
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

      state = state.copyWith(
        isPushing: false,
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
    final isWide = MediaQuery.sizeOf(context).width >= 960 && !widget.isDrawer;

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(14),
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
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
              ),
              Expanded(
                child: TextField(
                  controller: _messageController,
                  onChanged: controller.setCommitMessage,
                  decoration: const InputDecoration(
                    labelText: 'Messaggio di commit',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              FilledButton.icon(
                onPressed: state.isPushing || state.selectedCount == 0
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
                label: Text('Commit & Push (${state.selectedCount})'),
              ),
              if (state.changes.isNotEmpty)
                IconButton(
                  tooltip: 'Svuota coda',
                  onPressed: state.isPushing ? null : controller.clearQueue,
                  icon: const Icon(Icons.clear_all),
                ),
            ],
          ),
        ),
        if (state.error != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Material(
              color: theme.colorScheme.errorContainer,
              borderRadius: BorderRadius.circular(10),
              child: ListTile(
                leading: Icon(
                  Icons.error_outline,
                  color: theme.colorScheme.onErrorContainer,
                ),
                title: Text('Errore ${state.error!.code}'),
                subtitle: Text(state.error!.userMessage),
              ),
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
                  'Push completato su ${state.lastPushResult!.branch} '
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
                      'Nessuna modifica in coda.\n'
                      'Genera una fix in Fix Chat per visualizzare file modificati e nuovi file.',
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
                        Expanded(child: _ChangePreview(change: active)),
                      ],
                    )
                  : Column(
                      children: [
                        SizedBox(
                          height: 220,
                          child: _ChangesList(
                            state: state,
                            onSelect: controller.selectPreview,
                            onToggle: controller.toggleChange,
                          ),
                        ),
                        const Divider(height: 1),
                        Expanded(child: _ChangePreview(change: active)),
                      ],
                    ),
        ),
      ],
    );

    if (!widget.isDrawer) return body;

    return Drawer(
      width: 520,
      child: SafeArea(child: body),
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
          subtitle: item.reason.isEmpty
              ? null
              : Text(item.reason, maxLines: 1, overflow: TextOverflow.ellipsis),
        );
      },
    );
  }
}

class _ChangePreview extends StatelessWidget {
  final PendingChange? change;

  const _ChangePreview({required this.change});

  @override
  Widget build(BuildContext context) {
    if (change == null) {
      return const Center(child: Text('Seleziona un file per l\'anteprima.'));
    }
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  change!.path,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Chip(
                label: Text(change!.isNewFile ? 'Nuovo file' : 'Modificato'),
              ),
            ],
          ),
          if (change!.reason.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              change!.reason,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          const Divider(),
          Expanded(
            child: SingleChildScrollView(
              child: SelectableText(
                change!.content,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
              ),
            ),
          ),
        ],
      ),
    );
  }
}


