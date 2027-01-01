import 'dart:async';

import 'package:flutter/material.dart';

import 'package:action_gem/core/errors/error_mapper.dart';
import 'package:action_gem/shared/utils/external_url_opener.dart';

import '../models/repo_models.dart';

typedef DispatchWorkflowCallback = Future<void> Function({
  required String workflowPathOrId,
  required String branch,
  required Map<String, String> inputs,
});

typedef LoadWorkflowRunsCallback = Future<List<WorkflowRunInfo>> Function({
  String? branch,
});

class WorkflowRunnerSheet extends StatefulWidget {
  final List<WorkflowFile> workflows;
  final List<BranchInfo> branches;
  final String initialBranch;
  final DispatchWorkflowCallback onDispatch;
  final LoadWorkflowRunsCallback? onLoadRuns;

  const WorkflowRunnerSheet({
    super.key,
    required this.workflows,
    required this.branches,
    required this.initialBranch,
    required this.onDispatch,
    this.onLoadRuns,
  });

  @override
  State<WorkflowRunnerSheet> createState() => _WorkflowRunnerSheetState();
}

class _WorkflowRunnerSheetState extends State<WorkflowRunnerSheet> {
  static const Duration _pollInterval = Duration(seconds: 10);

  late String _selectedBranch;
  WorkflowFile? _selectedWorkflow;
  final Map<String, TextEditingController> _textControllers = {};
  final Map<String, String> _choiceValues = {};
  bool _isSubmitting = false;
  String? _feedback;
  bool _isError = false;

  List<WorkflowRunInfo> _runs = const [];
  bool _isLoadingRuns = false;
  String? _runsError;
  Timer? _pollTimer;
  Timer? _postDispatchTimer;
  bool _filterRunsByBranch = false;

