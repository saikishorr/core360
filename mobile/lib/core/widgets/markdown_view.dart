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
  const MarkdownView({super.key, required this.text, this.onWikiLink, this.resolves});

  final String text;
  final void Function(String title)? onWikiLink;

  /// Whether a `[[title]]` points at an existing note (unresolved links are shown dimmed).
  final bool Function(String title)? resolves;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final blocks = kb.parseMarkdown(text);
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
            kb.MdKind.bullet || kb.MdKind.numbered => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 24, child: Text(b.kind == kb.MdKind.bullet ? '•' : '${b.level}.', style: theme.bodyMedium)),
                Expanded(child: Text.rich(_inline(context, b.text), style: theme.bodyMedium)),
              ]),
            kb.MdKind.paragraph => Text.rich(_inline(context, b.text), style: theme.bodyMedium),
          },
        ),
    ]);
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
