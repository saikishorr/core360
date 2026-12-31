import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/api_workspace.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/network/api_runner.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/file_import.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/code_view.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';
import '../reports/report_exports.dart';

final apiSecretsProvider = Provider<ApiSecrets>((ref) => ApiSecrets(ref.watch(secureStoreProvider)));
final apiRunnerProvider = Provider<ApiRunner>((ref) => ApiRunner());

final apiRoutes = <RouteBase>[
  GoRoute(path: '/dev/api', builder: (_, _) => const ApiCollectionsScreen()),
  GoRoute(path: '/dev/api/collections/:id', builder: (_, s) => ApiCollectionScreen(id: s.pathParameters['id']!)),
  GoRoute(path: '/dev/api/requests/:id', builder: (_, s) => ApiRequestScreen(id: s.pathParameters['id']!)),
];

Color methodColor(String m) => switch (m.toUpperCase()) {
      'GET' => AppColors.success,
      'POST' => AppColors.info,
      'PUT' || 'PATCH' => AppColors.warning,
      'DELETE' => AppColors.danger,
      _ => AppColors.mutedLight,
    };

Color statusColor(int? s) => s == null ? AppColors.danger : s < 300 ? AppColors.success : s < 400 ? AppColors.info : s < 500 ? AppColors.warning : AppColors.danger;

/// Imports a Postman collection file: collection, requests and an environment with the plain variables.
Future<void> importPostmanFile(BuildContext context, LocalStore store, String text) async {
  try {
    final imp = parsePostman(text);
    final col = await store.save(EntityType.apiCollection, imp.collection);
    for (final r in imp.requests) {
      await store.save(EntityType.apiRequest, {...r, 'collectionId': col['id']});
    }
    final secretNames = [for (final k in imp.variables.keys) if (imp.variables[k]!.isEmpty && RegExp('token|secret|password|key|auth', caseSensitive: false).hasMatch(k)) k];
    if (imp.variables.isNotEmpty || imp.collection['authType'] == 'bearer') {
      await store.save(EntityType.apiEnvironment, {
        'collectionId': col['id'],
        'name': 'Imported',
        'kind': 'development',
        'variables': [for (final e in imp.variables.entries) if (!secretNames.contains(e.key)) '${e.key}=${e.value}'].join('\n'),
        'secretNames': {...secretNames, if (imp.collection['authType'] == 'bearer' || imp.requests.any((r) => r['authValue'] == '{{token}}')) 'token'}.join(', '),
      });
    }
    if (context.mounted) {
      showSnack(context, 'Imported ${imp.requests.length} request(s)${imp.skipped > 0 ? ', ${imp.skipped} skipped' : ''}. Add secret values in the environment.');
    }
  } on FormatException catch (e) {
    if (context.mounted) showSnack(context, 'Could not import: ${e.message}', error: true);
  }
}

class ApiCollectionsScreen extends ConsumerWidget {
  const ApiCollectionsScreen({super.key});

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    try {
      final picked = await pickImportFile(const ['json']);
      if (picked == null) return;
      final text = utf8.decode(await picked.readAsBytes(), allowMalformed: true);
      if (!context.mounted) return;
      await importPostmanFile(context, ref.read(localStoreProvider), text);
    } on FormatException catch (e) {
      if (context.mounted) showSnack(context, e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('API workspace'), actions: [
        IconButton(tooltip: 'Import Postman collection', icon: const Icon(Icons.file_open_outlined), onPressed: () => _import(context, ref)),
      ]),
      floatingActionButton: FloatingActionButton(
        tooltip: 'New collection',
        backgroundColor: context.accentOf(AppModule.dev),
        foregroundColor: context.onAccent,
        onPressed: () => openEditor(context, EntityType.apiCollection),
        child: const Icon(Icons.add),
      ),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          final cols = s[EntityType.apiCollection].toList()..sort((a, b) => a.str('name').toLowerCase().compareTo(b.str('name').toLowerCase()));
          if (cols.isEmpty) {
            return EmptyState(
              icon: Icons.api_rounded,
              title: 'No API collections yet',
              message: 'Save requests with variables per environment and send them when you choose. Secret values stay in this phone\'s secure storage – never synced, exported or kept in history. You can import a Postman collection.',
              actionLabel: 'New collection',
              onAction: () => openEditor(context, EntityType.apiCollection),
            );
          }
          return ListView(padding: Spacing.page, children: [
            for (final c in cols)
              RecordTile(
                leading: Icon(Icons.folder_special_outlined, color: context.accentOf(AppModule.dev)),
                title: c.str('name'),
                subtitle: '${s[EntityType.apiRequest].where((r) => r['collectionId'] == c.id).length} request(s) · ${s[EntityType.apiEnvironment].where((e) => e['collectionId'] == c.id).length} environment(s)',
                onTap: () => context.push('/dev/api/collections/${c.id}'),
              ),
          ]);
        },
      ),
    );
  }
}