  @override
  void initState() {
    super.initState();
    _selectedBranch = widget.initialBranch;
    final dispatchable =
        widget.workflows.where((w) => w.supportsDispatch).toList();
    _selectedWorkflow = dispatchable.isNotEmpty
        ? dispatchable.first
        : widget.workflows.firstOrNull;
    _rebuildInputControllers();
    if (widget.onLoadRuns != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _loadRuns();
      });
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _postDispatchTimer?.cancel();
    for (final c in _textControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _rebuildInputControllers() {
    for (final c in _textControllers.values) {
      c.dispose();
    }
    _textControllers.clear();
    _choiceValues.clear();

    final wf = _selectedWorkflow;
    if (wf == null) return;

    for (final input in wf.inputs) {
      final initial = input.defaultValue ?? '';
      if (input.options.isNotEmpty) {
        _choiceValues[input.name] =
            input.options.contains(initial) ? initial : input.options.first;
      } else {
        _textControllers[input.name] = TextEditingController(text: initial);
      }
    }
  }

  void _syncPolling() {
    _pollTimer?.cancel();
    final hasActiveRun = _runs.any((r) => r.isInProgress);
    if (widget.onLoadRuns != null && hasActiveRun && _runsError == null) {
      _pollTimer = Timer.periodic(_pollInterval, (_) {
        if (!mounted || _isLoadingRuns) return;
        _loadRuns(silent: true);
      });
    }
  }

  Future<void> _loadRuns({bool silent = false}) async {
    final loader = widget.onLoadRuns;
    if (loader == null) return;

    if (!silent) {
      setState(() {
        _isLoadingRuns = true;
        _runsError = null;
      });
    }

    try {
      final runs = await loader(
        branch: _filterRunsByBranch ? _selectedBranch : null,
      );
      if (!mounted) return;
      setState(() {
        _runs = runs;
        _isLoadingRuns = false;
        _runsError = null;
      });
      _syncPolling();
    } catch (e) {
      if (!mounted) return;
      final appEx = ErrorMapper.fromAny(e, context: 'WorkflowRunnerSheet.runs');
      _pollTimer?.cancel();
      setState(() {
        _isLoadingRuns = false;
        _runsError = appEx.userMessage;
      });
    }
  }

  Future<void> _submit() async {
    final wf = _selectedWorkflow;
    if (wf == null) return;

    final values = <String, String>{};
    for (final input in wf.inputs) {
      final val = input.options.isNotEmpty
          ? (_choiceValues[input.name] ?? '')
          : (_textControllers[input.name]?.text ?? '');
      if (input.required && val.trim().isEmpty) {
        setState(() {
          _isError = true;
          _feedback = 'Il parametro obbligatorio "${input.name}" e vuoto.';
        });
        return;
      }
      values[input.name] = val;
    }

    setState(() {
      _isSubmitting = true;
      _feedback = null;
      _isError = false;
    });

    try {
      final fileName = wf.path.split('/').last;
      await widget.onDispatch(
        workflowPathOrId: fileName.isEmpty ? wf.id.toString() : fileName,
        branch: _selectedBranch,
        inputs: values,
      );
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _isError = false;
        _feedback =
            'Workflow "${wf.name}" avviato sul branch "$_selectedBranch".';
      });
      _postDispatchTimer?.cancel();
      _postDispatchTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) _loadRuns();
      });
    } catch (e) {
      if (!mounted) return;
      final appEx =
          ErrorMapper.fromAny(e, context: 'WorkflowRunnerSheet.dispatch');
      setState(() {
        _isSubmitting = false;
        _isError = true;
        _feedback = appEx.userMessage;
      });
    }
  }

  Future<void> _openRunUrl(WorkflowRunInfo run) async {
    if (run.htmlUrl.trim().isEmpty) return;
    try {
      final ok = await openExternalUrl(run.htmlUrl);
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Impossibile aprire il link: ${run.htmlUrl}'),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Errore apertura link GitHub: $e')),
      );
    }
  }

  Color _statusColor(ThemeData theme, WorkflowRunInfo run) {
    if (run.isInProgress) return const Color(0xFFB26A00);
    if (run.isSuccess) return const Color(0xFF1B7F4B);
    if (run.isFailure) return theme.colorScheme.error;
    return theme.colorScheme.outline;
  }

  Widget _statusLeading(ThemeData theme, WorkflowRunInfo run) {
    final color = _statusColor(theme, run);
    if (run.isInProgress) {
      return SizedBox(
        width: 20,
        height: 20,
        child: CircularProgressIndicator(
          strokeWidth: 2.2,
          color: color,
        ),
      );
    }
    if (run.isSuccess) {
      return Icon(Icons.check_circle, color: color, size: 22);
    }
    if (run.isFailure) {
      return Icon(Icons.error, color: color, size: 22);
    }
    return Icon(Icons.cancel_outlined, color: color, size: 22);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final media = MediaQuery.of(context);
    final maxSheetHeight = (media.size.height - media.viewInsets.bottom) * 0.88;
    final branchNames = widget.branches.map((b) => b.name).toSet().toList();
    if (_selectedBranch.isNotEmpty && !branchNames.contains(_selectedBranch)) {
      branchNames.insert(0, _selectedBranch);
    }

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: maxSheetHeight.clamp(280.0, 900.0),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Fixed header
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
                child: Row(
                  children: [
                    const Icon(Icons.play_circle_outline),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'GitHub Actions',
                        style: theme.textTheme.titleLarge,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Chiudi',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              // Scrollable body
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      DropdownButtonFormField<WorkflowFile>(
                        key: ValueKey<int?>(_selectedWorkflow?.id),
                        initialValue: _selectedWorkflow,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Workflow (.yml)',
                          border: OutlineInputBorder(),
                        ),
                        items: widget.workflows
                            .map(
                              (wf) => DropdownMenuItem(
                                value: wf,
                                child: Text(
                                  wf.supportsDispatch
                                      ? '${wf.name} (${wf.path})'
                                      : '${wf.name} [no workflow_dispatch]',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (wf) {
                          setState(() {
                            _selectedWorkflow = wf;
                            _feedback = null;
                            _rebuildInputControllers();
                          });
                        },
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        key: ValueKey<String>(_selectedBranch),
                        initialValue:
                            _selectedBranch.isEmpty ? null : _selectedBranch,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Branch (ref)',
                          border: OutlineInputBorder(),
                        ),
                        items: branchNames
                            .map(
                              (b) => DropdownMenuItem(
                                value: b,
                                child: Text(b, overflow: TextOverflow.ellipsis),
                              ),
                            )
                            .toList(),
                        onChanged: (val) {
                          if (val == null) return;
                          setState(() => _selectedBranch = val);
                          if (_filterRunsByBranch) _loadRuns();
                        },
                      ),
                      if (_selectedWorkflow != null &&
                          _selectedWorkflow!.inputs.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Text('Opzioni workflow',
                            style: theme.textTheme.titleSmall),
                        const SizedBox(height: 8),
                        for (final input in _selectedWorkflow!.inputs) ...[
                          if (input.options.isNotEmpty)
                            DropdownButtonFormField<String>(
                              key: ValueKey<String>(
                                '${_selectedWorkflow!.id}_${input.name}_${_choiceValues[input.name]}',
                              ),
                              initialValue: _choiceValues[input.name],
                              isExpanded: true,
                              decoration: InputDecoration(
                                labelText: input.required
                                    ? '${input.name} *'
                                    : input.name,
                                helperText: input.description.isEmpty
                                    ? null
                                    : input.description,
                                border: const OutlineInputBorder(),
                              ),
                              items: input.options
                                  .map(
                                    (o) => DropdownMenuItem(
                                      value: o,
                                      child: Text(o,
                                          overflow: TextOverflow.ellipsis),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (val) {
                                if (val != null) {
                                  setState(
                                      () => _choiceValues[input.name] = val);
                                }
                              },
                            )
                          else
                            TextFormField(
                              controller: _textControllers[input.name],
                              decoration: InputDecoration(
                                labelText: input.required
                                    ? '${input.name} *'
                                    : input.name,
                                helperText: input.description.isEmpty
                                    ? null
                                    : input.description,
                                border: const OutlineInputBorder(),
                              ),
                            ),
                          const SizedBox(height: 12),
                        ],
                      ],
                      if (_feedback != null) ...[
                        const SizedBox(height: 4),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: _isError
                                ? theme.colorScheme.errorContainer
                                : theme.colorScheme.primaryContainer,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            _feedback!,
                            style: TextStyle(
                              color: _isError
                                  ? theme.colorScheme.onErrorContainer
                                  : theme.colorScheme.onPrimaryContainer,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                      if (widget.onLoadRuns != null) ...[
                        const SizedBox(height: 18),
                        const Divider(height: 1),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Esecuzioni recenti',
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            FilterChip(
                              visualDensity: VisualDensity.compact,
                              selected: _filterRunsByBranch,
                              label: const Text('Solo branch'),
                              onSelected: (v) {
                                setState(() => _filterRunsByBranch = v);
                                _loadRuns();
                              },
                            ),
                            IconButton(
                              tooltip: 'Aggiorna esecuzioni',
                              onPressed: _isLoadingRuns ? null : _loadRuns,
                              icon: _isLoadingRuns
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.refresh, size: 20),
                            ),
                          ],
                        ),
                        if (_runs.any((r) => r.isInProgress))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text(
                              'Auto-aggiornamento attivo ogni 10s per i run in corso.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.primary,
                              ),
                            ),
                          ),
                        if (_runsError != null)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Text(
                              'Errore lettura esecuzioni: $_runsError',
                              style: TextStyle(
                                color: theme.colorScheme.error,
                                fontSize: 12,
                              ),
                            ),
                          )
                        else if (_runs.isEmpty && !_isLoadingRuns)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 8),
                            child: Text(
                              'Nessuna esecuzione trovata.',
                              style: TextStyle(fontSize: 13),
                            ),
                          )
                        else
                          ..._runs.take(8).map(
                            (run) {
                              final color = _statusColor(theme, run);
                              return Card(
                                margin: const EdgeInsets.symmetric(vertical: 4),
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  side: BorderSide(
                                    color: theme.colorScheme.outlineVariant,
                                  ),
                                ),
                                child: ListTile(
                                  dense: true,
                                  leading: _statusLeading(theme, run),
                                  title: Text(
                                    run.displayTitle.isNotEmpty
                                        ? run.displayTitle
                                        : run.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    '${run.statusLabel} • ${run.headBranch}'
                                    '${run.runNumber > 0 ? " • #${run.runNumber}" : ""}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: color),
                                  ),
                                  trailing: IconButton(
                                    tooltip: 'Apri su GitHub',
                                    onPressed: run.htmlUrl.isEmpty
                                        ? null
                                        : () => _openRunUrl(run),
                                    icon: const Icon(
                                      Icons.open_in_new,
                                      size: 18,
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                      ],
                    ],
                  ),
                ),
              ),
              const Divider(height: 1),
              // Fixed footer action bar so launch button is always visible
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                child: FilledButton.icon(
                  onPressed: (_isSubmitting ||
                          _selectedWorkflow?.supportsDispatch != true)
                      ? null
                      : _submit,
                  icon: _isSubmitting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.play_arrow),
                  label: const Text('Esegui workflow_dispatch'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
