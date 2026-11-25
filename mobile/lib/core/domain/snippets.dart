/// Snippet languages and a small, dependency-free syntax highlighter. Snippets are inert text: nothing here (or
/// anywhere in Core360) evaluates or runs them.
library;

const snippetLanguages = ['csharp', 'php', 'javascript', 'typescript', 'sql', 'python', 'dart', 'html', 'css', 'java', 'bash', 'powershell', 'json', 'yaml', 'text'];
const snippetLanguageLabels = {
  'csharp': 'C#',
  'php': 'PHP',
  'javascript': 'JavaScript',
  'typescript': 'TypeScript',
  'sql': 'SQL',
  'python': 'Python',
  'dart': 'Dart',
  'html': 'HTML',
  'css': 'CSS',
  'java': 'Java',
  'bash': 'Bash',
  'powershell': 'PowerShell',
  'json': 'JSON',
  'yaml': 'YAML',
  'text': 'Plain text',
};

/// Maps Markdown fence names and file extensions to a language key.
String languageFor(String? hint) {
  final h = (hint ?? '').trim().toLowerCase();
  const aliases = {
    'cs': 'csharp', 'c#': 'csharp', 'js': 'javascript', 'jsx': 'javascript', 'mjs': 'javascript', 'ts': 'typescript', 'tsx': 'typescript',
    'py': 'python', 'sh': 'bash', 'shell': 'bash', 'zsh': 'bash', 'ps1': 'powershell', 'ps': 'powershell', 'pwsh': 'powershell',
    'htm': 'html', 'xml': 'html', 'yml': 'yaml', 'psql': 'sql', 'postgres': 'sql', 'mysql': 'sql', 'tsql': 'sql', 'scss': 'css',
  };
  if (snippetLanguages.contains(h)) return h;
  if (aliases[h] != null) return aliases[h]!;
  final dot = h.lastIndexOf('.');
  if (dot >= 0 && dot < h.length - 1) return languageFor(h.substring(dot + 1));
  return 'text';
}

enum TokenKind { plain, keyword, type, string, number, comment }

final class Token {
  const Token(this.text, this.kind);

  final String text;
  final TokenKind kind;

  @override
  String toString() => '${kind.name}:$text';
}

const _cLike = {
  'abstract', 'as', 'async', 'await', 'break', 'case', 'catch', 'class', 'const', 'continue', 'default', 'do', 'else', 'enum', 'export', 'extends', 'false', 'final',
  'finally', 'for', 'foreach', 'function', 'if', 'implements', 'import', 'in', 'interface', 'is', 'let', 'new', 'null', 'override', 'private', 'protected', 'public',
  'return', 'static', 'super', 'switch', 'this', 'throw', 'true', 'try', 'typeof', 'var', 'void', 'while', 'yield',
};

final Map<String, Set<String>> _keywords = {
  'csharp': {..._cLike, 'using', 'namespace', 'readonly', 'sealed', 'record', 'struct', 'get', 'set', 'init', 'internal', 'virtual', 'out', 'ref', 'params', 'where', 'select', 'from', 'string', 'int', 'long', 'bool', 'decimal', 'double', 'object', 'Task', 'required'},
  'java': {..._cLike, 'package', 'throws', 'synchronized', 'int', 'long', 'boolean', 'double', 'char'},
  'javascript': {..._cLike, 'of', 'undefined', 'delete', 'instanceof', 'from'},
  'typescript': {..._cLike, 'of', 'undefined', 'type', 'readonly', 'keyof', 'from', 'string', 'number', 'boolean', 'any', 'unknown', 'never', 'declare', 'namespace'},
  'dart': {..._cLike, 'late', 'required', 'sealed', 'base', 'mixin', 'with', 'part', 'library', 'show', 'hide', 'get', 'set', 'factory', 'extension', 'on', 'dynamic', 'int', 'double', 'bool', 'String', 'Future', 'Stream'},
  'php': {..._cLike, 'echo', 'elseif', 'endif', 'namespace', 'use', 'fn', 'match', 'array', 'require', 'require_once', 'include'},
  'python': {'and', 'as', 'assert', 'async', 'await', 'break', 'class', 'continue', 'def', 'del', 'elif', 'else', 'except', 'False', 'finally', 'for', 'from', 'global', 'if', 'import', 'in', 'is', 'lambda', 'None', 'nonlocal', 'not', 'or', 'pass', 'raise', 'return', 'True', 'try', 'while', 'with', 'yield', 'self'},
  'sql': {'select', 'from', 'where', 'and', 'or', 'not', 'insert', 'into', 'values', 'update', 'set', 'delete', 'create', 'table', 'alter', 'drop', 'index', 'join', 'left', 'right', 'inner', 'outer', 'on', 'group', 'by', 'order', 'having', 'limit', 'offset', 'as', 'distinct', 'null', 'is', 'in', 'exists', 'case', 'when', 'then', 'else', 'end', 'primary', 'key', 'foreign', 'references', 'union', 'all', 'with', 'returning', 'begin', 'commit', 'rollback', 'procedure', 'function', 'view', 'default', 'like', 'between', 'count', 'sum', 'avg', 'min', 'max', 'varchar', 'int', 'bigint', 'text', 'boolean', 'timestamp', 'uuid'},
  'bash': {'if', 'then', 'else', 'elif', 'fi', 'for', 'while', 'do', 'done', 'case', 'esac', 'function', 'in', 'return', 'export', 'local', 'echo', 'exit', 'set', 'unset', 'source', 'sudo', 'cd'},
  'powershell': {'if', 'else', 'elseif', 'foreach', 'for', 'while', 'do', 'switch', 'function', 'param', 'return', 'try', 'catch', 'finally', 'throw', 'begin', 'process', 'end', 'in', 'true', 'false', 'null'},
  'css': {'important', 'media', 'import', 'keyframes', 'root', 'hover', 'focus', 'before', 'after'},
  'json': {'true', 'false', 'null'},
  'yaml': {'true', 'false', 'null', 'yes', 'no'},
  'html': {},
  'text': {},
};

