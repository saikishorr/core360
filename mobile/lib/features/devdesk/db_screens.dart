import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/db_docs.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/code_view.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';
import '../reports/report_exports.dart';

final dbRoutes = <RouteBase>[
  GoRoute(path: '/dev/databases', builder: (_, _) => const DatabasesScreen()),
  GoRoute(path: '/dev/databases/:id', builder: (_, s) => DatabaseScreen(id: s.pathParameters['id']!)),
  GoRoute(path: '/dev/queries/:id', builder: (_, s) => SavedQueryScreen(id: s.pathParameters['id']!)),
];

String _sqlLanguage(Json? db) => db?['engine'] == 'mongoDb' ? 'javascript' : db?['engine'] == 'redis' ? 'bash' : 'sql';

class DatabasesScreen extends ConsumerWidget {
  const DatabasesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    final c = context.accentOf(AppModule.dev);
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(title: const Text('Database workspace'), bottom: const TabBar(tabs: [Tab(text: 'Databases'), Tab(text: 'Saved queries')])),
        floatingActionButton: Builder(
          builder: (context) => FloatingActionButton(
            tooltip: 'Add',
            backgroundColor: c,
            foregroundColor: context.onAccent,
            onPressed: () => openEditor(context, DefaultTabController.of(context).index == 0 ? EntityType.databaseInstance : EntityType.savedQuery),
            child: const Icon(Icons.add),
          ),
        ),
        body: AsyncBody(
          value: snap,
          builder: (s) {
            final dbs = s[EntityType.databaseInstance].toList()..sort((a, b) => a.str('name').compareTo(b.str('name')));
            final queries = s[EntityType.savedQuery].toList()
              ..sort((a, b) => (b['isFavorite'] == true ? 1 : 0).compareTo(a['isFavorite'] == true ? 1 : 0) != 0 ? (b['isFavorite'] == true ? 1 : 0).compareTo(a['isFavorite'] == true ? 1 : 0) : a.str('title').compareTo(b.str('title')));
            return TabBarView(children: [
              dbs.isEmpty
                  ? EmptyState(
                      icon: Icons.storage_rounded,
                      title: 'Document your databases',
                      message: 'Engine, version, tables, columns and relationships, migrations and backups. Documentation only – Core360 never connects to a database or stores its credentials.',
                      actionLabel: 'Add database',
                      onAction: () => openEditor(context, EntityType.databaseInstance),
                    )
                  : ListView(padding: Spacing.page, children: [
                      for (final d in dbs)
                        Builder(builder: (context) {
                          final backup = daysSinceBackup(s[EntityType.dbChangeRecord].where((r) => r['databaseId'] == d.id), AppTime.nowUtc());
                          return RecordTile(
                            leading: Icon(Icons.storage_rounded, color: d['environmentKind'] == 'production' ? AppColors.danger : c),
                            title: d.str('name'),
                            subtitle: [
                              '${databaseEngineLabels[d['engine']] ?? d.str('engine')}${d.strOrNull('engineVersion') == null ? '' : ' ${d.str('engineVersion')}'}',
                              (d['environmentKind'] as String? ?? 'development').capitalized,
                              '${s[EntityType.dbTable].where((t) => t['databaseId'] == d.id).length} table(s)',
                              backup == null ? 'no backup recorded' : 'last backup ${backup == 0 ? 'today' : '$backup day(s) ago'}',
                            ].join(' · '),
                            onTap: () => context.push('/dev/databases/${d.id}'),
                          );
                        }),
                    ]),
              queries.isEmpty
                  ? const EmptyState(icon: Icons.manage_search_rounded, title: 'No saved queries', message: 'Keep useful SQL, views and procedures documented and searchable. Saved queries are never executed.')
                  : ListView(padding: Spacing.page, children: [for (final q in queries) _QueryTile(query: q, snapshot: s)]),
            ]);
          },
        ),
      ),
    );
  }
}

