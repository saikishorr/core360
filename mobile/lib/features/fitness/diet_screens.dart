import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';

import '../../core/db/local_store.dart';
import '../../core/domain/fitness.dart';
import '../../core/domain/fitness_data.dart';
import '../../core/domain/fitness_reschedule.dart';
import '../../core/domain/gain_program.dart';
import '../../core/domain/snapshot.dart';
import '../../core/entities/entity_types.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/widgets.dart';
import '../common/entity_list_screen.dart';
import 'fitness_forms.dart';

export '../../core/domain/fitness_data.dart' show plateLogId;

final dietRoutes = <RouteBase>[
  GoRoute(path: '/life/diet', builder: (_, _) => const TodayPlateScreen()),
  GoRoute(path: '/life/diet/plan', builder: (_, _) => const MealPlanScreen()),
  GoRoute(path: '/life/diet/grocery', builder: (_, _) => const GroceryScreen()),
  GoRoute(path: '/life/diet/foods', builder: (_, _) => const FoodsScreen()),
  GoRoute(path: '/life/diet/log', builder: (_, _) => const LogFoodScreen()),
];

/// Is [food] forbidden on [date] by an active diet rule?
bool forbiddenOn(DataSnapshot s, Json food, DateTime date) => DietRules.isForbiddenOn(food.str('dietClass'), weekdayOf(date), s[EntityType.dietRule]);

class NutritionRing extends StatelessWidget {
  const NutritionRing({super.key, required this.label, required this.value, required this.target, required this.unit, required this.color, this.size = 112});

  final String label;
  final double value;
  final int target;
  final String unit;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = target <= 0 ? 0.0 : (value / target).clamp(0, 1).toDouble();
    return Semantics(
      label: '$label ${value.round()} of $target $unit, estimate',
      child: ExcludeSemantics(
        child: Column(
          children: [
            SizedBox(
              width: size,
              height: size,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  SizedBox(
                    width: size,
                    height: size,
                    child: CircularProgressIndicator(value: p, strokeWidth: 10, color: color, backgroundColor: color.withValues(alpha: 0.15)),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('${value.round()}', style: Theme.of(context).textTheme.titleLarge),
                      Text('of $target $unit', style: Theme.of(context).textTheme.labelSmall),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Text('$label ≈', style: Theme.of(context).textTheme.labelMedium),
          ],
        ),
      ),
    );
  }
}

class TodayPlateScreen extends ConsumerStatefulWidget {
  const TodayPlateScreen({super.key});

  @override
  ConsumerState<TodayPlateScreen> createState() => _TodayPlateScreenState();
}

class _TodayPlateScreenState extends ConsumerState<TodayPlateScreen> {
  DateTime _day = AppTime.today();
  bool _explain = false;

  Future<void> _tick(DataSnapshot s, PlateSlot slot, PlateItem item, bool on, {Json? swapTo}) async {
    final store = ref.read(localStoreProvider);
    final id = plateLogId(_day, item.item.id);
    if (!on) {
      await store.remove(EntityType.healthRecord, id);
      return;
    }
    final food = swapTo ?? item.food;
    if (forbiddenOn(s, food, _day) && mounted) {
      final ok = await confirmDestructive(
        context,
        title: 'Not on your plan today',
        message: '${food.str('name')} is ${dietClassLabels[food['dietClass']]} – your ${weekdayLabels[weekdayOf(_day)]} rule avoids it. Log it anyway?',
        confirm: 'Log anyway',
      );
      if (!ok) return;
    }
    await store.save(EntityType.healthRecord, {'id': id, ...mealLog(food, item.servings, _day, slotName: slot.slot.str('name'), mealSlotItemId: item.item.id)});
  }

  Future<void> _tickAll(DataSnapshot s, PlateSlot slot, Set<String> logged) async {
    for (final item in slot.items) {
      if (!logged.contains(plateLogId(_day, item.item.id))) await _tick(s, slot, item, true);
    }
  }