/// Splits [code] into highlight tokens. Unknown languages come back as one plain token.
List<Token> highlight(String code, String language) {
  final lang = languageFor(language);
  if (lang == 'text' || code.isEmpty) return [Token(code, TokenKind.plain)];
  final keywords = _keywords[lang] ?? const <String>{};
  final caseInsensitive = lang == 'sql' || lang == 'powershell';
  final lineComments = switch (lang) {
    'python' || 'bash' || 'yaml' || 'powershell' => ['#'],
    'sql' => ['--'],
    'php' => ['//', '#'],
    'css' || 'html' || 'json' => <String>[],
    _ => ['//'],
  };
  final blockComments = switch (lang) {
    'html' => [('<!--', '-->')],
    'powershell' => [('<#', '#>')],
    'python' || 'bash' || 'yaml' || 'json' => <(String, String)>[],
    _ => [('/*', '*/')],
  };
  final quotes = switch (lang) {
    'javascript' || 'typescript' => const ['"', "'", '`'],
    'json' => const ['"'],
    _ => const ['"', "'"],
  };

  final out = <Token>[];
  final plain = StringBuffer();
  void flush() {
    if (plain.isNotEmpty) {
      out.add(Token(plain.toString(), TokenKind.plain));
      plain.clear();
    }
  }

  void emit(String text, TokenKind kind) {
    flush();
    out.add(Token(text, kind));
  }

  bool isIdentStart(int c) => (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95;
  bool isIdent(int c) => isIdentStart(c) || (c >= 48 && c <= 57) || (lang == 'css' && c == 45);
  bool isDigit(int c) => c >= 48 && c <= 57;

  var i = 0;
  outer:
  while (i < code.length) {
    for (final (open, close) in blockComments) {
      if (code.startsWith(open, i)) {
        final end = code.indexOf(close, i + open.length);
        final stop = end < 0 ? code.length : end + close.length;
        emit(code.substring(i, stop), TokenKind.comment);
        i = stop;
        continue outer;
      }
    }
    for (final lc in lineComments) {
      if (code.startsWith(lc, i)) {
        final end = code.indexOf('\n', i);
        final stop = end < 0 ? code.length : end;
        emit(code.substring(i, stop), TokenKind.comment);
        i = stop;
        continue outer;
      }
    }
    final ch = code[i];
    if (quotes.contains(ch)) {
      var j = i + 1;
      while (j < code.length) {
        final cj = code[j];
        if (cj == '\\' && lang != 'sql') {
          j += 2;
          continue;
        }
        if (cj == ch) {
          j++;
          break;
        }
        if (cj == '\n' && ch != '`') break; // unterminated: stop at the end of the line
        j++;
      }
      final stop = j > code.length ? code.length : j;
      emit(code.substring(i, stop), TokenKind.string);
      i = stop;
      continue;
    }
    final c = code.codeUnitAt(i);
    if (lang == 'html' && ch == '<') {
      final m = RegExp(r'</?[A-Za-z][\w-]*').matchAsPrefix(code, i);
      if (m != null) {
        emit(m[0]!, TokenKind.keyword);
        i = m.end;
        continue;
      }
    }
    if ((lang == 'bash' || lang == 'powershell' || lang == 'php') && ch == r'$') {
      final m = RegExp(r'\$\{?[A-Za-z_][\w:]*\}?').matchAsPrefix(code, i);
      if (m != null) {
        emit(m[0]!, TokenKind.type);
        i = m.end;
        continue;
      }
    }
    final prevIsIdent = i > 0 && isIdent(code.codeUnitAt(i - 1));
    if (isDigit(c) && !prevIsIdent) {
      final m = RegExp(r'0[xX][0-9a-fA-F]+|\d[\d_]*(\.\d+)?([eE][+-]?\d+)?').matchAsPrefix(code, i)!;
      emit(m[0]!, TokenKind.number);
      i = m.end;
      continue;
    }
    if (isIdentStart(c) && !prevIsIdent) {
      var j = i + 1;
      while (j < code.length && isIdent(code.codeUnitAt(j))) {
        j++;
      }
      final word = code.substring(i, j);
      final isKeyword = caseInsensitive ? keywords.contains(word.toLowerCase()) : keywords.contains(word);
      if (isKeyword) {
        emit(word, TokenKind.keyword);
      } else if (lang != 'sql' && lang != 'css' && lang != 'yaml' && c >= 65 && c <= 90) {
        emit(word, TokenKind.type);
      } else {
        plain.write(word);
      }
      i = j;
      continue;
    }
    plain.write(ch);
    i++;
  }
  flush();
  return out;
}