class ApiCollectionScreen extends ConsumerWidget {
  const ApiCollectionScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final col = ref.watch(entityProvider((EntityType.apiCollection, id)));
    final s = ref.watch(snapshotProvider).value;
    final requests = (s?[EntityType.apiRequest].where((r) => r['collectionId'] == id).toList() ?? [])..sort((a, b) => (a['sortOrder'] as num? ?? 0).compareTo(b['sortOrder'] as num? ?? 0));
    final envs = s?[EntityType.apiEnvironment].where((e) => e['collectionId'] == id).toList() ?? [];
    return Scaffold(
      appBar: AppBar(title: Text(col.value?.str('name') ?? 'Collection'), actions: [
        if (col.value != null)
          IconButton(
            tooltip: 'Export as Postman collection',
            icon: const Icon(Icons.ios_share_rounded),
            onPressed: () async {
              final json = const JsonEncoder.withIndent('  ').convert(exportPostman(col.value!, requests, environment: envs.firstOrNull));
              await saveAndShare(Uint8List.fromList(utf8.encode(json)), '${col.value!.str('name').replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_')}.postman_collection.json', 'application/json');
            },
          ),
        IconButton(tooltip: 'Edit collection', icon: const Icon(Icons.edit_outlined), onPressed: () => openEditor(context, EntityType.apiCollection, id: id)),
      ]),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: context.accentOf(AppModule.dev),
        foregroundColor: context.onAccent,
        icon: const Icon(Icons.add),
        label: const Text('Request'),
        onPressed: () => openEditor(context, EntityType.apiRequest, initial: {'collectionId': id, 'sortOrder': requests.length}),
      ),
      body: AsyncBody(
        value: col,
        builder: (c) {
          if (c == null) return const EmptyState(icon: Icons.delete_outline, title: 'This collection was deleted');
          final folders = <String, List<Json>>{};
          for (final r in requests) {
            (folders[r.strOrNull('folder') ?? ''] ??= []).add(r);
          }
          return ListView(padding: Spacing.page, children: [
            if (c.strOrNull('description') != null) Text(c.str('description')),
            SectionHeader('Environments', action: 'Add', onAction: () => openEditor(context, EntityType.apiEnvironment, initial: {'collectionId': id})),
            if (envs.isEmpty) Text('Add development, staging and production variables such as {{baseUrl}} and {{token}}.', style: Theme.of(context).textTheme.bodySmall),
            for (final e in envs) _EnvironmentTile(env: e),
            for (final f in folders.entries) ...[
              SectionHeader(f.key.isEmpty ? 'Requests' : f.key),
              for (final r in f.value)
                RecordTile(
                  leading: SizedBox(width: 56, child: Text(r.str('method', 'GET'), style: TextStyle(color: methodColor(r.str('method', 'GET')), fontWeight: FontWeight.w700, fontFamily: 'monospace'))),
                  title: r.str('name'),
                  subtitle: r.str('endpoint'),
                  onTap: () => context.push('/dev/api/requests/${r.id}'),
                ),
            ],
            if (requests.isEmpty) const Padding(padding: EdgeInsets.all(Spacing.lg), child: EmptyState(icon: Icons.http_rounded, title: 'No requests yet')),
            const SizedBox(height: 80),
          ]);
        },
      ),
    );
  }
}

class _EnvironmentTile extends ConsumerWidget {
  const _EnvironmentTile({required this.env});

