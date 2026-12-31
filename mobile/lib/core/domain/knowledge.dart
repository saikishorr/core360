import '../db/local_store.dart';
import '../utils/json.dart';

/// Knowledge-base helpers: `[[Note title]]` cross-references and backlinks, plus a small Markdown block parser used by
/// the in-app renderer (headings, lists, quotes, fenced code, paragraphs).
abstract final class Knowledge {
  static final _wiki = RegExp(r'\[\[([^\[\]\n]{1,200})\]\]');

  /// Titles referenced with `[[…]]`, in order of first appearance, without duplicates (case-insensitive).
  static List<String> links(String content) {
    final seen = <String>{};
    return [
      for (final m in _wiki.allMatches(content))
        if (seen.add(m[1]!.trim().toLowerCase())) m[1]!.trim(),
    ];
  }

  /// Resolves a `[[title]]` reference to a note (exact title, case-insensitive; newest wins on duplicates).
  static Json? resolve(Iterable<Json> notes, String title) {
    final t = title.trim().toLowerCase();
    final matches = notes.where((n) => n.str('title').trim().toLowerCase() == t).toList()..sort((a, b) => b.str('updatedAtUtc').compareTo(a.str('updatedAtUtc')));
    return matches.firstOrNull;
  }

  /// Notes that link to [note] with `[[its title]]`.
  static List<Json> backlinks(Iterable<Json> notes, Json note) {
    final title = note.str('title').trim().toLowerCase();
    if (title.isEmpty) return const [];
    return notes.where((n) => n['id'] != note['id'] && links(n.str('content')).any((l) => l.toLowerCase() == title)).toList();
  }
}

enum MdKind { heading, bullet, numbered, check, quote, code, paragraph, rule, table }

final class MdBlock {
  const MdBlock(this.kind, this.text, {this.level = 0, this.language = '', this.indent = 0});

  final MdKind kind;
  final String text;

  /// Heading level (1-3), list item number, or 1 for a checked checklist item.
  final int level;
  final String language;

  /// Nesting of a list item, from 0.
  final int indent;

  /// Cells of a table, row by row. The first row is the heading.
  List<List<String>> get cells => [for (final row in text.split('\n')) [for (final c in row.split('|')) c.trim()]];

  @override
  String toString() => '${kind.name}${level == 0 ? '' : level}${language.isEmpty ? '' : '[$language]'}:$text';
}

List<MdBlock> parseMarkdown(String source) {
  final lines = source.replaceAll('\r\n', '\n').split('\n');
  final out = <MdBlock>[];
  final para = <String>[];
  void flush() {
    if (para.isNotEmpty) {
      out.add(MdBlock(MdKind.paragraph, para.join(' ')));
      para.clear();
    }
  }

  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final trimmed = line.trimLeft();
    if (trimmed.startsWith('```')) {
      flush();
      final lang = trimmed.substring(3).trim();
      final body = <String>[];
      i++;
      while (i < lines.length && !lines[i].trimLeft().startsWith('```')) {
        body.add(lines[i]);
        i++;
      }
      out.add(MdBlock(MdKind.code, body.join('\n'), language: lang));
      continue;
    }
    if (trimmed.isEmpty) {
      flush();
      continue;
    }
    final heading = RegExp(r'^(#{1,6})\s+(.*)$').firstMatch(trimmed);
    if (heading != null) {
      flush();
      out.add(MdBlock(MdKind.heading, heading[2]!.trim(), level: heading[1]!.length.clamp(1, 3)));
      continue;
    }
    if (RegExp(r'^(-{3,}|\*{3,}|_{3,})$').hasMatch(trimmed)) {
      flush();
      out.add(const MdBlock(MdKind.rule, ''));
      continue;
    }
    final indent = ((line.length - trimmed.length) ~/ 2).clamp(0, 4);
    final check = RegExp(r'^[-*+]\s+\[([ xX])\]\s+(.*)$').firstMatch(trimmed);
    if (check != null) {
      flush();
      out.add(MdBlock(MdKind.check, check[2]!, level: check[1] == ' ' ? 0 : 1, indent: indent));
      continue;
    }
    final bullet = RegExp(r'^[-*+]\s+(.*)$').firstMatch(trimmed);
    if (bullet != null) {
      flush();
      out.add(MdBlock(MdKind.bullet, bullet[1]!, indent: indent));
      continue;
    }
    // A table needs its heading row and the line of dashes below it.
    if (trimmed.startsWith('|') && i + 1 < lines.length && RegExp(r'^\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)*\|?$').hasMatch(lines[i + 1].trim()) && lines[i + 1].contains('-')) {
      flush();
      String row(String l) => l.trim().replaceFirst(RegExp(r'^\|'), '').replaceFirst(RegExp(r'\|$'), '');
      final rows = [row(line)];
      i += 2;
      while (i < lines.length && lines[i].trimLeft().startsWith('|')) {
        rows.add(row(lines[i]));
        i++;
      }
      i--;
      out.add(MdBlock(MdKind.table, rows.join('\n')));
      continue;
    }
    final numbered = RegExp(r'^(\d{1,4})[.)]\s+(.*)$').firstMatch(trimmed);
    if (numbered != null) {
      flush();
      out.add(MdBlock(MdKind.numbered, numbered[2]!, level: int.parse(numbered[1]!), indent: indent));
      continue;
    }
    if (trimmed.startsWith('>')) {
      flush();
      out.add(MdBlock(MdKind.quote, trimmed.substring(1).trim()));
      continue;
    }
    para.add(trimmed);
  }
  flush();
  return out;
}

enum InlineKind { text, bold, italic, code, link, wiki }

final class InlineSpan {
  const InlineSpan(this.kind, this.text, [this.target]);

  final InlineKind kind;
  final String text;
  final String? target;

  @override
  String toString() => '${kind.name}:$text${target == null ? '' : '→$target'}';
}

final _inline = RegExp(r'`([^`]+)`|\[\[([^\[\]\n]+)\]\]|\[([^\]]+)\]\(([^)\s]+)\)|\*\*([^*]+)\*\*|\*([^*\s][^*]*)\*|_([^_\s][^_]*)_');

List<InlineSpan> parseInline(String text) {
  final out = <InlineSpan>[];
  var last = 0;
  for (final m in _inline.allMatches(text)) {
    if (m.start > last) out.add(InlineSpan(InlineKind.text, text.substring(last, m.start)));
    if (m[1] != null) {
      out.add(InlineSpan(InlineKind.code, m[1]!));
    } else if (m[2] != null) {
      out.add(InlineSpan(InlineKind.wiki, m[2]!.trim(), m[2]!.trim()));
    } else if (m[3] != null) {
      out.add(InlineSpan(InlineKind.link, m[3]!, m[4]));
    } else if (m[5] != null) {
      out.add(InlineSpan(InlineKind.bold, m[5]!));
    } else {
      out.add(InlineSpan(InlineKind.italic, m[6] ?? m[7]!));
    }
    last = m.end;
  }
  if (last < text.length) out.add(InlineSpan(InlineKind.text, text.substring(last)));
  return out;
}