class _QueryTile extends StatelessWidget {
  const _QueryTile({required this.query, required this.snapshot});

  final Json query;
  final DataSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final db = snapshot[EntityType.databaseInstance].where((d) => d.id == query['databaseId']).firstOrNull;
    return RecordTile(
      leading: Icon(query['isFavorite'] == true ? Icons.star_rounded : Icons.manage_search_rounded, color: query['isFavorite'] == true ? AppColors.warning : context.accentOf(AppModule.dev)),
      title: query.str('title'),
      subtitle: [(query['kind'] as String? ?? 'query').capitalized, if (db != null) db.str('name'), query.str('sql').split('\n').first].join(' · '),
      onTap: () => context.push('/dev/queries/${query.id}'),
    );
  }
}

class DatabaseScreen extends ConsumerWidget {
  const DatabaseScreen({super.key, required this.id});

  final String id;

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    final controller = TextEditingController();
    final sql = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Import CREATE TABLE statements'),
        content: SizedBox(
          width: 560,
          child: TextField(
            controller: controller,
            maxLines: 14,
            minLines: 8,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            decoration: const InputDecoration(border: OutlineInputBorder(), hintText: 'Paste a schema dump or migration (only CREATE TABLE is read; nothing is executed)'),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, controller.text), child: const Text('Import')),
        ],
      ),
    );
    disposeAfterDialog([controller]);
    if (sql == null || sql.trim().isEmpty) return;
    final report = await importSchema(ref.read(localStoreProvider), id, sql);
    if (!context.mounted) return;
    showSnack(context, [
      report.tables == 0 && report.skippedTables.isEmpty ? 'No CREATE TABLE statements found' : 'Added ${report.tables} table(s), ${report.columns} column(s)',
      if (report.skippedTables.isNotEmpty) '${report.skippedTables.length} already documented',
      if (report.unresolvedReferences.isNotEmpty) '${report.unresolvedReferences.length} reference(s) to undocumented tables',
    ].join(' · '));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dbAsync = ref.watch(entityProvider((EntityType.databaseInstance, id)));
    final s = ref.watch(snapshotProvider).value;
    final tables = (s?[EntityType.dbTable].where((t) => t['databaseId'] == id).toList() ?? [])..sort((a, b) => (a['sortOrder'] as num? ?? 0).compareTo(b['sortOrder'] as num? ?? 0));
    final tableIds = tables.map((t) => t.id).toSet();
    final columns = s?[EntityType.dbColumn].where((c) => tableIds.contains(c['tableId'])).toList() ?? [];
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Text(dbAsync.value?.str('name') ?? 'Database'),
          actions: [
            IconButton(tooltip: 'Import CREATE TABLE', icon: const Icon(Icons.input_rounded), onPressed: () => _import(context, ref)),
            if (dbAsync.value != null)
              IconButton(
                tooltip: 'Export schema as Markdown',
                icon: const Icon(Icons.ios_share_rounded),
                onPressed: () => saveAndShare(Uint8List.fromList(utf8.encode(schemaMarkdown(dbAsync.value!, tables, columns))), '${dbAsync.value!.str('name')}-schema.md', 'text/markdown'),
              ),
            IconButton(tooltip: 'Edit database', icon: const Icon(Icons.edit_outlined), onPressed: () => openEditor(context, EntityType.databaseInstance, id: id)),
          ],
          bottom: const TabBar(tabs: [Tab(text: 'Schema'), Tab(text: 'Queries'), Tab(text: 'Changes & backups')]),
        ),
        body: AsyncBody(
          value: dbAsync,
          builder: (d) {
            if (d == null) return const EmptyState(icon: Icons.delete_outline, title: 'This database was deleted');
            final text = Theme.of(context).textTheme;
            final byId = {for (final t in tables) t.id: t};
            final queries = s?[EntityType.savedQuery].where((q) => q['databaseId'] == id).toList() ?? [];
            final changes = (s?[EntityType.dbChangeRecord].where((r) => r['databaseId'] == id).toList() ?? [])..sort((a, b) => b.str('occurredAtUtc').compareTo(a.str('occurredAtUtc')));
            final backup = daysSinceBackup(changes, AppTime.nowUtc());
            return TabBarView(children: [
              ListView(padding: Spacing.page, children: [
                Text(
                  [
                    '${databaseEngineLabels[d['engine']] ?? d.str('engine')}${d.strOrNull('engineVersion') == null ? '' : ' ${d.str('engineVersion')}'}',
                    (d['environmentKind'] as String? ?? 'development').capitalized,
                    if (d.strOrNull('host') != null) d.str('host'),
                  ].join(' · '),
                  style: text.bodySmall,
                ),
                if (d.strOrNull('description') != null) Padding(padding: const EdgeInsets.only(top: Spacing.sm), child: Text(d.str('description'))),
                SectionHeader('Tables · ${tables.length}', action: 'Add', onAction: () => openEditor(context, EntityType.dbTable, initial: {'databaseId': id, 'sortOrder': tables.length})),
                if (tables.isEmpty) Text('Add tables by hand or import CREATE TABLE statements from a schema dump.', style: text.bodySmall),
                for (final t in tables)
                  Card(
                    child: ExpansionTile(
                      title: Text('${t.strOrNull('schemaName') == null ? '' : '${t.str('schemaName')}.'}${t.str('name')}', style: const TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w600)),
                      subtitle: Text([
                        '${columns.where((c) => c['tableId'] == t.id).length} column(s)',
                        if (columns.any((c) => c['referencesTableId'] == t.id)) 'referenced by ${columns.where((c) => c['referencesTableId'] == t.id).map((c) => byId[c['tableId']]?.str('name')).whereType<String>().toSet().join(', ')}',
                        if (t.strOrNull('description') != null) t.str('description'),
                      ].join(' · ')),
                      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
                      children: [
                        for (final c in (columns.where((c) => c['tableId'] == t.id).toList()..sort((a, b) => (a['sortOrder'] as num? ?? 0).compareTo(b['sortOrder'] as num? ?? 0))))
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(c['isPrimaryKey'] == true ? Icons.key_rounded : c['referencesTableId'] != null ? Icons.link_rounded : Icons.view_column_outlined, size: 18),
                            title: Text('${c.str('name')}  ${c.str('dataType')}', style: const TextStyle(fontFamily: 'monospace')),
                            subtitle: Text([
                              if (c['isNullable'] == false) 'not null',
                              if (c['isUnique'] == true) 'unique',
                              if (c.strOrNull('defaultValue') != null) 'default ${c.str('defaultValue')}',
                              if (byId[c['referencesTableId']] != null) '→ ${byId[c['referencesTableId']]!.str('name')}.${c.strOrNull('referencesColumn') ?? ''}',
                              if (c.strOrNull('description') != null) c.str('description'),
                            ].join(' · ')),
                            onTap: () => openEditor(context, EntityType.dbColumn, id: c.id),
                          ),
                        Row(children: [
                          TextButton.icon(onPressed: () => openEditor(context, EntityType.dbColumn, initial: {'tableId': t.id, 'sortOrder': columns.where((c) => c['tableId'] == t.id).length}), icon: const Icon(Icons.add, size: 18), label: const Text('Column')),
                          TextButton(onPressed: () => openEditor(context, EntityType.dbTable, id: t.id), child: const Text('Edit table')),
                        ]),
                      ],
                    ),
                  ),
                const SizedBox(height: 80),
              ]),
              ListView(padding: Spacing.page, children: [
                SectionHeader('Saved queries', action: 'Add', onAction: () => openEditor(context, EntityType.savedQuery, initial: {'databaseId': id})),
                if (queries.isEmpty) Text('Queries are stored as text and never executed.', style: text.bodySmall),
                for (final q in queries) _QueryTile(query: q, snapshot: s!),
              ]),
              ListView(padding: Spacing.page, children: [
                AppCard(
                  accent: backup == null || backup > 7 ? AppColors.warning : AppColors.success,
                  child: Text(backup == null ? 'No backup recorded for this database.' : 'Last successful backup ${backup == 0 ? 'today' : '$backup day(s) ago'}.'),
                ),
                SectionHeader('Migrations, backups and restores', action: 'Add', onAction: () => openEditor(context, EntityType.dbChangeRecord, initial: {'databaseId': id})),
                for (final r in changes)
                  RecordTile(
                    leading: Icon(switch (r['kind']) { 'backup' => Icons.backup_outlined, 'restore' => Icons.restore_rounded, _ => Icons.upgrade_rounded }, color: r['status'] == 'failed' ? AppColors.danger : context.accentOf(AppModule.dev)),
                    title: r.str('name'),
                    subtitle: [
                      (r['kind'] as String? ?? 'migration').capitalized,
                      (r['status'] as String? ?? 'succeeded').capitalized,
                      if (r.utc('occurredAtUtc') != null) DateFmt.dateTime(AppTime.local(r.utc('occurredAtUtc')!)),
                      if (r['sizeBytes'] != null) '${(r.integer('sizeBytes') / 1048576).toStringAsFixed(1)} MB',
                      if (r.strOrNull('location') != null) r.str('location'),
                    ].join(' · '),
                    onTap: () => openEditor(context, EntityType.dbChangeRecord, id: r.id),
                  ),
              ]),
            ]);
          },
        ),
      ),
    );
  }
}