  final Json env;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final names = parseNames(env['secretNames'] as String?);
    return RecordTile(
      leading: Icon(env['kind'] == 'production' ? Icons.public_rounded : Icons.dns_outlined, color: env['kind'] == 'production' ? AppColors.danger : context.accentOf(AppModule.dev)),
      title: env.str('name'),
      subtitle: '${(env['kind'] as String? ?? 'development').capitalized} · ${parseVariables(env['variables'] as String?).length} variable(s) · ${names.length} secret(s)',
      trailing: names.isEmpty
          ? null
          : IconButton(tooltip: 'Set secret values', icon: const Icon(Icons.key_rounded), onPressed: () => _editSecrets(context, ref.read(apiSecretsProvider), env, names)),
      onTap: () => openEditor(context, EntityType.apiEnvironment, id: env.id),
    );
  }

  Future<void> _editSecrets(BuildContext context, ApiSecrets secrets, Json env, List<String> names) async {
    final controllers = {for (final n in names) n: TextEditingController()};
    final existing = {for (final n in names) n: await secrets.read(env.id, n)};
    if (!context.mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('Secrets · ${env.str('name')}'),
        content: SizedBox(
          width: 420,
          child: ListView(shrinkWrap: true, children: [
            const Text('Stored only in this phone\'s secure storage. Leave a field empty to keep the current value.'),
            for (final n in names)
              Padding(
                padding: const EdgeInsets.only(top: Spacing.sm),
                child: TextField(
                  controller: controllers[n],
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(labelText: n, helperText: existing[n] == null ? 'Not set' : 'Set (hidden)'),
                ),
              ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok == true) {
      for (final e in controllers.entries) {
        if (e.value.text.isNotEmpty) await secrets.write(env.id, e.key, e.value.text);
      }
      if (context.mounted) showSnack(context, 'Secrets saved on this device');
    }
    disposeAfterDialog(controllers.values);
  }
}

class ApiRequestScreen extends ConsumerStatefulWidget {
  const ApiRequestScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<ApiRequestScreen> createState() => _ApiRequestScreenState();
}

class _ApiRequestScreenState extends ConsumerState<ApiRequestScreen> {
  String? _envId;
  bool _sending = false;
  Json? _shown;

  Future<void> _send(Json request, Json? collection, Json? env) async {
    final secrets = ref.read(apiSecretsProvider);
    final (vars, secretValues) = await secrets.variables(env);
    final resolved = resolveRequest(request, collection, vars);
    if (!mounted) return;
    if (resolved.missing.isNotEmpty) {
      showSnack(context, 'Missing variable(s): ${resolved.missing.join(', ')}', error: true);
      return;
    }
    final destructive = !isSafeMethod(resolved.method);
    final production = env?['kind'] == 'production';
    if (destructive || production) {
      final ok = await confirmDestructive(
        context,
        title: destructive ? 'Send ${resolved.method} request?' : 'Send to production?',
        message: '${resolved.method} ${maskSecrets(resolved.url, secretValues)}${production ? '\n\nThis is the PRODUCTION environment.' : ''}${destructive ? '\n\nThis request may change data on the server.' : ''}',
        confirm: 'Send',
      );
      if (!ok) return;
    }
    setState(() => _sending = true);
    final result = await ref.read(apiRunnerProvider).send(resolved);
    await ApiRunner.record(ref.read(localStoreProvider), request, env?.id, resolved, result, secretValues);
    if (mounted) {
      setState(() {
        _sending = false;
        _shown = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final req = ref.watch(entityProvider((EntityType.apiRequest, widget.id)));
    final s = ref.watch(snapshotProvider).value;
    return Scaffold(
      appBar: AppBar(title: Text(req.value?.str('name') ?? 'Request'), actions: [
        IconButton(tooltip: 'Edit request', icon: const Icon(Icons.edit_outlined), onPressed: () => openEditor(context, EntityType.apiRequest, id: widget.id)),
      ]),
      body: AsyncBody(
        value: req,
        builder: (r) {
          if (r == null) return const EmptyState(icon: Icons.delete_outline, title: 'This request was deleted');
          final text = Theme.of(context).textTheme;
          final collection = s?[EntityType.apiCollection].where((c) => c.id == r['collectionId']).firstOrNull;
          final envs = s?[EntityType.apiEnvironment].where((e) => e['collectionId'] == r['collectionId']).toList() ?? [];
          if (_envId != null && !envs.any((e) => e.id == _envId)) _envId = null;
          _envId ??= envs.where((e) => e['kind'] != 'production').firstOrNull?.id ?? envs.firstOrNull?.id;
          final env = envs.where((e) => e.id == _envId).firstOrNull;
          final runs = (s?[EntityType.apiRequestRun].where((x) => x['requestId'] == r.id).toList() ?? [])..sort((a, b) => b.str('ranAtUtc').compareTo(a.str('ranAtUtc')));
          final latest = _shown ?? runs.firstOrNull;
          final method = r.str('method', 'GET');
          return ListView(padding: Spacing.page, children: [
            Row(children: [
              Text(method, style: TextStyle(color: methodColor(method), fontWeight: FontWeight.w700, fontFamily: 'monospace')),
              const SizedBox(width: Spacing.sm),
              Expanded(child: Text(r.str('endpoint'), style: const TextStyle(fontFamily: 'monospace'), maxLines: 3, overflow: TextOverflow.ellipsis)),
            ]),
            const SizedBox(height: Spacing.sm),
            if (envs.isNotEmpty)
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _envId,
                decoration: const InputDecoration(labelText: 'Environment'),
                items: [for (final e in envs) DropdownMenuItem(value: e.id, child: Text('${e.str('name')}${e['kind'] == 'production' ? ' (production)' : ''}', overflow: TextOverflow.ellipsis))],
                onChanged: (v) => setState(() => _envId = v),
              ),
            const SizedBox(height: Spacing.sm),
            FilledButton.icon(
              onPressed: _sending ? null : () => _send(r, collection, env),
              icon: _sending ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send_rounded),
              label: Text(_sending ? 'Sending…' : 'Send'),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(isSafeMethod(method) ? 'Sent only when you tap Send.' : 'Sent only when you tap Send – you will be asked to confirm because $method can change data.', style: text.bodySmall),
            ),
            if (r.strOrNull('headers') != null) ...[const SectionHeader('Headers'), CodeBlock(code: r.str('headers'), language: 'text', title: 'Headers')],
            if (r.strOrNull('queryParams') != null) ...[const SectionHeader('Query'), CodeBlock(code: r.str('queryParams'), language: 'text', title: 'Query parameters')],
            if ((r['bodyType'] ?? 'none') != 'none' && r.strOrNull('body') != null) ...[const SectionHeader('Body'), CodeBlock(code: r.str('body'), language: r['bodyType'] == 'json' ? 'json' : 'text', title: 'Body')],
            if (latest != null) ...[
              SectionHeader(_shown == null ? 'Latest response' : 'Response from history'),
              Wrap(spacing: 6, runSpacing: 6, children: [
                Pill(latest['statusCode'] == null ? 'Failed' : '${latest['statusCode']}', color: statusColor(latest['statusCode'] as int?)),
                Pill('${latest['durationMs']} ms', icon: Icons.timer_outlined),
                Pill('${latest['sizeBytes'] ?? 0} chars'),
                Pill(DateFmt.dateTime(AppTime.local(latest.utc('ranAtUtc')!))),
              ]),
              if (latest.strOrNull('error') != null) Padding(padding: const EdgeInsets.only(top: Spacing.sm), child: Text(latest.str('error'), style: const TextStyle(color: AppColors.danger))),
              const SizedBox(height: Spacing.sm),
              CodeBlock(code: prettyBody(latest.str('responseBody')), language: latest.str('responseBody').trimLeft().startsWith('{') || latest.str('responseBody').trimLeft().startsWith('[') ? 'json' : 'text', title: 'Response body', maxHeight: 420),
              const SizedBox(height: Spacing.sm),
              ExpansionTile(tilePadding: EdgeInsets.zero, title: const Text('Response headers'), children: [CodeBlock(code: latest.str('responseHeaders'), language: 'text', title: 'Headers')]),
            ],
            if (runs.length > 1) ...[
              const SectionHeader('History (this device only, secrets masked)'),
              for (final x in runs)
                RecordTile(
                  leading: Icon(Icons.history_rounded, color: statusColor(x['statusCode'] as int?)),
                  title: '${x['statusCode'] ?? 'Failed'} · ${x['durationMs']} ms',
                  subtitle: '${DateFmt.dateTime(AppTime.local(x.utc('ranAtUtc')!))} · ${x.str('url')}',
                  onTap: () => setState(() => _shown = x),
                ),
            ],
            const SizedBox(height: 80),
          ]);
        },
      ),
    );
  }
}
