import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';

/// Opens the generic editor for [type]. Returns true when something was saved or deleted.
Future<bool?> openEditor(BuildContext context, EntityType type, {String? id, Json? initial}) =>
    context.push<bool>('/edit/${type.typeName}${id == null ? '' : '?id=$id'}', extra: initial);

/// Optional chip filter shown above a list.
final class ListFilter {
  const ListFilter(this.label, this.test);

  final String label;
  final bool Function(Json r) test;
}

/// Reusable list for any entity type: live updates, search, chip filters, grouping, pull-to-sync and empty states.
class EntityListScreen extends ConsumerStatefulWidget {
  const EntityListScreen({
    super.key,
    required this.type,
    required this.title,
    required this.tileBuilder,
    this.filters = const [],
    this.sort,
    this.emptyTitle,
    this.emptyMessage,
    this.emptyIcon = Icons.inbox_outlined,
    this.groupBy,
    this.header,
    this.initialValues,
    this.actions = const [],
    this.onAdd,
  });

  final EntityType type;
  final String title;
  final Widget Function(BuildContext context, Json record) tileBuilder;
  final List<ListFilter> filters;
  final int Function(Json a, Json b)? sort;
  final String? emptyTitle;
  final String? emptyMessage;
  final IconData emptyIcon;
  final String Function(Json r)? groupBy;
  final Widget Function(BuildContext context, List<Json> all)? header;
  final Json? initialValues;
  final List<Widget> actions;

  /// Opens another screen than the generic editor for a new record.
  final void Function(BuildContext context)? onAdd;

  void _add(BuildContext context) => onAdd == null ? openEditor(context, type, initial: initialValues) : onAdd!(context);

  @override
  ConsumerState<EntityListScreen> createState() => _EntityListScreenState();
}

class _EntityListScreenState extends ConsumerState<EntityListScreen> {
  int _filter = 0;
  String _query = '';
  bool _searching = false;

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(entityListProvider(widget.type));
    final accent = context.accentOf(widget.type.module);

    return Scaffold(
      appBar: AppBar(
        title: _searching
            ? TextField(autofocus: true, decoration: const InputDecoration(hintText: 'Search…', border: InputBorder.none, filled: false), onChanged: (v) => setState(() => _query = v.toLowerCase()))
            : Text(widget.title),
        actions: [
          IconButton(
            tooltip: _searching ? 'Close search' : 'Search',
            icon: Icon(_searching ? Icons.close : Icons.search),
            onPressed: () => setState(() {
              _searching = !_searching;
              _query = '';
            }),
          ),
          ...widget.actions,
        ],
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Add ${widget.type.label.toLowerCase()}',
        backgroundColor: accent,
        foregroundColor: context.onAccent,
        onPressed: () => widget._add(context),
        child: const Icon(Icons.add),
      ),
      body: AsyncBody(
        value: async,
        builder: (all) {
          var items = all.where((r) => widget.filters.isEmpty || widget.filters[_filter].test(r)).toList();
          if (_query.isNotEmpty) {
            items = items.where((r) => widget.type.searchFields.any((f) => (r[f] as String?)?.toLowerCase().contains(_query) ?? false)).toList();
          }
          if (widget.sort != null) items.sort(widget.sort);

          final children = <Widget>[
            if (widget.header != null) widget.header!(context, all),
            if (widget.filters.length > 1)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(bottom: Spacing.md),
                child: Row(children: [
                  for (var i = 0; i < widget.filters.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(right: Spacing.sm),
                      child: ChoiceChip(label: Text(widget.filters[i].label), selected: _filter == i, onSelected: (_) => setState(() => _filter = i)),
                    ),
                ]),
              ),
          ];

          if (items.isEmpty) {
            children.add(ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 360),
              child: EmptyState(
                icon: widget.emptyIcon,
                title: _query.isNotEmpty ? 'No matches' : widget.emptyTitle ?? 'No ${widget.type.label.toLowerCase()}s yet',
                message: _query.isNotEmpty ? 'Try a different search.' : widget.emptyMessage,
                actionLabel: _query.isEmpty ? 'Add ${widget.type.label.toLowerCase()}' : null,
                onAction: () => widget._add(context),
              ),
            ));
          } else {
            String? lastGroup;
            for (final r in items) {
              final group = widget.groupBy?.call(r);
              if (group != null && group != lastGroup) {
                children.add(SectionHeader(group));
                lastGroup = group;
              }
              children.add(Padding(padding: const EdgeInsets.only(bottom: Spacing.sm), child: widget.tileBuilder(context, r)));
            }
          }
          children.add(const SizedBox(height: 88));

          return RefreshIndicator(
            onRefresh: () => ref.read(syncEngineProvider).sync(force: true),
            child: ListView(padding: Spacing.page, physics: const AlwaysScrollableScrollPhysics(), children: children),
          );
        },
      ),
    );
  }
}

/// Standard list row for a record.
class RecordTile extends StatelessWidget {
  const RecordTile({super.key, required this.title, this.subtitle, this.leading, this.trailing, this.onTap, this.accent});

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color? accent;

  @override
  Widget build(BuildContext context) => AppCard(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.md, vertical: Spacing.md),
        accent: accent,
        onTap: onTap,
        child: Row(children: [
          if (leading != null) ...[leading!, const SizedBox(width: Spacing.md)],
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: Theme.of(context).textTheme.titleSmall, maxLines: 2, overflow: TextOverflow.ellipsis),
              if (subtitle != null && subtitle!.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(subtitle!, style: Theme.of(context).textTheme.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
              ],
            ]),
          ),
          if (trailing != null) ...[const SizedBox(width: Spacing.sm), trailing!],
        ]),
      );
}
