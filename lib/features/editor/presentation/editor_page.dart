import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:action_gem/app.dart';
import 'package:action_gem/core/errors/app_exception.dart';
import 'package:action_gem/features/commit_review/models/pending_change.dart';
import 'package:action_gem/features/commit_review/presentation/commit_review_drawer.dart';
import 'package:action_gem/features/github_repo/presentation/repo_explorer_view.dart';
import 'package:action_gem/shared/widgets/error_banner.dart';
import 'package:action_gem/shared/widgets/repo_file_editor.dart';

enum EditorSource {
  none,
  repoFile,
  commitReview,
}

class EditorTargetState {
  final EditorSource source;
  final String? path;
  final String content;
  final bool isNewFile;
  final bool isLoading;
  final int? commitReviewIndex;
  final AppException? error;

  const EditorTargetState({
    this.source = EditorSource.none,
    this.path,
    this.content = '',
    this.isNewFile = false,
    this.isLoading = false,
    this.commitReviewIndex,
    this.error,
  });

  bool get hasTarget => source != EditorSource.none && path != null;

  EditorTargetState copyWith({
    EditorSource? source,
    String? path,
    bool clearPath = false,
    String? content,
    bool? isNewFile,
    bool? isLoading,
    int? commitReviewIndex,
    bool clearCommitReviewIndex = false,
    AppException? error,
    bool clearError = false,
  }) {
    return EditorTargetState(
      source: source ?? this.source,
      path: clearPath ? null : (path ?? this.path),
      content: content ?? this.content,
      isNewFile: isNewFile ?? this.isNewFile,
      isLoading: isLoading ?? this.isLoading,
      commitReviewIndex: clearCommitReviewIndex
          ? null
          : (commitReviewIndex ?? this.commitReviewIndex),
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class EditorController extends Notifier<EditorTargetState> {
  @override
  EditorTargetState build() => const EditorTargetState();

  void startLoading({required EditorSource source, required String path}) {
    state = EditorTargetState(
      source: source,
      path: path,
      isLoading: true,
    );
  }

  void openRepoFile({
    required String path,
    required String content,
    required bool isNewFile,
  }) {
    state = EditorTargetState(
      source: EditorSource.repoFile,
      path: path,
      content: content,
      isNewFile: isNewFile,
      isLoading: false,
    );
  }

  void openCommitReviewChange({
    required int index,
    required PendingChange change,
  }) {
    state = EditorTargetState(
      source: EditorSource.commitReview,
      path: change.path,
      content: change.content,
      isNewFile: change.isNewFile,
      isLoading: false,
      commitReviewIndex: index,
    );
  }

  void setError(AppException error) {
    state = state.copyWith(isLoading: false, error: error);
  }

  void clearError() {
    state = state.copyWith(clearError: true);
  }

  void clear() {
    state = const EditorTargetState();
  }
}

final editorControllerProvider =
    NotifierProvider<EditorController, EditorTargetState>(
  EditorController.new,
);

class EditorPage extends ConsumerWidget {
  const EditorPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final editorState = ref.watch(editorControllerProvider);
    final editorController = ref.read(editorControllerProvider.notifier);
    final repoState = ref.watch(repoExplorerControllerProvider);
    final commitState = ref.watch(commitReviewControllerProvider);
    final theme = Theme.of(context);

    if (editorState.isLoading) {
      return const SafeArea(
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (editorState.error != null && !editorState.hasTarget) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: ErrorBanner(
            error: editorState.error!,
            onDismiss: editorController.clearError,
          ),
        ),
      );
    }

    final path = editorState.path;
    if (!editorState.hasTarget || path == null) {
      return SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.edit_note_outlined,
                  size: 56,
                  color: theme.colorScheme.outline,
                ),
                const SizedBox(height: 12),
                Text(
                  'Nessun file aperto nell\'Editor',
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Seleziona un file da Repo Explorer o da Commit Review per modificarlo a schermo intero.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 18),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: () => ref
                          .read(selectedTabProvider.notifier)
                          .set(AppTabIndex.repo),
                      icon: const Icon(Icons.account_tree_outlined),
                      label: const Text('Apri Repo'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => ref
                          .read(selectedTabProvider.notifier)
                          .set(AppTabIndex.commit),
                      icon: const Icon(Icons.publish_outlined),
                      label: const Text('Apri Commit'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    final isFromCommit = editorState.source == EditorSource.commitReview;
    final repoDraftKind = repoState.draftKindFor(path);
    final isConfirmed = isFromCommit
        ? commitState.isConfirmed(path)
        : repoState.isConfirmed(path);
    final isNew = isFromCommit
        ? editorState.isNewFile
        : (repoDraftKind == DraftChangeKind.added || editorState.isNewFile);

    final effectiveContent = isFromCommit
        ? editorState.content
        : (repoState.stagedFiles[path] ?? editorState.content);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (editorState.error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ErrorBanner(
                  error: editorState.error!,
                  onDismiss: editorController.clearError,
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ActionChip(
                    avatar: Icon(
                      isFromCommit
                          ? Icons.auto_fix_high
                          : Icons.account_tree_outlined,
                      size: 16,
                    ),
                    label: Text(isFromCommit ? 'Commit AI Fix' : 'Repo'),
                    onPressed: () => ref
                        .read(selectedTabProvider.notifier)
                        .set(isFromCommit
                            ? AppTabIndex.commit
                            : AppTabIndex.repo),
                  ),
                  Chip(
                    visualDensity: VisualDensity.compact,
                    backgroundColor: isConfirmed
                        ? theme.colorScheme.primaryContainer
                        : theme.colorScheme.surfaceContainerHigh,
                    label: Text(
                      isConfirmed
                          ? 'CONFERMATO'
                          : (isFromCommit
                              ? 'BOZZA AI DA CONFERMARE'
                              : (repoDraftKind != null
                                  ? 'BOZZA NON CONFERMATA'
                                  : 'SOLA LETTURA / MODIFICA')),
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  if (!isFromCommit && repoDraftKind != null)
                    TextButton.icon(
                      onPressed: () {
                        ref
                            .read(repoExplorerControllerProvider.notifier)
                            .removeDraft(path);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Bozza annullata: $path')),
                        );
                      },
                      icon: const Icon(Icons.undo, size: 16),
                      label: const Text('Annulla bozza'),
                    ),
                ],
              ),
            ),
            Expanded(
              child: RepoFileEditor(
                path: path,
                initialContent: effectiveContent,
                isNewFile: isNew,
                onConfirmDraft: (content) {
                  if (isFromCommit) {
                    final idx = editorState.commitReviewIndex ??
                        commitState.changes.indexWhere((c) => c.path == path);
                    if (idx >= 0) {
                      ref
                          .read(commitReviewControllerProvider.notifier)
                          .confirmChangeAt(idx, content);
                      editorController.openCommitReviewChange(
                        index: idx,
                        change: ref
                            .read(commitReviewControllerProvider)
                            .changes[idx],
                      );
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('AI Fix confermato: $path')),
                      );
                    }
                  } else {
                    ref
                        .read(repoExplorerControllerProvider.notifier)
                        .confirmDraftFile(path, content, isNew: isNew);
                    editorController.openRepoFile(
                      path: path,
                      content: content,
                      isNewFile: isNew,
                    );
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Confermato e aggiunto alla lista commit: $path',
                        ),
                      ),
                    );
                  }
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
