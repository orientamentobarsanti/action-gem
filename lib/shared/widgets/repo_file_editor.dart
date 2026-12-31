import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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

class _RepoFileEditorState extends State<RepoFileEditor> {
  late final TextEditingController _controller;
  late String _baselineContent;

  @override
  void initState() {
    super.initState();
    _baselineContent = widget.initialContent;
    _controller = TextEditingController(text: widget.initialContent);
  }

  @override
  void didUpdateWidget(covariant RepoFileEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path ||
        oldWidget.initialContent != widget.initialContent) {
      _baselineContent = widget.initialContent;
      _controller.text = widget.initialContent;
      _controller.selection = const TextSelection.collapsed(offset: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _hasUnsavedChanges => _controller.text != _baselineContent;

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

  Future<void> _copySelection() async {
    final selected = _selectedText();
    if (selected == null) {
      _snack('Seleziona una porzione di testo per copiarla');
      return;
    }
    await Clipboard.setData(ClipboardData(text: selected));
    _snack('Selezione copiata');
  }

  Future<void> _pasteAll() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null) return;
    setState(() {
      _controller.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    });
    _snack('Contenuto incollato (sostituzione totale)');
  }

  Future<void> _pasteAtSelection() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final clip = data?.text;
    if (clip == null) return;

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
    });
    _snack('Incollato alla posizione/selezione');
  }

  Future<void> _download() async {
    if (widget.onDownload != null) {
      await widget.onDownload!(widget.path, _controller.text);
      return;
    }
    await Clipboard.setData(ClipboardData(text: _controller.text));
    _snack('Contenuto copiato negli appunti');
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final lineCount = _controller.text.isEmpty
        ? 1
        : '\n'.allMatches(_controller.text).length + 1;

    return Card(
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
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: const Text('NEW', style: TextStyle(fontSize: 10)),
                  ),
                if (_hasUnsavedChanges)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    backgroundColor: scheme.tertiaryContainer,
                    label: const Text('MOD', style: TextStyle(fontSize: 10)),
                  ),
                IconButton(
                  tooltip: 'Copia selezione',
                  icon: const Icon(Icons.content_copy, size: 18),
                  onPressed: _copySelection,
                ),
                IconButton(
                  tooltip: 'Copia tutto',
                  icon: const Icon(Icons.copy_all, size: 18),
                  onPressed: _copyAll,
                ),
                IconButton(
                  tooltip: 'Incolla alla selezione',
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
          Expanded(
            child: TextField(
              controller: _controller,
              expands: true,
              maxLines: null,
              minLines: null,
              onChanged: (_) => setState(() {}),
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
              'Righe: $lineCount  •  Caratteri: ${_controller.text.length}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}