  Future<void> _swap(DataSnapshot s, PlateSlot slot, PlateItem item) async {
    final options = s[EntityType.foodItem].where((f) => f['dietClass'] == item.food['dietClass'] && f.id != item.food.id && f['category'] != 'Add-on').toList()
      ..sort((a, b) => a.str('name').compareTo(b.str('name')));
    final picked = await showModalBottomSheet<(Json, bool)>(
      context: context,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(c).height * 0.7,
          child: ListView(
            children: [
              ListTile(
                title: Text('Swap ${item.food.str('name')}', style: Theme.of(c).textTheme.titleLarge),
                subtitle: Text('Same diet class (${dietClassLabels[item.food['dietClass']]})'),
              ),
              for (final f in options)
                ListTile(
                  title: Text(f.str('name')),
                  subtitle: Text('${f.str('servingDescription')} · ≈ ${f.dbl('kcal').round()} kcal · ${f.dbl('proteinG').toStringAsFixed(1)} g protein'),
                  trailing: Wrap(
                    spacing: 4,
                    children: [
                      TextButton(onPressed: () => Navigator.pop(c, (f, false)), child: const Text('Today')),
                      TextButton(onPressed: () => Navigator.pop(c, (f, true)), child: const Text('In plan')),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked == null) return;
    final (food, inPlan) = picked;
    if (inPlan) {
      await ref.read(localStoreProvider).save(EntityType.mealSlotItem, {...item.item, 'foodItemId': food.id});
    } else {
      await _tick(s, slot, item, true, swapTo: food);
    }
  }

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(snapshotProvider);
    final c = context.accentOf(AppModule.life);
    return Scaffold(
      appBar: AppBar(
        title: Text(AppTime.sameDay(_day, AppTime.today()) ? 'Today’s plate' : DateFmt.day(_day)),
        actions: [
          IconButton(tooltip: 'Previous day', icon: const Icon(Icons.chevron_left), onPressed: () => setState(() => _day = _day.subtract(const Duration(days: 1)))),
          IconButton(tooltip: 'Next day', icon: const Icon(Icons.chevron_right), onPressed: () => setState(() => _day = _day.add(const Duration(days: 1)))),
          PopupMenuButton<String>(
            tooltip: 'More',
            onSelected: (v) => context.push(v),
            itemBuilder: (_) => const [
              PopupMenuItem(value: '/life/diet/plan', child: Text('Edit meal plan')),
              PopupMenuItem(value: '/life/diet/grocery', child: Text('Weekly grocery list')),
              PopupMenuItem(value: '/life/diet/foods', child: Text('Foods')),
              PopupMenuItem(value: '/life/fitness/setup', child: Text('Diet setup')),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: c,
        foregroundColor: context.onAccent,
        onPressed: () => context.push('/life/diet/log'),
        icon: const Icon(Icons.add),
        label: const Text('Log food'),
      ),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          final plate = DayPlate.of(s, _day);
          final t = Theme.of(context).textTheme;
          final iso = AppTime.isoDate(_day);
          final logged = {for (final r in s[EntityType.healthRecord].where((r) => r['metric'] == 'meal' && r['date'] == iso)) r.id};
          final water = s[EntityType.healthRecord].where((r) => r['metric'] == 'water' && r['date'] == iso).fold(0.0, (a, r) => a + r.dbl('value'));
          final waterTarget = waterTargetMl(s, _day);
          final shake = s[EntityType.foodItem].where((f) => f['category'] == 'Add-on').firstOrNull;
          final rules = s[EntityType.dietRule].where((r) => r['isActive'] != false && r['dayOfWeek'] == weekdayOf(_day)).toList();
          if (plate.slots.isEmpty && plate.target == null) {
            return EmptyState(
              icon: Icons.restaurant_menu,
              title: 'Set up your diet',
              message: 'Enter sex, birth year, height and weight to get a calculated target and a weight-gain plan.',
              actionLabel: 'Set up',
              onAction: () => context.push('/life/fitness/setup'),
            );
          }
          final weekday = weekdayOf(_day);
          return ListView(
            padding: pagePadding(context),
            children: [
              Pill(FitnessData.profile(s)?['fitnessGoal'] == 'lose' ? 'Losing' : 'Gaining'),
              if (rules.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: Spacing.sm),
                  child: AppCard(
                    accent: AppColors.success,
                    child: Text(
                      'Veg day: no ${rules.any((r) => r['treatEggAsNonVeg'] != false) ? 'non-veg or eggs' : 'non-veg'} on ${weekdayLabels[weekdayOf(_day)]}. Today’s plan already follows it.',
                    ),
                  ),
                ),
              AppCard(
                child: Column(
                  children: [
                    if (plate.target == null)
                      Text('Finish the diet setup (missing: ${plate.missing.join(', ')}) to see your calculated target.', style: t.bodyMedium)
                    else
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          NutritionRing(label: 'kcal', value: plate.loggedKcal, target: plate.target!.targetKcal, unit: 'kcal', color: c),
                          NutritionRing(label: 'Protein', value: plate.loggedProtein, target: plate.target!.proteinG, unit: 'g', color: AppColors.success),
                        ],
                      ),
                    if (plate.target != null) ...[
                      const SizedBox(height: Spacing.sm),
                      Text(
                        'Plan ≈ ${plate.plateKcal.round()} kcal${plate.factor == 1 ? '' : ' (roti, rice, milk and peanuts × ${plate.factor.toStringAsFixed(2)})'} · all figures are estimates',
                        style: t.bodySmall,
                        textAlign: TextAlign.center,
                      ),
                      TextButton(onPressed: () => setState(() => _explain = !_explain), child: Text(_explain ? 'Hide the calculation' : 'How is this calculated?')),
                      if (_explain)
                        for (final (k, v) in plate.inputs)
                          Row(
                            children: [
                              Expanded(child: Text(k, style: t.bodySmall)),
                              Text(v, style: t.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
                            ],
                          ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: Spacing.sm),
              AppCard(
                child: Row(
                  children: [
                    const Icon(Icons.water_drop_outlined),
                    const SizedBox(width: Spacing.sm),
                    Expanded(
                      child: Text(
                        'Water ${(water / 1000).toStringAsFixed(2)} of ${(waterTarget / 1000).toStringAsFixed(1)} l${waterTarget > 2500 ? ' (+500 ml on workout days)' : ''}',
                      ),
                    ),
                    TextButton(
                      onPressed: () => ref.read(localStoreProvider).save(EntityType.healthRecord, {'date': iso, 'metric': 'water', 'value': 250, 'unit': 'ml', 'source': 'manual'}),
                      child: const Text('+250 ml'),
                    ),
                  ],
                ),
              ),
              if (FitnessData.profile(s)?['fitnessGoal'] != 'lose' &&
                  plate.target != null &&
                  shake != null &&
                  plate.loggedKcal < plate.target!.targetKcal - 400 &&
                  AppTime.sameDay(_day, AppTime.today()) &&
                  AppTime.now().hour >= 17)
                Padding(
                  padding: const EdgeInsets.only(top: Spacing.sm),
                  child: AppCard(
                    accent: AppColors.info,
                    child: Row(
                      children: [
                        Expanded(child: Text('Short of today’s target? ${shake.str('name')} adds ≈ ${shake.dbl('kcal').round()} kcal (estimate).')),
                        TextButton(
                          onPressed: () => ref.read(localStoreProvider).save(EntityType.healthRecord, mealLog(shake, 1, _day, slotName: 'Add-on')),
                          child: const Text('Log it'),
                        ),
                      ],
                    ),
                  ),
                ),
              for (final m in missedMeals(s, plate, AppTime.nowUtc())) MissedMealCard(meal: m, plate: plate),
              for (final slot in plate.slots) ...[
                SectionHeader(
                  '${slot.slot.str('name')}${slot.block == null ? '' : ' · ${DateFmt.time(AppTime.local(slot.block!.utc('startUtc')!))}'}',
                  icon: Icons.restaurant_outlined,
                  action: slot.items.any((i) => !logged.contains(plateLogId(_day, i.item.id))) ? 'Ate all' : null,
                  onAction: () => _tickAll(s, slot, logged),
                ),
                if (slot.items.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Spacing.xs),
                    child: Text(
                      '≈ ${slot.kcal.round()} kcal · protein ${slot.protein.round()} g · carbs ${slot.carbs.round()} g · fat ${slot.fat.round()} g',
                      style: t.bodySmall,
                    ),
                  ),
                for (final item in slot.items)
                  CheckboxListTile(
                    value: logged.contains(plateLogId(_day, item.item.id)),
                    onChanged: (v) => _tick(s, slot, item, v ?? false),
                    title: Text(
                      '${item.food.str('name')} × ${item.servings == item.servings.roundToDouble() ? item.servings.toStringAsFixed(0) : item.servings.toStringAsFixed(1)}',
                    ),
                    subtitle: Text(
                      '${item.food.str('servingDescription')} · ≈ ${item.kcal.round()} kcal · P ${item.protein.toStringAsFixed(1)} · C ${item.carbs.toStringAsFixed(0)} · F ${item.fat.toStringAsFixed(1)} g${item.scaled ? ' · scaled' : ''}',
                    ),
                    secondary: IconButton(tooltip: 'Swap ${item.food.str('name')}', icon: const Icon(Icons.swap_horiz), onPressed: () => _swap(s, slot, item)),
                  ),
                if (slot.items.isNotEmpty) MealTips(snapshot: s, slot: slot, weekday: weekday),
              ],
              const SizedBox(height: 96),
            ],
          );
        },
      ),
    );
  }
}

/// Collapsed preparation tips and cheaper swaps for one meal.
class MealTips extends StatelessWidget {
  const MealTips({super.key, required this.snapshot, required this.slot, required this.weekday});

  final DataSnapshot snapshot;
  final PlateSlot slot;
  final String weekday;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    String servings(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
    final lines = <Widget>[];
    for (final i in slot.items) {
      final tip = MealGuidance.tip(i.food, i.item);
      final swaps = MealGuidance.alternatives(snapshot, i.food, i.servings, weekday);
      if (tip == null && swaps.isEmpty) continue;
      lines.addAll([
        Text(i.food.str('name'), style: t.titleSmall),
        if (tip != null) Text(tip),
        if (swaps.isNotEmpty)
          Text('Affordable swap, about the same calories: ${swaps.map((x) => '${x.$1.str('name')} × ${servings(x.$2)} (${x.$1.str('servingDescription')})').join(' or ')}', style: t.bodySmall),
        const SizedBox(height: Spacing.sm),
      ]);
    }
    if (lines.isEmpty) return const SizedBox.shrink();
    return ExpansionTile(
      title: Text('Preparation and swaps', style: t.bodyMedium),
      tilePadding: const EdgeInsets.symmetric(horizontal: Spacing.lg),
      childrenPadding: const EdgeInsets.fromLTRB(Spacing.lg, 0, Spacing.lg, Spacing.sm),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: lines,
    );
  }
}

/// A meal whose time has passed with nothing ticked: move it, or spread its calories over the meals that are left.
class MissedMealCard extends ConsumerWidget {
  const MissedMealCard({super.key, required this.meal, required this.plate});

  final MissedMeal meal;
  final DayPlate plate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = meal.slot.slot.str('name');
    final at = meal.moveTo;
    final kcal = meal.slot.kcal.round();
    final next = meal.next?.slot.str('name');
    Future<void> run(Future<void> Function() action) async {
      try {
        await action();
      } catch (_) {
        if (context.mounted) showSnack(context, 'Could not update the meal. Please try again.', error: true);
      }
    }

    return Padding(
      padding: const EdgeInsets.only(top: Spacing.sm),
      child: AppCard(
        accent: AppColors.warning,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$name was not logged', style: Theme.of(context).textTheme.titleSmall),
            Text(
              at != null
                  ? 'If you missed it, there is time for it at ${DateFmt.time(AppTime.local(at))}. If you ate it, tick it below.'
                  : 'If you missed it, add its ≈ $kcal kcal to ${next == null ? 'tomorrow by eating as planned – there is no need to catch up' : '$next and later meals (extra roti, rice, milk or peanuts)'}. If you ate it, tick it below.',
            ),
            Wrap(
              spacing: Spacing.sm,
              children: [
                if (at != null)
                  FilledButton.tonal(onPressed: () => run(() => moveMeal(ref.read(localStoreProvider), meal.slot.block!, at)), child: Text('Move to ${DateFmt.time(AppTime.local(at))}')),
                TextButton(onPressed: () => run(() => skipBlock(ref.read(localStoreProvider), meal.slot.block!)), child: const Text('Skip')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Days → slots → items; every change goes through the editor (Saturday rule checked there and on the server).
class MealPlanScreen extends ConsumerWidget {
  const MealPlanScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Meal plan')),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          final plan = activeMealPlan(s[EntityType.mealPlan]);
          if (plan == null) {
            return EmptyState(icon: Icons.restaurant_menu, title: 'No active meal plan', actionLabel: 'Set up', onAction: () => context.push('/life/fitness/setup'));
          }
          final foods = s.index(EntityType.foodItem);
          final days = s[EntityType.mealPlanDay].where((d) => d['mealPlanId'] == plan.id).toList()
            ..sort((a, b) => weekdays.indexOf(a.str('dayOfWeek')).compareTo(weekdays.indexOf(b.str('dayOfWeek'))));
          return ListView(
            padding: pagePadding(context),
            children: [
              Pill(FitnessData.profile(s)?['fitnessGoal'] == 'lose' ? 'Losing' : 'Gaining'),
              RecordTile(
                title: plan.str('name'),
                subtitle: plan.strOrNull('notes'),
                trailing: const Icon(Icons.edit_outlined),
                onTap: () => openEditor(context, EntityType.mealPlan, id: plan.id),
              ),
              for (final d in days)
                ExpansionTile(
                  title: Text(weekdayLabels[d['dayOfWeek']] ?? d.str('dayOfWeek')),
                  subtitle: Text(() {
                    final kcal = s[EntityType.mealSlot]
                        .where((m) => m['mealPlanDayId'] == d.id)
                        .expand((m) => s[EntityType.mealSlotItem].where((i) => i['mealSlotId'] == m.id))
                        .fold(0.0, (a, i) => a + (foods[i['foodItemId']]?.dbl('kcal') ?? 0) * i.dbl('servings', 1));
                    return 'Base ≈ ${kcal.round()} kcal before scaling';
                  }()),
                  children: [
                    for (final m in s[EntityType.mealSlot].where((m) => m['mealPlanDayId'] == d.id).toList()..sort((a, b) => a.dbl('sortOrder').compareTo(b.dbl('sortOrder')))) ...[
                      ListTile(
                        dense: true,
                        title: Text(m.str('name'), style: Theme.of(context).textTheme.titleSmall),
                        subtitle: Text(
                          '${mealAnchorLabels[m['anchor']] ?? m['anchor']} ${m.integer('offsetMinutes') >= 0 ? '+' : ''}${m.integer('offsetMinutes')} min${m.flag('reminderEnabled') ? ' · reminder' : ''}',
                        ),
                        trailing: IconButton(
                          tooltip: 'Add food to ${m.str('name')}',
                          icon: const Icon(Icons.add),
                          onPressed: () => openEditor(context, EntityType.mealSlotItem, initial: {'mealSlotId': m.id}),
                        ),
                        onTap: () => openEditor(context, EntityType.mealSlot, id: m.id),
                      ),
                      for (final i in s[EntityType.mealSlotItem].where((i) => i['mealSlotId'] == m.id))
                        ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.only(left: 32, right: 16),
                          title: Text('${foods[i['foodItemId']]?.str('name') ?? 'Food'} × ${i.dbl('servings', 1)}'),
                          subtitle: Text(dietClassLabels[foods[i['foodItemId']]?['dietClass']] ?? ''),
                          onTap: () => openEditor(context, EntityType.mealSlotItem, id: i.id),
                        ),
                    ],
                    TextButton.icon(
                      onPressed: () => openEditor(context, EntityType.mealSlot, initial: {'mealPlanDayId': d.id}),
                      icon: const Icon(Icons.add),
                      label: const Text('Add slot'),
                    ),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }
}

class GroceryScreen extends ConsumerWidget {
  const GroceryScreen({super.key});

  Future<void> _draft(BuildContext context, WidgetRef ref) async {
    final controller = TextEditingController();
    final amount = await showDialog<int>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Grocery draft'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Creates a draft in FinTrack → Payments to confirm. It never posts on its own – confirm it after you shop.'),
            TextField(
              controller: controller,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Estimated amount', prefixText: '₹ '),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, MoneyFmt.parse(controller.text)), child: const Text('Create draft')),
        ],
      ),
    );
    controller.dispose();
    if (amount == null || amount <= 0) return;
    final today = AppTime.today();
    final monday = today.subtract(Duration(days: today.weekday - 1));
    await ref.read(localStoreProvider).save(EntityType.transactionDraft, {
      'id': const Uuid().v5(Namespace.url.value, 'core360:fitness:grocery-draft:${AppTime.isoDate(monday)}'),
      'status': 'pending',
      'direction': 'debit',
      'kind': 'payment',
      'amountMinor': amount,
      'currency': 'INR',
      'merchant': 'Weekly groceries (meal plan)',
      'occurredAtUtc': AppTime.isoUtc(AppTime.nowUtc()),
      'sourceApp': 'Core360 meal plan',
      'dedupeKey': 'grocery:${AppTime.isoDate(monday)}',
    });
    if (context.mounted) showSnack(context, 'Draft created – confirm it in FinTrack after shopping');
  }

  Future<void> _share(List<GroceryLine> lines) async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/core360-grocery-${AppTime.isoDate(AppTime.today())}.csv');
    await file.writeAsString(groceryCsv(lines));
    await SharePlus.instance.share(ShareParams(files: [XFile(file.path)], subject: 'Weekly grocery list'));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Weekly grocery list'),
        actions: [
          IconButton(
            tooltip: 'Export as CSV',
            icon: const Icon(Icons.ios_share),
            onPressed: () {
              final s = snap.value;
              if (s != null) _share(groceryList(s, factor: DayPlate.of(s, AppTime.today()).factor));
            },
          ),
        ],
      ),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          final lines = groceryList(s, factor: DayPlate.of(s, AppTime.today()).factor);
          if (lines.isEmpty) return const EmptyState(icon: Icons.shopping_basket_outlined, title: 'No meal plan yet', message: 'Run the fitness setup to get a weekly plan.');
          final byCat = <String, List<GroceryLine>>{};
          for (final l in lines) {
            (byCat[l.category] ??= []).add(l);
          }
          return ListView(
            padding: pagePadding(context),
            children: [
              Pill(FitnessData.profile(s)?['fitnessGoal'] == 'lose' ? 'Losing' : 'Gaining'),
              const Text('Quantities for 7 days of the active plan, portions scaled to today’s target. Approximate.'),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(onPressed: () => _draft(context, ref), icon: const Icon(Icons.receipt_long_outlined), label: const Text('Create FinTrack grocery draft')),
              ),
              for (final e in byCat.entries) ...[
                SectionHeader(e.key),
                for (final l in e.value)
                  ListTile(
                    dense: true,
                    title: Text(l.food.str('name')),
                    trailing: Text(l.quantity >= 1000 ? '${(l.quantity / 1000).toStringAsFixed(1)} ${l.unit == 'ml' ? 'l' : 'kg'}' : '${l.quantity.round()} ${l.unit}'),
                    subtitle: Text(
                      '${l.servings == l.servings.roundToDouble() ? l.servings.toStringAsFixed(0) : l.servings.toStringAsFixed(1)} × ${l.food.str('servingDescription')}',
                    ),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class FoodsScreen extends StatelessWidget {
  const FoodsScreen({super.key});

  @override
  Widget build(BuildContext context) => EntityListScreen(
    type: EntityType.foodItem,
    title: 'Foods',
    emptyIcon: Icons.restaurant_outlined,
    header: (context, _) => const Padding(
      padding: EdgeInsets.only(bottom: Spacing.sm),
      child: Text('Values are approximate – edit them to match your home recipes.'),
    ),
    filters: const [ListFilter('All', _all), ListFilter('Veg', _veg), ListFilter('Egg', _egg), ListFilter('Non-veg', _nonVeg)],
    groupBy: (f) => f.str('category', 'Other'),
    tileBuilder: (context, f) => RecordTile(
      title: f.str('name'),
      subtitle:
          '${f.str('servingDescription')} · ≈ ${f.dbl('kcal').round()} kcal · P ${f.dbl('proteinG').toStringAsFixed(1)} · C ${f.dbl('carbsG').toStringAsFixed(0)} · F ${f.dbl('fatG').toStringAsFixed(1)} g',
      trailing: Pill(
        dietClassLabels[f['dietClass']] ?? '',
        color: f['dietClass'] == 'veg'
            ? AppColors.success
            : f['dietClass'] == 'egg'
            ? AppColors.warning
            : AppColors.danger,
      ),
      onTap: () => openEditor(context, EntityType.foodItem, id: f.id),
    ),
  );
}

bool _all(Json _) => true;
bool _veg(Json f) => f['dietClass'] == 'veg';
bool _egg(Json f) => f['dietClass'] == 'egg';
bool _nonVeg(Json f) => f['dietClass'] == 'nonVeg';

/// Meal-log quick add: pick a food and servings; warns when a diet rule forbids it today.
class LogFoodScreen extends ConsumerStatefulWidget {
  const LogFoodScreen({super.key});

  @override
  ConsumerState<LogFoodScreen> createState() => _LogFoodScreenState();
}

class _LogFoodScreenState extends ConsumerState<LogFoodScreen> {
  String _query = '';
  double _servings = 1;

  Future<void> _log(DataSnapshot s, Json food) async {
    final today = AppTime.today();
    if (forbiddenOn(s, food, today)) {
      final ok = await confirmDestructive(
        context,
        title: 'Not on your plan today',
        message: '${food.str('name')} is ${dietClassLabels[food['dietClass']]} – your ${weekdayLabels[weekdayOf(today)]} rule avoids it. Log it anyway?',
        confirm: 'Log anyway',
      );
      if (!ok) return;
    }
    await ref.read(localStoreProvider).save(EntityType.healthRecord, mealLog(food, _servings, today));
    if (mounted) {
      showSnack(context, 'Logged ${food.str('name')} (≈ ${(food.dbl('kcal') * _servings).round()} kcal estimate)');
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(snapshotProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Log food')),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          final today = AppTime.today();
          final foods = s[EntityType.foodItem].where((f) => _query.isEmpty || f.str('name').toLowerCase().contains(_query.toLowerCase())).toList()
            ..sort((a, b) => a.str('name').compareTo(b.str('name')));
          return Column(
            children: [
              Padding(
                padding: Spacing.page,
                child: Column(
                  children: [
                    TextField(
                      decoration: const InputDecoration(labelText: 'Search foods', prefixIcon: Icon(Icons.search)),
                      onChanged: (v) => setState(() => _query = v),
                    ),
                    Row(
                      children: [
                        const Text('Servings'),
                        Expanded(
                          child: Slider(value: _servings, min: 0.5, max: 5, divisions: 9, label: _servings.toStringAsFixed(1), onChanged: (v) => setState(() => _servings = v)),
                        ),
                        Text(_servings.toStringAsFixed(1)),
                      ],
                    ),
                  ],
                ),
              ),
              Expanded(
                child: foods.isEmpty
                    ? const EmptyState(icon: Icons.restaurant_outlined, title: 'No foods', message: 'Run the fitness setup or add foods.')
                    : ListView(
                        children: [
                          for (final f in foods)
                            ListTile(
                              title: Text(f.str('name')),
                              subtitle: Text('${f.str('servingDescription')} · ≈ ${f.dbl('kcal').round()} kcal${forbiddenOn(s, f, today) ? ' · not on today’s plan' : ''}'),
                              trailing: forbiddenOn(s, f, today) ? Icon(Icons.warning_amber_rounded, color: context.dangerText, semanticLabel: 'Not allowed today') : null,
                              onTap: () => _log(s, f),
                            ),
                        ],
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}
