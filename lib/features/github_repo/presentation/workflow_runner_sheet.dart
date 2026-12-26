import 'package:flutter/material.dart';

import '../models/repo_models.dart';

typedef DispatchWorkflowCallback = Future<void> Function({
  required String workflowPathOrId,
  required String branch,
  required Map<String, String> inputs,
});

class WorkflowRunnerSheet extends StatefulWidget {
  final List<WorkflowFile> workflows;
  final List<BranchInfo> branches;
  final String initialBranch;
  final DispatchWorkflowCallback onDispatch;

  const WorkflowRunnerSheet({
    super.key,
    required this.workflows,
    required this.branches,
    required this.initialBranch,
    required this.onDispatch,
  });

  @override
  State<WorkflowRunnerSheet> createState() => _WorkflowRunnerSheetState();
}

class _WorkflowRunnerSheetState extends State<WorkflowRunnerSheet> {
  late String _selectedBranch;
  WorkflowFile? _selectedWorkflow;
  final Map<String, TextEditingController> _textControllers = {};
  final Map<String, String> _choiceValues = {};
  bool _isSubmitting = false;
  String? _feedback;
  bool _isError = false;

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
  }

  @override
  void dispose() {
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
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _isError = true;
        _feedback = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final branchNames = widget.branches.map((b) => b.name).toSet().toList();
    if (_selectedBranch.isNotEmpty && !branchNames.contains(_selectedBranch)) {
      branchNames.insert(0, _selectedBranch);
    }

    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Lancia GitHub Action', style: theme.textTheme.titleLarge),
            const SizedBox(height: 16),
            DropdownButtonFormField<WorkflowFile>(
              value: _selectedWorkflow,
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
              value: _selectedBranch.isEmpty ? null : _selectedBranch,
              decoration: const InputDecoration(
                labelText: 'Branch (ref)',
                border: OutlineInputBorder(),
              ),
              items: branchNames
                  .map((b) => DropdownMenuItem(value: b, child: Text(b)))
                  .toList(),
              onChanged: (val) {
                if (val != null) setState(() => _selectedBranch = val);
              },
            ),
            if (_selectedWorkflow != null &&
                _selectedWorkflow!.inputs.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text('Opzioni workflow', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              for (final input in _selectedWorkflow!.inputs) ...[
                if (input.options.isNotEmpty)
                  DropdownButtonFormField<String>(
                    value: _choiceValues[input.name],
                    decoration: InputDecoration(
                      labelText:
                          input.required ? '${input.name} *' : input.name,
                      helperText:
                          input.description.isEmpty ? null : input.description,
                      border: const OutlineInputBorder(),
                    ),
                    items: input.options
                        .map((o) => DropdownMenuItem(value: o, child: Text(o)))
                        .toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setState(() => _choiceValues[input.name] = val);
                      }
                    },
                  )
                else
                  TextFormField(
                    controller: _textControllers[input.name],
                    decoration: InputDecoration(
                      labelText:
                          input.required ? '${input.name} *' : input.name,
                      helperText:
                          input.description.isEmpty ? null : input.description,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                const SizedBox(height: 12),
              ],
            ],
            if (_feedback != null) ...[
              const SizedBox(height: 8),
              Text(
                _feedback!,
                style: TextStyle(
                  color: _isError
                      ? theme.colorScheme.error
                      : theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed:
                  (_isSubmitting || _selectedWorkflow?.supportsDispatch != true)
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
          ],
        ),
      ),
    );
  }
}
