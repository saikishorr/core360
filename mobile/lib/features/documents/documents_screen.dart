import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/entities/entity_types.dart';
import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';

const documentCategories = ['resume', 'coverLetter', 'offerLetter', 'experienceLetter', 'certificate', 'receipt', 'payslip', 'identity', 'attachment', 'other'];

String _size(int bytes) => bytes < 1024 ? '$bytes B' : bytes < 1024 * 1024 ? '${(bytes / 1024).toStringAsFixed(0)} KB' : '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';

IconData _icon(String? mime) => switch (mime) {
      'application/pdf' => Icons.picture_as_pdf_outlined,
      final m? when m.startsWith('image/') => Icons.image_outlined,
      final m? when m.contains('sheet') || m.contains('excel') || m == 'text/csv' => Icons.table_chart_outlined,
      _ => Icons.description_outlined,
    };

Future<void> addDocument(BuildContext context, WidgetRef ref, {String category = 'attachment', String? linkedType, String? linkedId, Json? previous}) async {
  try {
    final doc = await ref.read(documentFilesProvider).pickAndAdd(category: category, linkedEntityType: linkedType, linkedEntityId: linkedId, previous: previous);
    if (doc != null && context.mounted) showSnack(context, previous == null ? 'Saved ${doc.str('fileName')}' : 'New version ${doc.str('versionLabel')} saved');
  } on ArgumentError catch (e) {
    if (context.mounted) showSnack(context, '${e.message}', error: true);
  }
}

Future<void> openDocument(BuildContext context, WidgetRef ref, Json doc) async {
  try {
    await ref.read(documentFilesProvider).open(doc);
  } on ApiException catch (e) {
    if (context.mounted) showSnack(context, e.message, error: true);
  }
}

/// Resume, letters, certificates and other documents with version history and secure local storage.
class DocumentsScreen extends ConsumerWidget {
  const DocumentsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final docs = ref.watch(entityListProvider(EntityType.document));
    return Scaffold(
      appBar: AppBar(title: const Text('Documents')),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: context.accentOf(AppModule.career),
        foregroundColor: context.onAccent,
        icon: const Icon(Icons.upload_file),
        label: const Text('Add file'),
        onPressed: () async {
          final category = await showModalBottomSheet<String>(
            context: context,
            builder: (c) => ListView(shrinkWrap: true, children: [
              for (final cat in documentCategories) ListTile(title: Text(cat.humanized), onTap: () => Navigator.pop(c, cat)),
            ]),
          );
          if (category != null && context.mounted) await addDocument(context, ref, category: category);
        },
      ),
      body: AsyncBody(
        value: docs,
        builder: (all) {
          final replaced = all.map((d) => d['previousVersionId']).whereType<String>().toSet();
          final current = all.where((d) => !replaced.contains(d['id'])).toList()..sort((a, b) => b.str('updatedAtUtc').compareTo(a.str('updatedAtUtc')));
          if (current.isEmpty) {
            return const EmptyState(icon: Icons.folder_open_outlined, title: 'No documents yet', message: 'Keep resume versions, offer and experience letters, certificates and receipts in one secure place.');
          }
          final byCategory = <String, List<Json>>{};
          for (final d in current) {
            (byCategory[d.str('category', 'other')] ??= []).add(d);
          }
          return ListView(padding: Spacing.page, children: [
            for (final cat in documentCategories.where(byCategory.containsKey)) ...[
              SectionHeader(cat.humanized),
              for (final d in byCategory[cat]!) Padding(padding: const EdgeInsets.only(bottom: 6), child: DocumentTile(doc: d, all: all)),
            ],
            const SizedBox(height: 80),
          ]);
        },
      ),
    );
  }
}

class DocumentTile extends ConsumerWidget {
  const DocumentTile({super.key, required this.doc, this.all = const []});

  final Json doc;
  final List<Json> all;

  List<Json> _history() {
    final out = <Json>[];
    var prev = doc['previousVersionId'] as String?;
    while (prev != null && out.length < 50) {
      final p = all.where((d) => d['id'] == prev).firstOrNull;
      if (p == null) break;
      out.add(p);
      prev = p['previousVersionId'] as String?;
    }
    return out;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = _history();
    return RecordTile(
      leading: Icon(_icon(doc.strOrNull('contentType')), color: context.accentOf(AppModule.career)),
      title: doc.str('title'),
      subtitle: [doc.str('fileName'), if (doc.strOrNull('versionLabel') != null) doc.str('versionLabel'), if (doc.integer('sizeBytes') > 0) _size(doc.integer('sizeBytes')), if (history.isNotEmpty) '${history.length} older version(s)'].join(' · '),
      onTap: () => openDocument(context, ref, doc),
      trailing: PopupMenuButton<String>(
        tooltip: 'Document actions',
        onSelected: (v) async {
          switch (v) {
            case 'open':
              await openDocument(context, ref, doc);
            case 'version':
              await addDocument(context, ref, previous: doc);
            case 'history':
              await showModalBottomSheet<void>(
                context: context,
                builder: (c) => ListView(shrinkWrap: true, children: [
                  for (final h in history)
                    ListTile(
                      leading: const Icon(Icons.history),
                      title: Text('${h.str('versionLabel', 'Version')} · ${h.str('fileName')}'),
                      subtitle: Text(DateFmt.dateTime(AppTime.local(h.utc('createdAtUtc') ?? AppTime.nowUtc()))),
                      onTap: () => openDocument(context, ref, h),
                    ),
                ]),
              );
            case 'edit':
              await openEditor(context, EntityType.document, id: doc.id);
            case 'delete':
              if (await confirmDestructive(context, title: 'Delete document?', message: 'The file is removed from this device and the server after the next sync.')) {
                await ref.read(localStoreProvider).remove(EntityType.document, doc.id);
                await ref.read(documentFilesProvider).deleteLocal(doc.id);
              }
          }
        },
        itemBuilder: (_) => [
          const PopupMenuItem(value: 'open', child: Text('Open / share')),
          const PopupMenuItem(value: 'version', child: Text('Upload new version')),
          if (history.isNotEmpty) const PopupMenuItem(value: 'history', child: Text('Version history')),
          const PopupMenuItem(value: 'edit', child: Text('Edit details')),
          const PopupMenuItem(value: 'delete', child: Text('Delete')),
        ],
      ),
    );
  }
}

/// Attachments linked to any record (task, application, note…), with an add button.
class AttachmentsSection extends ConsumerWidget {
  const AttachmentsSection({super.key, required this.entityType, required this.entityId, this.category = 'attachment'});

  final String entityType;
  final String entityId;
  final String category;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(entityListProvider(EntityType.document)).value ?? const [];
    final replaced = all.map((d) => d['previousVersionId']).whereType<String>().toSet();
    final linked = all.where((d) => d['linkedEntityType'] == entityType && d['linkedEntityId'] == entityId && !replaced.contains(d['id'])).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionHeader('Attachments', action: 'Attach', onAction: () => addDocument(context, ref, category: category, linkedType: entityType, linkedId: entityId)),
      if (linked.isEmpty) Padding(padding: const EdgeInsets.only(left: 4), child: Text('No files attached.', style: Theme.of(context).textTheme.bodySmall)),
      for (final d in linked) Padding(padding: const EdgeInsets.only(bottom: 6), child: DocumentTile(doc: d, all: all)),
    ]);
  }
}
