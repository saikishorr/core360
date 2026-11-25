import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';

/// Database documentation helpers: a CREATE TABLE parser (documentation import – nothing is executed), schema Markdown
/// export and backup status.

const databaseEngines = ['postgreSql', 'mySql', 'mariaDb', 'sqlServer', 'sqlite', 'oracle', 'mongoDb', 'redis', 'other'];
const databaseEngineLabels = {
  'postgreSql': 'PostgreSQL',
  'mySql': 'MySQL',
  'mariaDb': 'MariaDB',
  'sqlServer': 'SQL Server',
  'sqlite': 'SQLite',
  'oracle': 'Oracle',
  'mongoDb': 'MongoDB',
  'redis': 'Redis',
  'other': 'Other',
};
const savedQueryKinds = ['query', 'view', 'procedure', 'function', 'trigger', 'migration', 'script'];
const dbChangeKinds = ['migration', 'backup', 'restore'];
const dbChangeStatuses = ['planned', 'succeeded', 'failed'];

final class ParsedColumn {
  const ParsedColumn(this.name, this.type, {this.nullable = true, this.primaryKey = false, this.unique = false, this.defaultValue, this.refTable, this.refColumn});

  final String name;
  final String type;
  final bool nullable;
  final bool primaryKey;
  final bool unique;
  final String? defaultValue;
  final String? refTable;
  final String? refColumn;

  ParsedColumn copyWith({bool? nullable, bool? primaryKey, bool? unique, String? refTable, String? refColumn}) => ParsedColumn(name, type,
      nullable: nullable ?? this.nullable, primaryKey: primaryKey ?? this.primaryKey, unique: unique ?? this.unique, defaultValue: defaultValue, refTable: refTable ?? this.refTable, refColumn: refColumn ?? this.refColumn);

  @override
  String toString() => '$name $type${primaryKey ? ' PK' : ''}${nullable ? '' : ' NN'}${unique ? ' UQ' : ''}${defaultValue == null ? '' : ' =$defaultValue'}${refTable == null ? '' : ' →$refTable.${refColumn ?? ''}'}';
}

final class ParsedTable {
  const ParsedTable(this.schema, this.name, this.columns);

  final String? schema;
  final String name;
  final List<ParsedColumn> columns;
}

String _unquote(String s) {
  final t = s.trim();
  if (t.length >= 2 && ((t.startsWith('"') && t.endsWith('"')) || (t.startsWith('`') && t.endsWith('`')) || (t.startsWith('[') && t.endsWith(']')))) return t.substring(1, t.length - 1);
  return t;
}

(String?, String) _qualified(String s) {
  final parts = RegExp(r'"[^"]+"|`[^`]+`|\[[^\]]+\]|[^.\s]+').allMatches(s.trim()).map((m) => _unquote(m[0]!)).toList();
  return parts.length >= 2 ? (parts[parts.length - 2], parts.last) : (null, parts.isEmpty ? s.trim() : parts.first);
}

List<String> _splitTopLevel(String body) {
  final out = <String>[];
  var depth = 0, start = 0;
  String? quote;
  for (var i = 0; i < body.length; i++) {
    final c = body[i];
    if (quote != null) {
      if (c == quote) quote = null;
      continue;
    }
    if (c == "'" || c == '"' || c == '`') {
      quote = c;
    } else if (c == '(') {
      depth++;
    } else if (c == ')') {
      depth--;
    } else if (c == ',' && depth == 0) {
      out.add(body.substring(start, i).trim());
      start = i + 1;
    }
  }
  out.add(body.substring(start).trim());
  return out.where((s) => s.isNotEmpty).toList();
}

List<String> _names(String list) => list.split(',').map(_unquote).where((s) => s.isNotEmpty).toList();

