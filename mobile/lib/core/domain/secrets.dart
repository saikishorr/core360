/// Spots values that look like credentials in text the user stores (snippets, knowledge notes, error logs) so the app
/// can warn before saving and mask them on screen. Detection is heuristic and runs only on the device.
library;

final class SecretMatch {
  const SecretMatch(this.kind, this.start, this.end);

  final String kind;
  final int start;
  final int end;
}

final List<(String, RegExp, int)> _patterns = [
  ('Private key', RegExp(r'-----BEGIN (?:RSA |EC |OPENSSH |DSA |PGP )?PRIVATE KEY(?: BLOCK)?-----[\s\S]*?(?:-----END[^-]*-----|$)'), 0),
  ('AWS access key', RegExp(r'\b(?:AKIA|ASIA)[0-9A-Z]{16}\b'), 0),
  ('GitHub token', RegExp(r'\b(?:gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,})\b'), 0),
  ('Slack token', RegExp(r'\bxox[abprs]-[A-Za-z0-9-]{10,}\b'), 0),
  ('Stripe key', RegExp(r'\b(?:sk|rk)_(?:live|test)_[A-Za-z0-9]{16,}\b'), 0),
  ('Google API key', RegExp(r'\bAIza[0-9A-Za-z_-]{35}\b'), 0),
  ('JSON web token', RegExp(r'\beyJ[A-Za-z0-9_-]{8,}\.eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\b'), 0),
  ('Bearer token', RegExp(r'\b[Bb]earer\s+([A-Za-z0-9._~+/-]{16,}=*)'), 1),
  ('Connection string password', RegExp(r'(?:Password|Pwd)\s*=\s*([^;\s]{4,})', caseSensitive: false), 1),
  ('URL credentials', RegExp(r'[a-z][a-z0-9+.-]*://[^:/\s@]+:([^@\s/]{3,})@', caseSensitive: false), 1),
  ('Password or key assignment', RegExp(r'''(?:password|passwd|secret|api[_-]?key|access[_-]?token|auth[_-]?token|client[_-]?secret)["']?\s*[:=]\s*["']?([^\s"',;]{6,})''', caseSensitive: false), 1),
];

abstract final class SecretScanner {
  /// Non-overlapping matches, in text order. Only the secret value is covered (not the "password=" label).
  static List<SecretMatch> scan(String text) {
    final found = <SecretMatch>[];
    for (final (kind, re, group) in _patterns) {
      for (final m in re.allMatches(text)) {
        final value = m.group(group);
        if (value == null || value.isEmpty) continue;
        final start = group == 0 ? m.start : m.start + m[0]!.indexOf(value);
        final end = start + value.length;
        if (found.any((f) => start < f.end && end > f.start)) continue;
        found.add(SecretMatch(kind, start, end));
      }
    }
    return found..sort((a, b) => a.start.compareTo(b.start));
  }

  static bool hasSecrets(String? text) => text != null && text.isNotEmpty && scan(text).isNotEmpty;

  /// Kinds found, for a warning message.
  static List<String> kinds(String text) => {for (final m in scan(text)) m.kind}.toList();

  /// Replaces each secret value with bullets, keeping its first two characters as a hint.
  static String mask(String text) {
    final matches = scan(text);
    if (matches.isEmpty) return text;
    final b = StringBuffer();
    var last = 0;
    for (final m in matches) {
      b.write(text.substring(last, m.start));
      final value = text.substring(m.start, m.end);
      b.write(value.length <= 4 ? '••••' : '${value.substring(0, 2)}••••••');
      last = m.end;
    }
    b.write(text.substring(last));
    return b.toString();
  }
}
