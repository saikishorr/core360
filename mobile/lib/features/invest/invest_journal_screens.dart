import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/invest.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';

const decisionLabels = {'researching': 'Researching', 'watching': 'Watching', 'invested': 'Invested', 'rejected': 'Rejected', 'exited': 'Exited'};

/// Initial values for a new journal entry: the instrument and the latest recorded price as the "then" snapshot.
Json newResearchNote(DataSnapshot s, String? instrumentId) {
  final latest = instrumentId == null ? null : PortfolioMath.latestPrices(s[EntityType.pricePoint].where((p) => p['instrumentId'] == instrumentId))[instrumentId]?.$1;
  return {
    'instrumentId': ?instrumentId,
    'researchDate': AppTime.isoDate(AppTime.today()),
    'decision': 'researching',
    if (latest != null) 'priceAtResearchE4': latest.integer('priceE4'),
    if (latest != null) 'priceAtResearchDate': latest['priceDate'],
  };
}

int _heldUnits(DataSnapshot s, String instrumentId) => PortfolioView.of(s, AppTime.today()).open.where((h) => h.instrumentId == instrumentId).fold(0, (a, h) => a + h.position.quantityE4);

class JournalScreen extends ConsumerWidget {
  const JournalScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Research journal')),
      floatingActionButton: snap.value == null
          ? null
          : FloatingActionButton(
              tooltip: 'New research note',
              onPressed: () => openEditor(context, EntityType.researchNote, initial: newResearchNote(snap.value!, null)),
              backgroundColor: context.accentOf(AppModule.finance),
              foregroundColor: context.onAccent,
              child: const Icon(Icons.edit_note_rounded),
            ),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          final today = AppTime.today();
          final notes = s[EntityType.researchNote].toList()
            ..sort((a, b) {
              final d = (JournalMath.reviewDue(b, today) ? 1 : 0) - (JournalMath.reviewDue(a, today) ? 1 : 0);
              return d != 0 ? d : b.str('researchDate').compareTo(a.str('researchDate'));
            });
          if (notes.isEmpty) {
            return const EmptyState(
              icon: Icons.menu_book_outlined,
              title: 'No research notes yet',
              message: 'Write down why you are considering a company or fund before deciding: the thesis, the data it rests on, the risks, your valuation assumptions and what would make you change your mind. Reviews then compare it with what actually happened.',
            );
          }
          final due = notes.where((n) => JournalMath.reviewDue(n, today)).length;
          final text = Theme.of(context).textTheme;
          return ListView(padding: Spacing.page, children: [
            if (due > 0) AppCard(accent: AppColors.warning, child: Text('$due thesis review(s) due.', style: text.bodyMedium)),
            for (final n in notes)
              RecordTile(
                leading: Icon(JournalMath.reviewDue(n, today) ? Icons.rate_review_outlined : Icons.menu_book_outlined, color: JournalMath.reviewDue(n, today) ? AppColors.warning : null),
                title: n.strOrNull('title') ?? s.byId(EntityType.instrument, n['instrumentId'] as String?)?.str('name') ?? 'Research note',
                subtitle: [
                  if (n.strOrNull('title') != null) s.byId(EntityType.instrument, n['instrumentId'] as String?)?.str('name') ?? '',
                  decisionLabels[n['decision']] ?? n.str('decision'),
                  'researched ${DateFmt.date(n.date('researchDate')!)}',
                  if (JournalMath.isOpen(n.strOrNull('decision'))) 'review ${DateFmt.date(JournalMath.nextReview(n))}',
                ].where((x) => x.isNotEmpty).join(' · '),
                onTap: () => context.push('/invest/journal/${n.id}'),
              ),
            const SizedBox(height: 88),
          ]);
        },
      ),
    );
  }
}

class ResearchNoteScreen extends ConsumerWidget {
  const ResearchNoteScreen({super.key, required this.id});

  final String id;

