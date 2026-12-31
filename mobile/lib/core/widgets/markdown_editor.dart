import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../db/local_store.dart';
import '../domain/markdown_edit.dart';
import '../entities/entity_types.dart';
import '../providers.dart';
import '../theme/tokens.dart';
import '../utils/json.dart';
import 'markdown_view.dart';

/// Text field for Markdown with a formatting bar, a preview and links to other notes. Enter continues a list, Ctrl+B and
/// Ctrl+I format the selection.
class MarkdownField extends ConsumerStatefulWidget {
  const MarkdownField({super.key, required this.label, required this.onChanged, this.initialValue = '', this.minLines = 4, this.maxLines = 24, this.maxLength = 200000, this.compact = false, this.hint, this.helper, this.errorText});

  final String label;
  final String initialValue;
  final ValueChanged<String> onChanged;
  final int minLines;
  final int maxLines;
  final int maxLength;

  /// Shows the formatting bar below the field and only while it is being edited, for forms with several such fields.
  final bool compact;
  final String? hint;
  final String? helper;
  final String? errorText;

  @override
  ConsumerState<MarkdownField> createState() => _MarkdownFieldState();
}

class _MarkdownFieldState extends ConsumerState<MarkdownField> {
  late final _text = TextEditingController(text: widget.initialValue);
  final _focus = FocusNode();
  bool _preview = false;

  @override
  void initState() {
    super.initState();
    if (widget.compact) _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _apply(TextEdit Function(String text, int start, int end) change) {
    final v = _text.value;
    final r = change(v.text, v.selection.start, v.selection.end);
    _text.value = TextEditingValue(text: r.text, selection: TextSelection(baseOffset: r.start, extentOffset: r.end));
    widget.onChanged(r.text);
    _focus.requestFocus();
  }

  Future<void> _link() async {
    final title = await showModalBottomSheet<String>(context: context, isScrollControlled: true, builder: (_) => const _NotePicker());
    if (title != null && mounted) _apply((t, a, b) => MarkdownEdit.insert(t, a, b, '[[$title]]'));
  }

  void _toggle(int index) {
    final next = MarkdownEdit.toggleCheck(_text.text, index);
    _text.text = next;
    widget.onChanged(next);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    void bold() => _apply((t, a, b) => MarkdownEdit.wrap(t, a, b, '**'));
    void italic() => _apply((t, a, b) => MarkdownEdit.wrap(t, a, b, '*'));
    final buttons = <(String, IconData, VoidCallback)>[
      ('Heading', Icons.title_rounded, () => _apply((t, a, b) => MarkdownEdit.prefix(t, a, b, '## '))),
      ('Bold', Icons.format_bold_rounded, bold),
      ('Italic', Icons.format_italic_rounded, italic),
      ('Bullet list', Icons.format_list_bulleted_rounded, () => _apply((t, a, b) => MarkdownEdit.prefix(t, a, b, '- '))),
      ('Checklist', Icons.checklist_rounded, () => _apply((t, a, b) => MarkdownEdit.prefix(t, a, b, '- [ ] '))),
      ('Link to a note', Icons.add_link_rounded, _link),
      ('Code', Icons.code_rounded, () => _apply((t, a, b) => a >= 0 && b > a && t.substring(a, b).contains('\n') ? MarkdownEdit.codeBlock(t, a, b) : MarkdownEdit.wrap(t, a, b, '`'))),
      ('Code block', Icons.data_object_rounded, () => _apply(MarkdownEdit.codeBlock)),
      ('Quote', Icons.format_quote_rounded, () => _apply((t, a, b) => MarkdownEdit.prefix(t, a, b, '> '))),
    ];
    final bar = Row(children: [
      Expanded(
        child: _preview
            ? Text(widget.label, style: Theme.of(context).textTheme.labelLarge)
            : SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [for (final (tip, icon, run) in buttons) IconButton(tooltip: tip, icon: Icon(icon, size: 20), onPressed: run)]),
              ),
      ),
      TextButton.icon(
        onPressed: () => setState(() => _preview = !_preview),
        icon: Icon(_preview ? Icons.edit_outlined : Icons.visibility_outlined, size: 18),
        label: Text(_preview ? 'Edit' : 'Preview'),
      ),
    ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (!widget.compact || _preview) bar,
      // The field stays mounted behind the preview, so the form still validates it.
      Visibility(
        visible: !_preview,
        maintainState: true,
        child: CallbackShortcuts(
          bindings: {const SingleActivator(LogicalKeyboardKey.keyB, control: true): bold, const SingleActivator(LogicalKeyboardKey.keyI, control: true): italic},
          child: TextFormField(
            controller: _text,
            focusNode: _focus,
            minLines: widget.minLines,
            maxLines: widget.maxLines,
            keyboardType: TextInputType.multiline,
            textCapitalization: TextCapitalization.sentences,
            inputFormatters: [_ListContinuation()],
            decoration: InputDecoration(labelText: widget.label, hintText: widget.hint, helperText: widget.helper, helperMaxLines: 2, errorText: widget.errorText, alignLabelWithHint: true),
            onChanged: widget.onChanged,
            validator: (v) => (v?.length ?? 0) > widget.maxLength ? 'Too long' : null,
          ),
        ),
      ),
      if (_preview)
        Container(
          constraints: const BoxConstraints(minHeight: 120),
          padding: const EdgeInsets.all(Spacing.md),
          decoration: BoxDecoration(border: Border.all(color: Theme.of(context).dividerColor), borderRadius: BorderRadius.circular(Radii.md)),
          child: _text.text.trim().isEmpty ? Text('Nothing written yet.', style: Theme.of(context).textTheme.bodySmall) : MarkdownView(text: _text.text, onCheck: _toggle),
        ),
      if (widget.compact && !_preview && _focus.hasFocus) bar,
    ]);
  }
}

