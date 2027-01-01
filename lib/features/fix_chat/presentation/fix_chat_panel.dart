import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:action_gem/core/errors/app_exception.dart';
import 'package:action_gem/core/errors/error_mapper.dart';
import 'package:action_gem/features/ai_orchestrator/data/ai_router_service.dart';
import 'package:action_gem/features/ai_orchestrator/models/ai_fix_plan.dart';
import 'package:action_gem/features/commit_review/presentation/commit_review_drawer.dart';
import 'package:action_gem/features/github_repo/presentation/repo_explorer_view.dart';
import 'package:action_gem/features/settings/presentation/settings_page.dart';

import '../models/chat_message.dart';

final aiRouterServiceProvider = Provider<AiRouterService>((ref) {
  return AiRouterService();
});

typedef OnFixGeneratedCallback = void Function(AiFixGenerationResult result);

final onFixGeneratedProvider = Provider<OnFixGeneratedCallback?>((ref) => null);

class FixChatState {
  final FixPhase phase;
  final List<ChatMessage> messages;
  final AiFixGenerationResult? latestResult;
  final int generationRevision;
  final String inputDraft;
  final AppException? error;

  const FixChatState({
    this.phase = FixPhase.idle,
    this.messages = const [],
    this.latestResult,
    this.generationRevision = 0,
    this.inputDraft = '',
    this.error,
  });

  bool get isBusy =>
      phase == FixPhase.discoveringFiles ||
      phase == FixPhase.fetchingFiles ||
      phase == FixPhase.generatingFix;