/// Parses `CREATE TABLE` statements (PostgreSQL / MySQL / SQL Server / SQLite flavours) into tables and columns,
/// including column and table-level PRIMARY KEY, UNIQUE, NOT NULL, DEFAULT and FOREIGN KEY … REFERENCES.
List<ParsedTable> parseCreateTables(String sql) {
  final clean = sql.replaceAll(RegExp(r'/\*[\s\S]*?\*/'), ' ').replaceAll(RegExp(r'--[^\n]*'), ' ');
  final header = RegExp(r'create\s+(?:(?:global\s+|local\s+)?temp(?:orary)?\s+|unlogged\s+)?table\s+(?:if\s+not\s+exists\s+)?((?:"[^"]+"|`[^`]+`|\[[^\]]+\]|[\w$]+)(?:\s*\.\s*(?:"[^"]+"|`[^`]+`|\[[^\]]+\]|[\w$]+))?)\s*\(', caseSensitive: false);
  final tables = <ParsedTable>[];
  for (final m in header.allMatches(clean)) {
    var depth = 1, i = m.end;
    while (i < clean.length && depth > 0) {
      if (clean[i] == '(') depth++;
      if (clean[i] == ')') depth--;
      i++;
    }
    final body = clean.substring(m.end, i - 1);
    final (schema, name) = _qualified(m[1]!);
    final columns = <ParsedColumn>[];
    final tablePk = <String>{}, tableUnique = <String>{};
    final tableFk = <String, (String, String?)>{};
    for (final part in _splitTopLevel(body)) {
      final lower = part.toLowerCase();
      final constraint = RegExp(r'^(?:constraint\s+\S+\s+)?', caseSensitive: false).firstMatch(part)!.end;
      final rest = part.substring(constraint);
      final restLower = rest.toLowerCase();
      if (restLower.startsWith('primary key')) {
        tablePk.addAll(_names(RegExp(r'\(([^)]*)\)').firstMatch(rest)?[1] ?? ''));
        continue;
      }
      if (restLower.startsWith('unique')) {
        final cols = _names(RegExp(r'\(([^)]*)\)').firstMatch(rest)?[1] ?? '');
        if (cols.length == 1) tableUnique.addAll(cols);
        continue;
      }
      if (restLower.startsWith('foreign key')) {
        final fk = RegExp(r'foreign\s+key\s*\(([^)]*)\)\s*references\s+((?:"[^"]+"|`[^`]+`|\[[^\]]+\]|[\w$.]+))\s*(?:\(([^)]*)\))?', caseSensitive: false).firstMatch(rest);
        if (fk != null) {
          final cols = _names(fk[1]!), refCols = _names(fk[3] ?? '');
          for (var k = 0; k < cols.length; k++) {
            tableFk[cols[k]] = (_qualified(fk[2]!).$2, k < refCols.length ? refCols[k] : null);
          }
        }
        continue;
      }
      if (restLower.startsWith('check') || restLower.startsWith('index') || restLower.startsWith('key ') || lower.startsWith('exclude')) continue;
      final col = RegExp(r'^("[^"]+"|`[^`]+`|\[[^\]]+\]|[\w$]+)\s+(.*)$', dotAll: true).firstMatch(part);
      if (col == null) continue;
      final def = col[2]!;
      final type = RegExp(r'^((?:[\w$]+(?:\s+(?:varying|precision|zone|time|with|without|unsigned))*)(?:\s*\([^)]*\))?(?:\s*\[\])?)', caseSensitive: false).firstMatch(def)?[1]?.trim() ?? def.split(RegExp(r'\s')).first;
      final d = def.toLowerCase();
      final ref = RegExp(r'references\s+((?:"[^"]+"|`[^`]+`|\[[^\]]+\]|[\w$.]+))\s*(?:\(([^)]*)\))?', caseSensitive: false).firstMatch(def);
      final dflt = RegExp(r"default\s+('(?:[^']|'')*'|\([^)]*\)|[^\s,]+(?:\(\))?)", caseSensitive: false).firstMatch(def)?[1];
      final pk = d.contains('primary key');
      columns.add(ParsedColumn(
        _unquote(col[1]!),
        type,
        nullable: !(pk || d.contains('not null')),
        primaryKey: pk,
        unique: d.contains(RegExp(r'\bunique\b')),
        defaultValue: dflt,
        refTable: ref == null ? null : _qualified(ref[1]!).$2,
        refColumn: ref?[2] == null ? null : _unquote(ref![2]!.split(',').first),
      ));
    }
    tables.add(ParsedTable(schema, name, [
      for (final c in columns)
        c.copyWith(
          primaryKey: c.primaryKey || tablePk.contains(c.name),
          nullable: tablePk.contains(c.name) ? false : c.nullable,
          unique: c.unique || tableUnique.contains(c.name),
          refTable: tableFk[c.name]?.$1,
          refColumn: tableFk[c.name]?.$2,
        ),
    ]));
  }
  return tables;
}

final class SchemaImportReport {
  const SchemaImportReport(this.tables, this.columns, this.skippedTables, this.unresolvedReferences);

  final int tables;
  final int columns;

  /// Tables that already existed in the documentation (left unchanged).
  final List<String> skippedTables;

  /// Foreign keys whose target table is not documented.
  final List<String> unresolvedReferences;
}

