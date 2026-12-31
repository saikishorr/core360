import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/knowledge.dart' as kb;
import '../domain/secrets.dart';
import '../theme/tokens.dart';
import 'code_view.dart';
import 'widgets.dart';

/// Renders the Markdown subset used by notes and the knowledge base. Links are copied (no browser dependency);
/// `[[Note title]]` links call [onWikiLink]. Secrets in prose are masked like in code blocks.
class MarkdownView extends StatelessWidget {
  const MarkdownView({super.key, required this.text, this.onWikiLink, this.resolves, this.onCheck});

  final String text;
  final void Function(String title)? onWikiLink;

  /// Whether a `[[title]]` points at an existing note (unresolved links are shown dimmed).
  final bool Function(String title)? resolves;

  /// Called with the number of the checklist item that was tapped; see MarkdownEdit.toggleCheck.
  final void Function(int index)? onCheck;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final blocks = kb.parseMarkdown(text);
    final checks = blocks.where((b) => b.kind == kb.MdKind.check).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final b in blocks)
        Padding(
          padding: const EdgeInsets.only(bottom: Spacing.sm),
          child: switch (b.kind) {
            kb.MdKind.heading => Text.rich(_inline(context, b.text), style: b.level == 1 ? theme.titleLarge : b.level == 2 ? theme.titleMedium : theme.titleSmall),
            kb.MdKind.code => CodeBlock(code: b.text, language: b.language.isEmpty ? 'text' : b.language),
            kb.MdKind.rule => const Divider(),
            kb.MdKind.quote => Container(
                padding: const EdgeInsets.only(left: Spacing.md),
                decoration: BoxDecoration(border: Border(left: BorderSide(color: context.accentOf(AppModule.dev), width: 3))),
                child: Text.rich(_inline(context, b.text), style: theme.bodyMedium?.copyWith(color: context.mutedText)),
              ),
            kb.MdKind.bullet || kb.MdKind.numbered => Padding(
                padding: EdgeInsets.only(left: b.indent * 20),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 24, child: Text(b.kind == kb.MdKind.bullet ? '•' : '${b.level}.', style: theme.bodyMedium)),
                  Expanded(child: Text.rich(_inline(context, b.text), style: theme.bodyMedium)),
                ]),
              ),
            kb.MdKind.check => _CheckLine(
                done: b.level == 1,
                indent: b.indent,
                onTap: onCheck == null ? null : () => onCheck!(checks.indexWhere((c) => identical(c, b))),
                child: Text.rich(_inline(context, b.text), style: theme.bodyMedium?.copyWith(color: b.level == 1 ? context.mutedText : null)),
              ),
            kb.MdKind.table => _table(context, b.cells),
            kb.MdKind.paragraph => Text.rich(_inline(context, b.text), style: theme.bodyMedium),
          },
        ),
    ]);
  }

  Widget _table(BuildContext context, List<List<String>> rows) {
    final columns = rows.first.length;
    final line = BorderSide(color: Theme.of(context).dividerColor);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        defaultColumnWidth: const IntrinsicColumnWidth(),
        border: TableBorder(horizontalInside: line, top: line, bottom: line),
        children: [
          for (final (i, r) in rows.indexed)
            TableRow(children: [
              for (var c = 0; c < columns; c++)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Spacing.md, vertical: Spacing.sm),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 320),
                    child: Text.rich(_inline(context, c < r.length ? r[c] : ''), style: i == 0 ? Theme.of(context).textTheme.labelLarge : Theme.of(context).textTheme.bodyMedium),
                  ),
                ),
            ]),
        ],
      ),
    );
  }

  TextSpan _inline(BuildContext context, String text) {
    final accent = context.accentOf(AppModule.dev);
    return TextSpan(children: [
      for (final s in kb.parseInline(SecretScanner.mask(text)))
        switch (s.kind) {
          kb.InlineKind.text => TextSpan(text: s.text),
          kb.InlineKind.bold => TextSpan(text: s.text, style: const TextStyle(fontWeight: FontWeight.w700)),
          kb.InlineKind.italic => TextSpan(text: s.text, style: const TextStyle(fontStyle: FontStyle.italic)),
          kb.InlineKind.code => TextSpan(
              text: s.text,
              style: TextStyle(fontFamily: 'monospace', backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest, fontSize: 13),
            ),
          kb.InlineKind.link => TextSpan(
              text: s.text,
              style: TextStyle(color: accent, decoration: TextDecoration.underline),
              recognizer: TapGestureRecognizer()
                ..onTap = () async {
                  await Clipboard.setData(ClipboardData(text: s.target ?? ''));
                  if (context.mounted) showSnack(context, 'Link copied');
                },
            ),
          kb.InlineKind.wiki => TextSpan(
              text: s.text,
              style: TextStyle(
                color: resolves?.call(s.text) == false ? context.mutedText : accent,
                fontWeight: FontWeight.w600,
                decoration: resolves?.call(s.text) == false ? TextDecoration.lineThrough : null,
              ),
              recognizer: onWikiLink == null ? null : (TapGestureRecognizer()..onTap = () => onWikiLink!(s.text)),
            ),
        },
    ]);
  }
}

class _CheckLine extends StatelessWidget {
  const _CheckLine({required this.done, required this.indent, required this.child, this.onTap});

  final bool done;
  final int indent;
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final icon = Icon(done ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded, size: 20, color: done ? Theme.of(context).colorScheme.primary : context.mutedText);
    final line = ConstrainedBox(
      constraints: BoxConstraints(minHeight: onTap == null ? 0 : 48),
      child: Row(children: [icon, const SizedBox(width: Spacing.sm), Expanded(child: child)]),
    );
    return Padding(
      padding: EdgeInsets.only(left: indent * 20),
      child: MergeSemantics(child: Semantics(checked: done, child: onTap == null ? line : InkWell(borderRadius: Radii.chip, onTap: onTap, child: line))),
    );
  }
}
