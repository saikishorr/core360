import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/secrets.dart';
import '../domain/snippets.dart';
import '../theme/tokens.dart';
import 'widgets.dart';

/// Theme-aware colours for highlight tokens (readable in light and dark mode).
Color? tokenColor(TokenKind kind, Brightness b) {
  final dark = b == Brightness.dark;
  return switch (kind) {
    TokenKind.keyword => dark ? const Color(0xFFC4B5FD) : const Color(0xFF6D28D9),
    TokenKind.type => dark ? AppColors.devTealDark : const Color(0xFF0F766E),
    TokenKind.string => dark ? const Color(0xFFFCD34D) : const Color(0xFFB45309),
    TokenKind.number => dark ? const Color(0xFF93C5FD) : const Color(0xFF1D4ED8),
    TokenKind.comment => dark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
    TokenKind.plain => null,
  };
}

TextSpan highlightedSpan(String code, String language, Brightness b, TextStyle base) => TextSpan(
      style: base,
      children: [
        for (final t in highlight(code, language))
          TextSpan(text: t.text, style: TextStyle(color: tokenColor(t.kind, b), fontStyle: t.kind == TokenKind.comment ? FontStyle.italic : null)),
      ],
    );

/// Read-only, syntax-highlighted code with copy and secret masking. Code is displayed only – never executed.
class CodeBlock extends StatefulWidget {
  const CodeBlock({super.key, required this.code, required this.language, this.title, this.maxHeight});

  final String code;
  final String language;
  final String? title;
  final double? maxHeight;

  @override
  State<CodeBlock> createState() => _CodeBlockState();
}

class _CodeBlockState extends State<CodeBlock> {
  bool _reveal = false;

  @override
  Widget build(BuildContext context) {
    final b = Theme.of(context).brightness;
    final hasSecrets = SecretScanner.hasSecrets(widget.code);
    final shown = hasSecrets && !_reveal ? SecretScanner.mask(widget.code) : widget.code;
    final base = TextStyle(fontFamily: 'monospace', fontSize: 13, height: 1.4, color: Theme.of(context).colorScheme.onSurface);
    final code = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.all(Spacing.md),
      child: SelectableText.rich(highlightedSpan(shown, widget.language, b, base)),
    );
    return Container(
      decoration: BoxDecoration(
        color: b == Brightness.dark ? const Color(0xFF0B1220) : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(Radii.md),
        border: Border.all(color: context.borderColor),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Spacing.md, 2, 2, 0),
          child: Row(children: [
            Expanded(
              child: Text(widget.title ?? snippetLanguageLabels[languageFor(widget.language)] ?? widget.language,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(color: context.mutedText), overflow: TextOverflow.ellipsis),
            ),
            if (hasSecrets)
              TextButton.icon(
                onPressed: () => setState(() => _reveal = !_reveal),
                icon: Icon(_reveal ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 16),
                label: Text(_reveal ? 'Hide secrets' : 'Secrets hidden'),
                style: TextButton.styleFrom(foregroundColor: AppColors.warning, visualDensity: VisualDensity.compact),
              ),
            IconButton(
              tooltip: 'Copy',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.copy_rounded, size: 18),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: widget.code));
                if (context.mounted) showSnack(context, hasSecrets ? 'Copied – it contains a secret, paste with care' : 'Copied');
              },
            ),
          ]),
        ),
        if (widget.maxHeight == null) code else ConstrainedBox(constraints: BoxConstraints(maxHeight: widget.maxHeight!), child: SingleChildScrollView(child: code)),
      ]),
    );
  }
}

/// Banner shown in editors/viewers when stored text looks like it contains credentials.
class SecretWarning extends StatelessWidget {
  const SecretWarning({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final kinds = SecretScanner.kinds(text);
    if (kinds.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: Spacing.sm),
      padding: const EdgeInsets.all(Spacing.md),
      decoration: BoxDecoration(color: AppColors.warning.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(Radii.md)),
      child: Row(children: [
        const Icon(Icons.key_off_outlined, color: AppColors.warning),
        const SizedBox(width: Spacing.sm),
        Expanded(child: Text('Looks like this contains a secret (${kinds.join(', ')}). It is masked on screen – consider removing it.')),
      ]),
    );
  }
}