class _ListContinuation extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final cursor = newValue.selection.baseOffset;
    if (!newValue.selection.isCollapsed || newValue.text.length != oldValue.text.length + 1) return newValue;
    final next = MarkdownEdit.continueList(newValue.text, cursor);
    return next == null ? newValue : TextEditingValue(text: next.text, selection: TextSelection.collapsed(offset: next.end));
  }
}

class _NotePicker extends ConsumerStatefulWidget {
  const _NotePicker();

  @override
  ConsumerState<_NotePicker> createState() => _NotePickerState();
}

class _NotePickerState extends ConsumerState<_NotePicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final titles = {
      for (final n in <Json>[...?ref.watch(entityListProvider(EntityType.note)).value]..sort((a, b) => b.str('updatedAtUtc').compareTo(a.str('updatedAtUtc'))))
        if (n.str('title').trim().isNotEmpty && n.str('title').toLowerCase().contains(q)) n.str('title').trim(),
    };
    final exact = titles.any((t) => t.toLowerCase() == q);
    final typed = _query.trim().replaceAll(RegExp(r'[\[\]]'), '');
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.6,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Link to a note', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: Spacing.md),
            TextField(autofocus: true, decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Title of the note'), onChanged: (v) => setState(() => _query = v)),
            const SizedBox(height: Spacing.sm),
            Expanded(
              child: ListView(children: [
                if (typed.isNotEmpty && !exact)
                  ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.add_rounded), title: Text('Link to "$typed"'), subtitle: const Text('You can write this note later'), onTap: () => Navigator.pop(context, typed)),
                for (final t in titles.take(60)) ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.sticky_note_2_outlined), title: Text(t), onTap: () => Navigator.pop(context, t)),
                if (titles.isEmpty && typed.isEmpty) const Padding(padding: EdgeInsets.all(Spacing.lg), child: Text('No notes with a title yet. Type a title to link to a note you will write later.')),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