  FixChatState copyWith({
    FixPhase? phase,
    List<ChatMessage>? messages,
    AiFixGenerationResult? latestResult,
    bool clearLatestResult = false,
    int? generationRevision,
    String? inputDraft,
    AppException? error,
    bool clearError = false,
  }) {
    return FixChatState(
      phase: phase ?? this.phase,
      messages: messages ?? this.messages,
      latestResult:
          clearLatestResult ? null : (latestResult ?? this.latestResult),
      generationRevision: generationRevision ?? this.generationRevision,
      inputDraft: inputDraft ?? this.inputDraft,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class FixChatController extends Notifier<FixChatState> {
  @override
  FixChatState build() => const FixChatState();

  void setInputDraft(String value) {
    if (state.inputDraft == value) return;
    state = state.copyWith(inputDraft: value);
  }

  void clearConversation() {
    state = FixChatState(inputDraft: state.inputDraft);
  }

  Future<void> sendTask(String rawTask) async {
    final task = rawTask.trim();
    if (task.isEmpty || state.isBusy) return;

    final now = DateTime.now();
    final userMsg = ChatMessage(
      id: 'u_${now.microsecondsSinceEpoch}',
      role: ChatRole.user,
      text: task,
      timestamp: now,
    );

    state = state.copyWith(
      phase: FixPhase.discoveringFiles,
      messages: [...state.messages, userMsg],
      inputDraft: '',
      clearError: true,
    );

    try {
      final settingsState = ref.read(settingsControllerProvider);
      final settings = settingsState.settings;
      final secrets = settingsState.secrets;
      final repoState = ref.read(repoExplorerControllerProvider);

      _validatePrerequisites(settings, secrets);

      final router = ref.read(aiRouterServiceProvider);
      final repoPaths =
          repoState.tree.where((e) => e.isFile).map((e) => e.path).toList();

      final plan = await router.selectFilesForTask(
        settings: settings,
        secrets: secrets,
        userTask: task,
        descriptor: repoState.descriptor,
        repoFilePaths: repoPaths,
      );

      final discoveryLogs = _formatLogs(router.lastAttemptLogs);

      final planMsg = ChatMessage(
        id: 'p_${DateTime.now().microsecondsSinceEpoch}',
        role: ChatRole.system,
        text:
            'Piano file (${(plan.confidence * 100).toStringAsFixed(0)}%): ${plan.reasoning}',
        timestamp: DateTime.now(),
        targetFiles: plan.targetFiles,
        newFiles: plan.plannedNewFiles,
        routeLogs: discoveryLogs,
        discoveryTask: task,
        discoveryPlan: plan,
      );

      state = state.copyWith(
        phase: FixPhase.fetchingFiles,
        messages: [...state.messages, planMsg],
      );

      await _runFetchAndGenerate(
        task: task,
        plan: plan,
        settings: settings,
        secrets: secrets,
        repoState: repoState,
      );
    } catch (e) {
      _handleError(e);
    }
  }

  Future<void> resumeFromDiscovery(String messageId) async {
    if (state.isBusy) return;

    final msg = state.messages.cast<ChatMessage?>().firstWhere(
          (m) => m?.id == messageId,
          orElse: () => null,
        );
    if (msg == null || !msg.canResumeFromDiscovery) return;

    final task = msg.discoveryTask ?? _findPrecedingUserTask(messageId);
    final plan = msg.discoveryPlan!;

    final resumeMsg = ChatMessage(
      id: 'r_${DateTime.now().microsecondsSinceEpoch}',
      role: ChatRole.system,
      text:
          'Ripresa dalla fase Discovery per ${plan.targetFiles.length} file target.',
      timestamp: DateTime.now(),
    );

    state = state.copyWith(
      phase: FixPhase.fetchingFiles,
      messages: [...state.messages, resumeMsg],
      clearError: true,
    );

    try {
      final settingsState = ref.read(settingsControllerProvider);
      final settings = settingsState.settings;
      final secrets = settingsState.secrets;
      final repoState = ref.read(repoExplorerControllerProvider);

      _validatePrerequisites(settings, secrets);

      await _runFetchAndGenerate(
        task: task,
        plan: plan,
        settings: settings,
        secrets: secrets,
        repoState: repoState,
      );
    } catch (e) {
      _handleError(e);
    }
  }

  String _findPrecedingUserTask(String messageId) {
    final idx = state.messages.indexWhere((m) => m.id == messageId);
    if (idx <= 0) return '';
    for (var i = idx - 1; i >= 0; i--) {
      if (state.messages[i].role == ChatRole.user) {
        return state.messages[i].text;
      }
    }
    return '';
  }

  void _validatePrerequisites(dynamic settings, dynamic secrets) {
    if (!settings.hasValidRepoTarget) {
      throw const AppException(
        category: AppErrorCategory.validation,
        code: 'REPO_NOT_CONFIGURED',
        userMessage: 'Repository GitHub non configurato.',
        suggestion: 'Imposta owner e nome repository in Impostazioni.',
      );
    }

    if (!secrets.hasAnyAiKey) {
      throw const AppException(
        category: AppErrorCategory.auth,
        code: 'MISSING_AI_KEYS',
        userMessage: 'Nessuna API key AI configurata.',
        suggestion: 'Inserisci almeno una chiave AI in Impostazioni.',
      );
    }
  }

  Future<void> _runFetchAndGenerate({
    required String task,
    required AiFileSelectionPlan plan,
    required dynamic settings,
    required dynamic secrets,
    required dynamic repoState,
  }) async {
    final reviewState = ref.read(commitReviewControllerProvider);
    final router = ref.read(aiRouterServiceProvider);

    final pendingByPath = <String, String>{
      for (final c in reviewState.changes) c.path: c.content,
    };
    final api = ref.read(githubApiClientProvider);
    final branch = repoState.selectedBranch.isNotEmpty
        ? repoState.selectedBranch
        : settings.branch;

    final fetchedContents = <String, String>{};
    final missingFiles = <String>[];

    for (final filePath in plan.targetFiles) {
      if (pendingByPath.containsKey(filePath)) {
        fetchedContents[filePath] = pendingByPath[filePath]!;
        continue;
      }
      try {
        final content = await api.getFileContent(
          token: secrets.githubPat,
          owner: settings.owner,
          repo: settings.repo,
          path: filePath,
          ref: branch,
        );
        fetchedContents[filePath] = content;
      } on AppException {
        missingFiles.add(filePath);
      }
    }

    final effectiveNewFiles = <String>{
      ...plan.plannedNewFiles,
      ...missingFiles,
    }.toList();

    state = state.copyWith(phase: FixPhase.generatingFix);

    final generation = await router.generateFixChanges(
      settings: settings,
      secrets: secrets,
      userTask: task,
      existingFilesContent: fetchedContents,
      plannedNewFiles: effectiveNewFiles,
      descriptor: repoState.descriptor,
    );

    final genLogs = _formatLogs(router.lastAttemptLogs);
    final modifiedPaths = generation.changes
        .where((c) => c.action == AiChangeAction.modify)
        .map((c) => c.path)
        .toList();
    final createdPaths = generation.changes
        .where((c) => c.action == AiChangeAction.create)
        .map((c) => c.path)
        .toList();

    final assistantMsg = ChatMessage(
      id: 'a_${DateTime.now().microsecondsSinceEpoch}',
      role: ChatRole.assistant,
      text:
          '${generation.summary}\nCommit suggerito: ${generation.commitMessage}',
      timestamp: DateTime.now(),
      modelUsed: generation.modelUsed,
      targetFiles: modifiedPaths,
      newFiles: createdPaths,
      routeLogs: genLogs,
    );

    state = state.copyWith(
      phase: FixPhase.completed,
      messages: [...state.messages, assistantMsg],
      latestResult: generation,
      generationRevision: state.generationRevision + 1,
    );

    ref
        .read(commitReviewControllerProvider.notifier)
        .loadFromAiResult(generation);
    ref.read(onFixGeneratedProvider)?.call(generation);
  }

  void _handleError(Object e) {
    final appEx =
        ErrorMapper.fromAny(e, context: 'FixChatController.sendTask');
    final errMsg = ChatMessage(
      id: 'e_${DateTime.now().microsecondsSinceEpoch}',
      role: ChatRole.system,
      text: appEx.userMessage,
      timestamp: DateTime.now(),
      errorCode: appEx.code,
      routeLogs:
          _formatLogs(ref.read(aiRouterServiceProvider).lastAttemptLogs),
    );

    state = state.copyWith(
      phase: FixPhase.failed,
      messages: [...state.messages, errMsg],
      error: appEx,
    );
  }

  List<String> _formatLogs(List<AiRouteAttemptLog> logs) {
    return logs.map((l) => l.shortStatus).toList();
  }
}

final fixChatControllerProvider =
    NotifierProvider<FixChatController, FixChatState>(
  FixChatController.new,
);

class FixChatPanel extends ConsumerStatefulWidget {
  final VoidCallback? onOpenCommitReview;

  const FixChatPanel({super.key, this.onOpenCommitReview});

  @override
  ConsumerState<FixChatPanel> createState() => _FixChatPanelState();
}

class _FixChatPanelState extends ConsumerState<FixChatPanel> {
  late final TextEditingController _inputController;
  final _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    final initialDraft = ref.read(fixChatControllerProvider).inputDraft;
    _inputController = TextEditingController(text: initialDraft);
  }

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _inputController.text;
    if (text.trim().isEmpty) return;
    _inputController.clear();
    ref.read(fixChatControllerProvider.notifier).setInputDraft('');
    await ref.read(fixChatControllerProvider.notifier).sendTask(text);
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  String _phaseLabel(FixPhase phase, int pendingReviewCount) {
    switch (phase) {
      case FixPhase.idle:
        return 'Pronto';
      case FixPhase.discoveringFiles:
        return 'Analisi descrittore e selezione file...';
      case FixPhase.fetchingFiles:
        return 'Recupero file target da GitHub...';
      case FixPhase.generatingFix:
        return 'Generazione fix e nuovi file...';
      case FixPhase.completed:
        return pendingReviewCount > 0
            ? 'Fix pronta per revisione'
            : 'Fix committata';
      case FixPhase.failed:
        return 'Errore durante l\'elaborazione';
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(fixChatControllerProvider);
    final reviewState = ref.watch(commitReviewControllerProvider);
    final repoState = ref.watch(repoExplorerControllerProvider);
    final theme = Theme.of(context);
    final pendingCount = reviewState.changes.length;

    return SafeArea(
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLow,
              border: Border(bottom: BorderSide(color: theme.dividerColor)),
            ),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Chip(
                  avatar: Icon(
                    state.isBusy ? Icons.sync : Icons.hub_outlined,
                    size: 18,
                  ),
                  label: Text(_phaseLabel(state.phase, pendingCount)),
                ),
                Chip(
                  avatar: const Icon(Icons.schema_outlined, size: 18),
                  label: Text(
                    repoState.descriptor == null
                        ? 'Descrittore: assente (fallback albero)'
                        : 'Descrittore: ${repoState.descriptor!.files.length} file',
                  ),
                ),
                if (pendingCount > 0 && widget.onOpenCommitReview != null)
                  FilledButton.tonalIcon(
                    onPressed: widget.onOpenCommitReview,
                    icon: const Icon(Icons.publish_outlined),
                    label: Text('Revisiona $pendingCount file'),
                  ),
                IconButton(
                  tooltip: 'Pulisci chat',
                  onPressed: state.isBusy
                      ? null
                      : ref
                          .read(fixChatControllerProvider.notifier)
                          .clearConversation,
                  icon: const Icon(Icons.delete_sweep_outlined),
                ),
              ],
            ),
          ),
          Expanded(
            child: state.messages.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Descrivi una fix o una nuova funzionalità.\n'
                        'Action Gem leggerà il descrittore, recupererà solo i file necessari '
                        'e preparerà modifiche e nuovi file.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.all(14),
                    itemCount: state.messages.length,
                    itemBuilder: (context, index) {
                      final msg = state.messages[index];
                      return _MessageBubble(
                        message: msg,
                        canResume: msg.canResumeFromDiscovery && !state.isBusy,
                        onResume: () async {
                          await ref
                              .read(fixChatControllerProvider.notifier)
                              .resumeFromDiscovery(msg.id);
                          _scrollToBottom();
                        },
                      );
                    },
                  ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    controller: _inputController,
                    minLines: 1,
                    maxLines: 5,
                    enabled: !state.isBusy,
                    onChanged: ref
                        .read(fixChatControllerProvider.notifier)
                        .setInputDraft,
                    decoration: const InputDecoration(
                      hintText:
                          'Es. Aggiungi validazione sul branch e crea un test...',
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => _submit(),
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton.icon(
                  onPressed: state.isBusy ? null : _submit,
                  icon: state.isBusy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send),
                  label: const Text('Invia'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  final ChatMessage message;
  final bool canResume;
  final VoidCallback onResume;

  const _MessageBubble({
    required this.message,
    required this.canResume,
    required this.onResume,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isUser = message.role == ChatRole.user;
    final isError = message.isError;

    final bgColor = isError
        ? theme.colorScheme.errorContainer
        : isUser
            ? theme.colorScheme.primaryContainer
            : theme.colorScheme.surfaceContainerHigh;

    final fgColor = isError
        ? theme.colorScheme.onErrorContainer
        : isUser
            ? theme.colorScheme.onPrimaryContainer
            : theme.colorScheme.onSurface;

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 760),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  isError
                      ? 'ERRORE ${message.errorCode}'
                      : isUser
                          ? 'Tu'
                          : message.role == ChatRole.system
                              ? 'Discovery'
                              : 'AI (${message.modelUsed ?? "router"})',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: fgColor,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            SelectableText(message.text, style: TextStyle(color: fgColor)),
            if (message.targetFiles.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: message.targetFiles
                    .map(
                      (f) => Chip(
                        visualDensity: VisualDensity.compact,
                        label: Text('mod: $f',
                            style: const TextStyle(fontSize: 11)),
                      ),
                    )
                    .toList(),
              ),
            ],
            if (message.newFiles.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: message.newFiles
                    .map(
                      (f) => Chip(
                        visualDensity: VisualDensity.compact,
                        backgroundColor: theme.colorScheme.secondaryContainer,
                        label: Text('new: $f',
                            style: const TextStyle(fontSize: 11)),
                      ),
                    )
                    .toList(),
              ),
            ],
            if (message.canResumeFromDiscovery) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: canResume ? onResume : null,
                icon: const Icon(Icons.replay_rounded, size: 18),
                label: const Text('Riprendi da discovery'),
              ),
            ],
            if (message.routeLogs.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Fallback log: ${message.routeLogs.join(" -> ")}',
                style: theme.textTheme.bodySmall?.copyWith(color: fgColor),
              ),
            ],
          ],
        ),
      ),
    );
  }
}