/// Adds parsed tables/columns to a documented database. Existing table names are skipped, so re-importing is safe.
Future<SchemaImportReport> importSchema(LocalStore store, String databaseId, String sql) async {
  final parsed = parseCreateTables(sql);
  final existing = {for (final t in (await store.all(EntityType.dbTable)).where((t) => t['databaseId'] == databaseId)) t.str('name').toLowerCase(): t};
  final ids = {for (final e in existing.entries) e.key: e.value.id};
  final skipped = <String>[];
  final created = <ParsedTable>[];
  var order = existing.length;
  for (final t in parsed) {
    if (ids.containsKey(t.name.toLowerCase())) {
      skipped.add(t.name);
      continue;
    }
    final row = await store.save(EntityType.dbTable, {'databaseId': databaseId, 'schemaName': t.schema, 'name': t.name, 'sortOrder': order++});
    ids[t.name.toLowerCase()] = row.id;
    created.add(t);
  }
  var columns = 0;
  final unresolved = <String>[];
  for (final t in created) {
    for (final (i, c) in t.columns.indexed) {
      final refId = c.refTable == null ? null : ids[c.refTable!.toLowerCase()];
      if (c.refTable != null && refId == null) unresolved.add('${t.name}.${c.name} → ${c.refTable}');
      await store.save(EntityType.dbColumn, {
        'tableId': ids[t.name.toLowerCase()],
        'name': c.name,
        'dataType': c.type,
        'isNullable': c.nullable,
        'isPrimaryKey': c.primaryKey,
        'isUnique': c.unique,
        'defaultValue': c.defaultValue,
        'referencesTableId': refId,
        'referencesColumn': c.refColumn,
        'sortOrder': i,
      });
      columns++;
    }
  }
  return SchemaImportReport(created.length, columns, skipped, unresolved);
}

/// Markdown documentation of a database (tables, columns, relationships).
String schemaMarkdown(Json database, List<Json> tables, List<Json> columns) {
  final b = StringBuffer('# ${database.str('name')}\n\n');
  b.write('${databaseEngineLabels[database['engine']] ?? database.str('engine')}${database.strOrNull('engineVersion') == null ? '' : ' ${database.str('engineVersion')}'} · ${(database['environmentKind'] as String? ?? 'development')}\n');
  if (database.strOrNull('description') != null) b.write('\n${database.str('description')}\n');
  final byId = {for (final t in tables) t.id: t};
  final sorted = [...tables]..sort((a, b) => (a['sortOrder'] as num? ?? 0).compareTo(b['sortOrder'] as num? ?? 0));
  for (final t in sorted) {
    b.write('\n## ${t.strOrNull('schemaName') == null ? '' : '${t.str('schemaName')}.'}${t.str('name')}\n');
    if (t.strOrNull('description') != null) b.write('\n${t.str('description')}\n');
    final cols = columns.where((c) => c['tableId'] == t.id).toList()..sort((a, b) => (a['sortOrder'] as num? ?? 0).compareTo(b['sortOrder'] as num? ?? 0));
    if (cols.isEmpty) continue;
    b.write('\n| Column | Type | Null | Key | Default | References | Description |\n|---|---|---|---|---|---|---|\n');
    for (final c in cols) {
      final ref = byId[c['referencesTableId']];
      final key = [if (c['isPrimaryKey'] == true) 'PK', if (c['isUnique'] == true) 'UQ', if (ref != null) 'FK'].join(', ');
      String cell(String? s) => (s ?? '').replaceAll('|', r'\|').replaceAll('\n', ' ');
      b.write('| ${cell(c.str('name'))} | ${cell(c.str('dataType'))} | ${c['isNullable'] == false ? 'no' : 'yes'} | $key | ${cell(c.strOrNull('defaultValue'))} | ${ref == null ? '' : cell('${ref.str('name')}.${c.strOrNull('referencesColumn') ?? ''}')} | ${cell(c.strOrNull('description'))} |\n');
    }
  }
  return b.toString();
}

/// Days since the latest succeeded backup (null = no backup recorded).
int? daysSinceBackup(Iterable<Json> records, DateTime nowUtc) {
  final ok = records.where((r) => r['kind'] == 'backup' && (r['status'] ?? 'succeeded') == 'succeeded' && r.utc('occurredAtUtc') != null).toList()
    ..sort((a, b) => b.str('occurredAtUtc').compareTo(a.str('occurredAtUtc')));
  return ok.isEmpty ? null : AppTime.dateOnly(AppTime.local(nowUtc)).difference(AppTime.dateOnly(AppTime.local(ok.first.utc('occurredAtUtc')!))).inDays;
}