class SavedQueryScreen extends ConsumerWidget {
  const SavedQueryScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final q = ref.watch(entityProvider((EntityType.savedQuery, id)));
    final s = ref.watch(snapshotProvider).value;
    return Scaffold(
      appBar: AppBar(title: Text(q.value?.str('title') ?? 'Query'), actions: [
        if (q.value != null)
          IconButton(
            tooltip: q.value!['isFavorite'] == true ? 'Remove from favourites' : 'Add to favourites',
            icon: Icon(q.value!['isFavorite'] == true ? Icons.star_rounded : Icons.star_border_rounded),
            onPressed: () => ref.read(localStoreProvider).save(EntityType.savedQuery, {...q.value!, 'isFavorite': q.value!['isFavorite'] != true}),
          ),
        IconButton(tooltip: 'Edit query', icon: const Icon(Icons.edit_outlined), onPressed: () => openEditor(context, EntityType.savedQuery, id: id)),
      ]),
      body: AsyncBody(
        value: q,
        builder: (x) {
          if (x == null) return const EmptyState(icon: Icons.delete_outline, title: 'This query was deleted');
          final db = s?[EntityType.databaseInstance].where((d) => d.id == x['databaseId']).firstOrNull;
          return ListView(padding: Spacing.page, children: [
            Wrap(spacing: 6, runSpacing: 6, children: [
              Pill((x['kind'] as String? ?? 'query').capitalized, color: context.accentOf(AppModule.dev)),
              if (db != null) ActionChip(label: Text(db.str('name')), onPressed: () => context.push('/dev/databases/${db.id}')),
              for (final t in x.str('tags').split(',').map((t) => t.trim()).where((t) => t.isNotEmpty)) Pill('#$t'),
            ]),
            if (x.strOrNull('description') != null) Padding(padding: const EdgeInsets.only(top: Spacing.sm), child: Text(x.str('description'))),
            const SizedBox(height: Spacing.md),
            SecretWarning(text: x.str('sql')),
            CodeBlock(code: x.str('sql'), language: _sqlLanguage(db), title: 'SQL'),
            Padding(
              padding: const EdgeInsets.only(top: Spacing.sm),
              child: Text('Stored for reference – Core360 never runs queries against your databases.', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.mutedText)),
            ),
          ]);
        },
      ),
    );
  }
}
