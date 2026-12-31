import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';
import '../media/media_library.dart';
import '../media/media_screens.dart';

/// Where a search result (or any record) opens.
void openRecord(BuildContext context, EntityType type, Json r) {
  final id = r['id'] as String;
  final route = switch (type) {
    EntityType.taskItem => '/life/tasks/$id',
    EntityType.goal => '/life/goals/$id',
    EntityType.jobApplication => '/career/applications/$id',
    EntityType.learningRoadmap => '/career/roadmaps/$id',
    EntityType.project => '/dev/projects/$id',
    EntityType.devIssue => '/dev/bugs/$id',
    EntityType.projectRelease => '/dev/releases/$id',
    EntityType.deployment => '/dev/deployments/$id',
    EntityType.devTimeEntry => '/dev/time',
    EntityType.apiCollection => '/dev/api/collections/$id',
    EntityType.apiRequest => '/dev/api/requests/$id',
    EntityType.databaseInstance => '/dev/databases/$id',
    EntityType.savedQuery => '/dev/queries/$id',
    EntityType.infraAsset => '/dev/infra/$id',
    EntityType.monitoredEndpoint => '/dev/monitors/$id',
    EntityType.client => '/dev/clients/$id',
    EntityType.instrument => '/invest/instruments/$id',
    EntityType.pricePoint =>
      r['instrumentId'] == null
          ? null
          : '/invest/instruments/${r['instrumentId']}',
    EntityType.investmentTransaction =>
      r['investmentAccountId'] == null || r['instrumentId'] == null
          ? null
          : '/invest/holding/${r['investmentAccountId']}/${r['instrumentId']}',
    EntityType.investmentAccount => '/invest/accounts',
    EntityType.sipPlan => '/invest/sips',
    EntityType.watchlist || EntityType.watchlistItem => '/invest/watchlists',
    EntityType.priceAlert => '/invest/alerts',
    EntityType.researchNote => '/invest/journal/$id',
    EntityType.paperPortfolio => '/invest/paper/$id',
    EntityType.paperTrade =>
      r['paperPortfolioId'] == null
          ? null
          : '/invest/paper/${r['paperPortfolioId']}',
    EntityType.researchNoteRevision =>
      r['researchNoteId'] == null
          ? null
          : '/invest/journal/${r['researchNoteId']}',
    EntityType.investmentProfile => '/invest',
    EntityType.invoice => '/dev/invoices/$id',
    EntityType.quotation => '/dev/quotations/$id',
    EntityType.invoicePayment =>
      r['invoiceId'] == null ? null : '/dev/invoices/${r['invoiceId']}',
    EntityType.monitorIncident || EntityType.monitorResult =>
      r['endpointId'] == null ? null : '/dev/monitors/${r['endpointId']}',
    EntityType.dnsRecord =>
      r['domainAssetId'] == null ? null : '/dev/infra/${r['domainAssetId']}',
    EntityType.backupSchedule => '/dev/infra',
    EntityType.dbChangeRecord || EntityType.dbTable =>
      r['databaseId'] == null ? null : '/dev/databases/${r['databaseId']}',
    EntityType.codeSnippet => '/dev/snippets/$id',
    EntityType.snippetFile =>
      r['snippetId'] == null ? null : '/dev/snippets/${r['snippetId']}',
    EntityType.projectEnvironment =>
      r['projectId'] == null ? null : '/dev/projects/${r['projectId']}',
    EntityType.note when r['kind'] == 'knowledge' => '/dev/knowledge/$id',
    EntityType.note => '/knowledge/notes/$id',
    EntityType.learningEntry => '/knowledge/learned/$id',
    EntityType.libraryItem => '/knowledge/library/$id',
    EntityType.decisionEntry => '/life/decisions/$id',
    EntityType.architectureDiagram => '/dev/architecture/$id',
    EntityType.serviceIncident => '/dev/incidents/$id',
    EntityType.clientInteraction =>
      r['clientId'] == null ? null : '/dev/clients/${r['clientId']}',
    EntityType.periodReview when r['kind'] != 'custom' =>
      '/analytics/review?kind=${r['kind']}&start=${r['startDate']}',
    EntityType.assetItem => '/finance/assets',
    EntityType.salaryAllocation => '/finance/salary-plan',
    EntityType.exam => '/career/revision/exam/$id',
    EntityType.learningTopic => '/learning/$id',
    EntityType.skill => '/career/skills/$id',
    EntityType.financialAccount => '/finance/accounts/$id',
    _ => null,
  };
  if (route != null) {
    context.push(route);
  } else {
    openEditor(context, type, id: id);
  }
}

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  static const _historyKey = 'search.history';
  final _controller = TextEditingController();
  List<SearchResult> _results = const [];
  List<String> _history = const [];
  AppModule? _module;
  bool _searched = false;
  List<DeviceMedia> _media = const [];
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _loadHistory() async {
    final raw = await ref.read(databaseProvider).getValue(_historyKey);
    if (raw != null && mounted) {
      setState(() => _history = (jsonDecode(raw) as List).cast<String>());
    }
  }

  Future<void> _search(String term, {bool remember = false}) async {
    final generation = ++_generation;
    final results = await ref
        .read(localStoreProvider)
        .search(term, modules: _module == null ? null : {_module!});
    List<DeviceMedia> media = [];
    if (_module == null || _module == AppModule.life) {
      try {
        media = await ref.read(mediaLibraryProvider).search(term);
      } catch (_) {
        /* Android device media is optional. */
      }
    }
    if (!mounted || generation != _generation) return;
    setState(() {
      _results = results;
      _media = media;
      _searched = term.trim().length >= 2;
    });
    if (remember && term.trim().length >= 2) {
      final next = [
        term.trim(),
        ..._history.where((h) => h != term.trim()),
      ].take(10).toList();
      setState(() => _history = next);
      await ref.read(databaseProvider).setValue(_historyKey, jsonEncode(next));
    }
  }

  @override
  Widget build(BuildContext context) {
    final grouped = <EntityType, List<SearchResult>>{};
    for (final r in _results) {
      (grouped[r.type] ??= []).add(r);
    }
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _controller,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(
            hintText: 'Search tasks, notes, money, jobs, skills…',
            border: InputBorder.none,
            filled: false,
          ),
          onChanged: _search,
          onSubmitted: (v) => _search(v, remember: true),
        ),
        actions: [
          if (_controller.text.isNotEmpty)
            IconButton(
              tooltip: 'Clear',
              icon: const Icon(Icons.close),
              onPressed: () => setState(() {
                _controller.clear();
                _results = const [];
                _media = const [];
                _generation++;
                _searched = false;
              }),
            ),
        ],
      ),
      body: ListView(
        padding: Spacing.page,
        children: [
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('All'),
                selected: _module == null,
                onSelected: (_) {
                  setState(() => _module = null);
                  _search(_controller.text);
                },
              ),
              for (final m in const [
                AppModule.life,
                AppModule.finance,
                AppModule.career,
                AppModule.dev,
              ])
                ChoiceChip(
                  label: Text(m.label),
                  selected: _module == m,
                  onSelected: (_) {
                    setState(() => _module = m);
                    _search(_controller.text);
                  },
                ),
            ],
          ),
          if (!_searched && _history.isNotEmpty) ...[
            SectionHeader(
              'Recent searches',
              action: 'Clear',
              onAction: () async {
                setState(() => _history = const []);
                await ref.read(databaseProvider).removeValue(_historyKey);
              },
            ),
            for (final h in _history)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.history),
                title: Text(h),
                onTap: () {
                  _controller.text = h;
                  _search(h);
                },
              ),
          ],
          if (_searched && _results.isEmpty && _media.isEmpty)
            const SizedBox(
              height: 300,
              child: EmptyState(
                icon: Icons.search_off,
                title: 'No results',
                message: 'Search works offline across all your data. Allow device media from LifeOS → Media to include file names.',
              ),
            ),
          if (_media.isNotEmpty) ...[
            const SectionHeader('Media', icon: Icons.perm_media_outlined),
            for (final item in _media)
              ListTile(
                leading: Icon(
                  item.kind == MediaKind.music
                      ? Icons.music_note
                      : item.kind == MediaKind.videos
                      ? Icons.videocam
                      : Icons.photo,
                ),
                title: Text(item.name),
                subtitle: Text(item.kind.name),
                onTap: () => openMedia(context, ref, item),
              ),
          ],
          for (final entry in grouped.entries) ...[
            SectionHeader('${entry.key.label}s', icon: entry.key.module.icon),
            for (final r in entry.value)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: RecordTile(
                  accent: context.accentOf(entry.key.module),
                  title: r.title,
                  subtitle: r.snippet,
                  onTap: () {
                    _search(_controller.text, remember: true);
                    openRecord(context, r.type, r.record);
                  },
                ),
              ),
          ],
        ],
      ),
    );
  }
}
