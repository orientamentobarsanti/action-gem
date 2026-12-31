import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:action_gem/shared/utils/file_downloader.dart';

typedef DownloadFileCallback = Future<void> Function(
  String path,
  String content,
);

class RepoFileEditor extends StatefulWidget {
  final String path;
  final String initialContent;
  final bool isNewFile;
  final bool isSavingDraft;
  final ValueChanged<String> onConfirmDraft;
  final DownloadFileCallback? onDownload;

  const RepoFileEditor({
    super.key,
    required this.path,
    required this.initialContent,
    required this.onConfirmDraft,
    this.isNewFile = false,
    this.isSavingDraft = false,
    this.onDownload,
  });

  @override
  State<RepoFileEditor> createState() => _RepoFileEditorState();
}

class _EditorSnapshot {
  final String text;
  final TextSelection selection;

  const _EditorSnapshot(this.text, this.selection);
}

class _RepoFileEditorState extends State<RepoFileEditor> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;
  late final TextEditingController _searchController;
  late final FocusNode _searchFocusNode;
  late String _baselineContent;

  final List<_EditorSnapshot> _undoStack = <_EditorSnapshot>[];
  final List<_EditorSnapshot> _redoStack = <_EditorSnapshot>[];
  bool _isApplyingHistory = false;
  late _EditorSnapshot _lastCommittedSnapshot;

  bool _showFindBar = false;
  bool _caseSensitive = false;
  List<int> _matchOffsets = <int>[];
  int _currentMatchIndex = -1;

  @override
  void initState() {
    super.initState();
    _baselineContent = widget.initialContent;
    _controller = TextEditingController(text: widget.initialContent);
    _focusNode = FocusNode();
    _searchController = TextEditingController();
    _searchFocusNode = FocusNode();
    _lastCommittedSnapshot = _EditorSnapshot(
      widget.initialContent,
      const TextSelection.collapsed(offset: 0),
    );
  }

  @override
  void didUpdateWidget(covariant RepoFileEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path ||
        oldWidget.initialContent != widget.initialContent) {
      _baselineContent = widget.initialContent;
      _controller.text = widget.initialContent;
      _controller.selection = const TextSelection.collapsed(offset: 0);
      _undoStack.clear();
      _redoStack.clear();
      _lastCommittedSnapshot = _EditorSnapshot(
        widget.initialContent,
        const TextSelection.collapsed(offset: 0),
      );
      _recomputeMatches(selectMatch: false);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  bool get _hasUnsavedChanges => _controller.text != _baselineContent;

  void _recordUndoSnapshot() {
    if (_isApplyingHistory) return;
    if (_lastCommittedSnapshot.text == _controller.text) return;

    _undoStack.add(_lastCommittedSnapshot);
    if (_undoStack.length > 100) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
    _lastCommittedSnapshot = _EditorSnapshot(
      _controller.text,
      _controller.selection,
    );
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    _isApplyingHistory = true;
    try {
      _redoStack.add(
        _EditorSnapshot(_controller.text, _controller.selection),
      );
      final prev = _undoStack.removeLast();
      _controller.value = TextEditingValue(
        text: prev.text,
        selection: prev.selection,
      );
      _lastCommittedSnapshot = prev;
      _recomputeMatches(selectMatch: false);
      setState(() {});
    } finally {
      _isApplyingHistory = false;
    }
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    _isApplyingHistory = true;
    try {
      _undoStack.add(
        _EditorSnapshot(_controller.text, _controller.selection),
      );
      final next = _redoStack.removeLast();
      _controller.value = TextEditingValue(
        text: next.text,
        selection: next.selection,
      );
      _lastCommittedSnapshot = next;
      _recomputeMatches(selectMatch: false);
      setState(() {});
    } finally {
      _isApplyingHistory = false;
    }
  }

  void _selectAll() {
    if (!_focusNode.hasFocus) {
      _focusNode.requestFocus();
    }
    final text = _controller.text;
    _controller.selection =
        TextSelection(baseOffset: 0, extentOffset: text.length);
    setState(() {});
  }

  String? _selectedText() {
    final sel = _controller.selection;
    if (!sel.isValid || sel.isCollapsed) return null;
    final start = sel.start.clamp(0, _controller.text.length);
    final end = sel.end.clamp(0, _controller.text.length);
    if (end <= start) return null;
    return _controller.text.substring(start, end);
  }

  Future<void> _copyAll() async {
    await Clipboard.setData(ClipboardData(text: _controller.text));
    _snack('Copiato tutto il contenuto');
  }

  Future<void> _copySelectionOrAll() async {
    final selected = _selectedText();
    if (selected == null) {
      await _copyAll();
      return;
    }
    await Clipboard.setData(ClipboardData(text: selected));
    _snack('Selezione copiata');
  }

  Future<void> _pasteAll() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null) return;

    _recordUndoSnapshot();
    setState(() {
      _controller.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
      _lastCommittedSnapshot = _EditorSnapshot(
        text,
        TextSelection.collapsed(offset: text.length),
      );
    });
    _recomputeMatches(selectMatch: false);
    _snack('Contenuto incollato (sostituzione totale)');
  }

  Future<void> _pasteAtSelection() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final clip = data?.text;
    if (clip == null) return;

    _recordUndoSnapshot();
    final current = _controller.text;
    final sel = _controller.selection;
    final start =
        sel.isValid ? sel.start.clamp(0, current.length) : current.length;
    final end = sel.isValid ? sel.end.clamp(0, current.length) : current.length;

    final next = current.replaceRange(start, end, clip);
    final caret = start + clip.length;
    setState(() {
      _controller.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: caret),
      );
      _lastCommittedSnapshot = _EditorSnapshot(
        next,
        TextSelection.collapsed(offset: caret),
      );
    });
    _recomputeMatches(selectMatch: false);
    _snack('Incollato alla posizione/selezione');
  }

  Future<void> _download() async {
    if (widget.onDownload != null) {
      await widget.onDownload!(widget.path, _controller.text);
      return;
    }
    try {
      final result = await downloadTextFile(
        path: widget.path,
        content: _controller.text,
      );
      _snack(result ?? 'Download completato');
    } catch (e) {
      _snack('Errore durante il download: $e');
    }
  }

  void _openFindBar() {
    final selected = _selectedText();
    if (selected != null &&
        selected.isNotEmpty &&
        !selected.contains('\n') &&
        _searchController.text.isEmpty) {
      _searchController.text = selected;
      _searchController.selection = TextSelection(
        baseOffset: 0,
        extentOffset: selected.length,
      );
    }

    setState(() {
      _showFindBar = true;
    });
    _recomputeMatches(selectMatch: false);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _searchFocusNode.requestFocus();
      if (_searchController.text.isNotEmpty) {
        _searchController.selection = TextSelection(
          baseOffset: 0,
          extentOffset: _searchController.text.length,
        );
      }
    });
  }

  void _closeFindBar() {
    setState(() {
      _showFindBar = false;
      _matchOffsets = <int>[];
      _currentMatchIndex = -1;
    });
    _focusNode.requestFocus();
  }

  void _recomputeMatches({required bool selectMatch}) {
    final query = _searchController.text;
    if (query.isEmpty) {
      setState(() {
        _matchOffsets = <int>[];
        _currentMatchIndex = -1;
      });
      return;
    }

    final haystack =
        _caseSensitive ? _controller.text : _controller.text.toLowerCase();
    final needle = _caseSensitive ? query : query.toLowerCase();

    final offsets = <int>[];
    var start = 0;
    while (start <= haystack.length - needle.length) {
      final idx = haystack.indexOf(needle, start);
      if (idx == -1) break;
      offsets.add(idx);
      start = idx + (needle.isEmpty ? 1 : needle.length);
    }

    var nextIndex = -1;
    if (offsets.isNotEmpty) {
      final caret =
          _controller.selection.isValid ? _controller.selection.start : 0;
      nextIndex = offsets.indexWhere((o) => o >= caret);
      if (nextIndex == -1) nextIndex = 0;
    }

    setState(() {
      _matchOffsets = offsets;
      _currentMatchIndex = nextIndex;
    });

    if (selectMatch && nextIndex != -1) {
      _applyMatchSelection(nextIndex, focusEditor: false);
    }
  }

  void _findNext() {
    if (_matchOffsets.isEmpty) {
      _recomputeMatches(selectMatch: true);
      return;
    }
    final next = (_currentMatchIndex + 1) % _matchOffsets.length;
    setState(() => _currentMatchIndex = next);
    _applyMatchSelection(next, focusEditor: true);
  }

  void _findPrevious() {
    if (_matchOffsets.isEmpty) {
      _recomputeMatches(selectMatch: true);
      return;
    }
    final prev =
        (_currentMatchIndex - 1 + _matchOffsets.length) % _matchOffsets.length;
    setState(() => _currentMatchIndex = prev);
    _applyMatchSelection(prev, focusEditor: true);
  }

  void _applyMatchSelection(int index, {required bool focusEditor}) {
    final queryLength = _searchController.text.length;
    if (queryLength == 0 || index < 0 || index >= _matchOffsets.length) return;
    final start = _matchOffsets[index];
    final end = (start + queryLength).clamp(0, _controller.text.length);

    if (focusEditor && !_focusNode.hasFocus) {
      _focusNode.requestFocus();
    }
    _controller.selection = TextSelection(baseOffset: start, extentOffset: end);
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Map<ShortcutActivator, Intent> _shortcuts() {
    return <ShortcutActivator, Intent>{
      const SingleActivator(LogicalKeyboardKey.keyA, control: true):
          const _SelectAllIntent(),
      const SingleActivator(LogicalKeyboardKey.keyA, meta: true):
          const _SelectAllIntent(),
      const SingleActivator(LogicalKeyboardKey.keyC, control: true):
          const _CopyIntent(),
      const SingleActivator(LogicalKeyboardKey.keyC, meta: true):
          const _CopyIntent(),
      const SingleActivator(LogicalKeyboardKey.keyF, control: true):
          const _FindIntent(),
      const SingleActivator(LogicalKeyboardKey.keyF, meta: true):
          const _FindIntent(),
      const SingleActivator(LogicalKeyboardKey.keyV, control: true):
          const _PasteIntent(),
      const SingleActivator(LogicalKeyboardKey.keyV, meta: true):
          const _PasteIntent(),
      const SingleActivator(LogicalKeyboardKey.keyY, control: true):
          const _RedoIntent(),
      const SingleActivator(LogicalKeyboardKey.keyY, meta: true):
          const _RedoIntent(),
      const SingleActivator(LogicalKeyboardKey.keyZ, control: true):
          const _UndoIntent(),
      const SingleActivator(LogicalKeyboardKey.keyZ, meta: true):
          const _UndoIntent(),
    };
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final lineCount = _controller.text.isEmpty
        ? 1
        : '\n'.allMatches(_controller.text).length + 1;
    final matchCounter = _searchController.text.isEmpty
        ? ''
        : _matchOffsets.isEmpty
            ? '0/0'
            : '${_currentMatchIndex + 1}/${_matchOffsets.length}';

    return Shortcuts(
      shortcuts: _shortcuts(),
      child: Actions(
        actions: <Type, Action<Intent>>{
          _SelectAllIntent: CallbackAction<_SelectAllIntent>(
            onInvoke: (_) {
              _selectAll();
              return null;
            },
          ),
          _CopyIntent: CallbackAction<_CopyIntent>(
            onInvoke: (_) {
              _copySelectionOrAll();
              return null;
            },
          ),
          _FindIntent: CallbackAction<_FindIntent>(
            onInvoke: (_) {
              _openFindBar();
              return null;
            },
          ),
          _PasteIntent: CallbackAction<_PasteIntent>(
            onInvoke: (_) {
              _pasteAtSelection();
              return null;
            },
          ),
          _UndoIntent: CallbackAction<_UndoIntent>(
            onInvoke: (_) {
              _undo();
              return null;
            },
          ),
          _RedoIntent: CallbackAction<_RedoIntent>(
            onInvoke: (_) {
              _redo();
              return null;
            },
          ),
        },
        child: Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: scheme.outlineVariant),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(12)),
                ),
                child: Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      widget.path,
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    if (widget.isNewFile)
                      const Chip(
                        visualDensity: VisualDensity.compact,
                        label: Text('NEW', style: TextStyle(fontSize: 10)),
                      ),
                    if (_hasUnsavedChanges)
                      Chip(
                        visualDensity: VisualDensity.compact,
                        backgroundColor: scheme.tertiaryContainer,
                        label: const Text('MOD', style: TextStyle(fontSize: 10)),
                      ),
                    IconButton(
                      tooltip: 'Trova (Ctrl+F)',
                      icon: const Icon(Icons.search, size: 18),
                      onPressed: _openFindBar,
                    ),
                    IconButton(
                      tooltip: 'Undo (Ctrl+Z)',
                      icon: const Icon(Icons.undo, size: 18),
                      onPressed: _undoStack.isEmpty ? null : _undo,
                    ),
                    IconButton(
                      tooltip: 'Redo (Ctrl+Y)',
                      icon: const Icon(Icons.redo, size: 18),
                      onPressed: _redoStack.isEmpty ? null : _redo,
                    ),
                    IconButton(
                      tooltip: 'Seleziona tutto (Ctrl+A)',
                      icon: const Icon(Icons.select_all, size: 18),
                      onPressed: _selectAll,
                    ),
                    IconButton(
                      tooltip: 'Copia selezione o tutto (Ctrl+C)',
                      icon: const Icon(Icons.content_copy, size: 18),
                      onPressed: _copySelectionOrAll,
                    ),
                    IconButton(
                      tooltip: 'Incolla alla selezione (Ctrl+V)',
                      icon: const Icon(Icons.input, size: 18),
                      onPressed: _pasteAtSelection,
                    ),
                    IconButton(
                      tooltip: 'Incolla tutto (sostituisci)',
                      icon: const Icon(Icons.paste, size: 18),
                      onPressed: _pasteAll,
                    ),
                    IconButton(
                      tooltip: 'Scarica file',
                      icon: const Icon(Icons.download, size: 18),
                      onPressed: _download,
                    ),
                    FilledButton.tonalIcon(
                      onPressed: widget.isSavingDraft
                          ? null
                          : () {
                              _baselineContent = _controller.text;
                              widget.onConfirmDraft(_controller.text);
                            },
                      icon: const Icon(Icons.check_circle_outline, size: 18),
                      label: const Text('Conferma'),
                    ),
                  ],
                ),
              ),
              if (_showFindBar)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  color: scheme.surfaceContainerHigh,
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _searchController,
                          focusNode: _searchFocusNode,
                          textInputAction: TextInputAction.search,
                          onChanged: (_) => _recomputeMatches(selectMatch: true),
                          onSubmitted: (_) => _findNext(),
                          decoration: const InputDecoration(
                            hintText: 'Cerca nel file...',
                            isDense: true,
                            border: OutlineInputBorder(),
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        matchCounter,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      IconButton(
                        tooltip: 'Maiuscole/minuscole',
                        icon: Icon(
                          Icons.text_fields,
                          size: 18,
                          color: _caseSensitive ? scheme.primary : null,
                        ),
                        onPressed: () {
                          setState(() => _caseSensitive = !_caseSensitive);
                          _recomputeMatches(selectMatch: true);
                        },
                      ),
                      IconButton(
                        tooltip: 'Precedente',
                        icon: const Icon(Icons.keyboard_arrow_up, size: 20),
                        onPressed:
                            _matchOffsets.isEmpty ? null : _findPrevious,
                      ),
                      IconButton(
                        tooltip: 'Successivo',
                        icon: const Icon(Icons.keyboard_arrow_down, size: 20),
                        onPressed: _matchOffsets.isEmpty ? null : _findNext,
                      ),
                      IconButton(
                        tooltip: 'Chiudi ricerca',
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: _closeFindBar,
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: TextField(
                  controller: _controller,
                  focusNode: _focusNode,
                  expands: true,
                  maxLines: null,
                  minLines: null,
                  onChanged: (_) {
                    _recordUndoSnapshot();
                    _recomputeMatches(selectMatch: false);
                    setState(() {});
                  },
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 13,
                    height: 1.45,
                  ),
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.all(12),
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                color: scheme.surfaceContainerLow,
                child: Text(
                  'Righe: $lineCount  •  Caratteri: ${_controller.text.length}  •  Ctrl+A/C/F/V/Y/Z',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SelectAllIntent extends Intent {
  const _SelectAllIntent();
}

class _CopyIntent extends Intent {
  const _CopyIntent();
}

class _FindIntent extends Intent {
  const _FindIntent();
}

class _PasteIntent extends Intent {
  const _PasteIntent();
}

class _UndoIntent extends Intent {
  const _UndoIntent();
}

class _RedoIntent extends Intent {
  const _RedoIntent();
}