  Future<void> _markReviewed(BuildContext context, LocalStore store, Json n) async {
    await store.save(EntityType.researchNote, {...n, 'lastReviewedOn': AppTime.isoDate(AppTime.today()), 'nextReviewOn': null});
    if (context.mounted) showSnack(context, 'Reviewed – next review in ${JournalMath.defaultReviewDays} days');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Research note'), actions: [
        IconButton(tooltip: 'Edit note', icon: const Icon(Icons.edit_outlined), onPressed: () => openEditor(context, EntityType.researchNote, id: id)),
      ]),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          final n = s.byId(EntityType.researchNote, id);
          if (n == null) return const EmptyState(icon: Icons.search_off_rounded, title: 'Not found');
          final today = AppTime.today();
          final text = Theme.of(context).textTheme;
          final instrumentId = n.str('instrumentId');
          final inst = s.byId(EntityType.instrument, instrumentId);
          final latest = PortfolioMath.latestPrices(s[EntityType.pricePoint].where((p) => p['instrumentId'] == instrumentId))[instrumentId]?.$1;
          final then = n.intOrNull('priceAtResearchE4');
          final change = then == null || latest == null ? null : InvestMath.returnBps(latest.integer('priceE4') - then, then);
          final horizon = JournalMath.horizonElapsedBps(n, today);
          final held = _heldUnits(s, instrumentId);
          final revisions = s[EntityType.researchNoteRevision].where((r) => r['researchNoteId'] == id).toList()..sort((a, b) => b.str('capturedAtUtc').compareTo(a.str('capturedAtUtc')));
          Widget section(String title, String? body) => body == null || body.trim().isEmpty
              ? const SizedBox.shrink()
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [SectionHeader(title), AppCard(child: SelectableText(body, style: text.bodyMedium))]);
          return ListView(padding: Spacing.page, children: [
            Text(n.strOrNull('title') ?? inst?.str('name') ?? 'Research note', style: text.titleLarge),
            const SizedBox(height: 4),
            Text([inst?.str('name') ?? '', decisionLabels[n['decision']] ?? '', 'researched ${DateFmt.date(n.date('researchDate')!)}'].where((x) => x.isNotEmpty).join(' · '), style: text.bodySmall),
            const SectionHeader('Then vs now'),
            AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(then == null ? 'No price was recorded when you wrote this.' : 'Price at research: ${InvestMath.formatPrice(then)}${n.strOrNull('priceAtResearchDate') == null ? '' : ' (${n.str('priceAtResearchDate')})'}', style: text.bodyMedium),
                Text(latest == null ? 'No current price recorded.' : 'Latest recorded: ${InvestMath.formatPrice(latest.integer('priceE4'))} (${latest.str('source')}, ${latest.str('priceDate')})', style: text.bodyMedium),
                if (change != null)
                  Text('${change >= 0 ? 'Up' : 'Down'} ${InvestMath.formatBps(change.abs())} since research', style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600, color: change >= 0 ? AppColors.success : AppColors.danger)),
                Text(held > 0 ? 'You hold ${InvestMath.formatQuantity(held)} units.' : 'Not currently held.', style: text.bodySmall),
                if (horizon != null) ...[
                  const SizedBox(height: Spacing.sm),
                  ProgressLine(value: horizon / 10000, color: context.accentOf(AppModule.finance), label: 'Planned duration elapsed'),
                ],
                const SizedBox(height: Spacing.sm),
                Text('A price move alone does not confirm or break a thesis – compare it with "Reconsider if" below.', style: text.bodySmall),
              ]),
            ),
            if (JournalMath.isOpen(n.strOrNull('decision')))
              Padding(
                padding: const EdgeInsets.only(top: Spacing.md),
                child: Row(children: [
                  Expanded(child: Text(JournalMath.reviewDue(n, today) ? 'Review due' : 'Next review ${DateFmt.date(JournalMath.nextReview(n))}', style: text.bodyMedium)),
                  FilledButton.icon(onPressed: () => _markReviewed(context, ref.read(localStoreProvider), n), icon: const Icon(Icons.done_rounded), label: const Text('Mark reviewed')),
                ]),
              ),
            section('Investment thesis', n.strOrNull('thesis')),
            section('Supporting data', n.strOrNull('supportingData')),
            section('Expected developments', n.strOrNull('expectedDevelopments')),
            section('Risks', n.strOrNull('risks')),
            section('Valuation assumptions', n.strOrNull('valuationAssumptions')),
            section('Reconsider if…', n.strOrNull('reconsiderIf')),
            section('What actually happened', n.strOrNull('reviewNotes')),
            if (n.intOrNull('plannedHorizonMonths') != null) Padding(padding: const EdgeInsets.only(top: Spacing.md), child: Text('Planned duration: ${n.integer('plannedHorizonMonths')} months', style: text.bodySmall)),
            if (revisions.isNotEmpty) ...[
              SectionHeader('Earlier versions (${revisions.length})'),
              for (final r in revisions)
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: Text('Before ${DateFmt.dateTime(AppTime.local(r.utc('capturedAtUtc')!))}'),
                  subtitle: Text(decisionLabels[r['decision']] ?? r.str('decision')),
                  children: [
                    for (final (label, key) in const [('Thesis', 'thesis'), ('Expected developments', 'expectedDevelopments'), ('Risks', 'risks'), ('Valuation assumptions', 'valuationAssumptions'), ('Reconsider if', 'reconsiderIf')])
                      if ((r.strOrNull(key) ?? '').isNotEmpty && r[key] != n[key])
                        ListTile(contentPadding: EdgeInsets.zero, title: Text(label, style: text.labelLarge), subtitle: Text(r.str(key))),
                  ],
                ),
            ],
            const SizedBox(height: 48),
          ]);
        },
      ),
    );
  }
}
