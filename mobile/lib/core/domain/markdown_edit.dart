import 'dart:math' as math;

/// Text and its selection.
typedef TextEdit = ({String text, int start, int end});

/// What the buttons and the Enter key of the Markdown editor do to the text.
abstract final class MarkdownEdit {
  static final _list = RegExp(r'^(\s*)([-*+] \[[ xX]\] |[-*+] |(\d{1,4})([.)]) |> )');

  /// Puts [mark] around the selection, or removes it when it is already there.
  static TextEdit wrap(String text, int start, int end, String mark) {
    final (a, b) = _range(text, start, end);
    final selected = text.substring(a, b);
    final n = mark.length;
    if (selected.length >= 2 * n && selected.startsWith(mark) && selected.endsWith(mark)) {
      return (text: text.replaceRange(a, b, selected.substring(n, selected.length - n)), start: a, end: b - 2 * n);
    }
    if (a >= n && b + n <= text.length && text.substring(a - n, a) == mark && text.substring(b, b + n) == mark) {
      return (text: text.replaceRange(a - n, b + n, selected), start: a - n, end: b - n);
    }
    return (text: text.replaceRange(a, b, '$mark$selected$mark'), start: a + n, end: b + n);
  }

  /// Starts every selected line with [prefix] ("- ", "- [ ] ", "> ", "# "), or removes it when all of them have it.
  /// Another list mark is replaced.
  static TextEdit prefix(String text, int start, int end, String prefix) {
    final (a, b) = _range(text, start, end);
    final from = a == 0 ? 0 : text.lastIndexOf('\n', a - 1) + 1;
    final next = text.indexOf('\n', b);
    final to = next < 0 ? text.length : next;
    final lines = text.substring(from, to).split('\n');
    final remove = lines.every((l) => l.trimLeft().startsWith(prefix));
    final changed = [
      for (final l in lines)
        () {
          final indent = l.substring(0, l.length - l.trimLeft().length);
          final body = l.trimLeft();
          if (remove) return '$indent${body.substring(prefix.length)}';
          return '$indent$prefix${body.replaceFirst(prefix.startsWith('#') ? RegExp(r'^#{1,6} ') : RegExp(r'^([-*+] \[[ xX]\] |[-*+] |\d{1,4}[.)] |> )'), '')}';
        }(),
    ].join('\n');
    final shift = changed.length - (to - from);
    return (text: text.replaceRange(from, to, changed), start: a == b ? math.max(from, b + shift) : from, end: math.max(from, a == b ? b + shift : from + changed.length));
  }

  /// Puts the selection into a code block of its own.
  static TextEdit codeBlock(String text, int start, int end) {
    final (a, b) = _range(text, start, end);
    final before = a > 0 && text[a - 1] != '\n' ? '\n```\n' : '```\n';
    final after = b < text.length && text[b] != '\n' ? '\n```\n' : '\n```';
    final selected = text.substring(a, b);
    return (text: text.replaceRange(a, b, '$before$selected$after'), start: a + before.length, end: a + before.length + selected.length);
  }

  static TextEdit insert(String text, int start, int end, String value) {
    final (a, b) = _range(text, start, end);
    return (text: text.replaceRange(a, b, value), start: a + value.length, end: a + value.length);
  }

  /// After Enter at the end of a list item: starts the next item, or ends the list when the item was empty. [text] already
  /// contains the new line break at [cursor] − 1. Null when nothing has to be added.
  static TextEdit? continueList(String text, int cursor) {
    if (cursor < 1 || cursor > text.length || text[cursor - 1] != '\n') return null;
    final from = cursor < 2 ? 0 : text.lastIndexOf('\n', cursor - 2) + 1;
    final line = text.substring(from, cursor - 1);
    final m = _list.firstMatch(line);
    if (m == null || _inCode(text, from)) return null;
    if (line.substring(m.end).trim().isEmpty) return (text: text.replaceRange(from, cursor, ''), start: from, end: from);
    final number = int.tryParse(m[3] ?? '');
    final mark = number != null ? '${number + 1}${m[4]} ' : m[2]!.replaceFirst(RegExp(r'\[[xX]\]'), '[ ]');
    return insert(text, cursor, cursor, '${m[1]}$mark');
  }

  /// The text with the check mark of checklist item number [index] turned over. Items inside code blocks do not count.
  static String toggleCheck(String text, int index) {
    var seen = 0;
    var code = false;
    final lines = text.split('\n');
    for (var i = 0; i < lines.length; i++) {
      final trimmed = lines[i].trimLeft();
      if (trimmed.startsWith('```')) code = !code;
      final m = RegExp(r'^([-*+]\s+\[)([ xX])(\])').firstMatch(trimmed);
      if (code || m == null) continue;
      if (seen++ != index) continue;
      final at = lines[i].length - trimmed.length + m[1]!.length;
      lines[i] = lines[i].replaceRange(at, at + 1, m[2] == ' ' ? 'x' : ' ');
      return lines.join('\n');
    }
    return text;
  }

  static bool _inCode(String text, int at) => '\n${text.substring(0, at)}'.split('\n```').length.isEven;

  static (int, int) _range(String text, int start, int end) {
    // A field that never had the focus has no selection: work at the end of the text.
    final a = start < 0 ? text.length : math.min(start, text.length), b = end < 0 ? text.length : math.min(end, text.length);
    return a <= b ? (a, b) : (b, a);
  }
}
