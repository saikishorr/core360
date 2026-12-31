import 'package:uuid/uuid.dart';

import 'dart:math' as math;

import '../db/local_store.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';

/// Device-side mirrors of the server's domain calculators so every figure is available offline.
/// Keep in sync with backend/src/Core360.Domain/Common/DomainServices.cs (covered by unit tests on both sides).
/// How much must be put aside to reach a savings target before a date (the target date itself is excluded).
/// Mirrors the server's SavingsPlanCalculator; amounts are rounded up so the target is never missed.
final class SavingsPace {
  const SavingsPace(
    this.daysLeft,
    this.perDayMinor,
    this.perWeekMinor,
    this.perMonthMinor,
  );

  final int daysLeft;
  final int perDayMinor;
  final int perWeekMinor;
  final int perMonthMinor;

  /// Null when nothing remains to be saved or no days are left.
  static SavingsPace? of(
    int remainingMinor,
    DateTime today,
    DateTime targetDate,
  ) {
    final days = DateTime.utc(
      targetDate.year,
      targetDate.month,
      targetDate.day,
    ).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
    if (remainingMinor <= 0 || days <= 0) return null;
    int ceilDiv(int a, int b) => (a + b - 1) ~/ b;
    return SavingsPace(
      days,
      ceilDiv(remainingMinor, days),
      math.min(remainingMinor, ceilDiv(remainingMinor * 7, days)),
      math.min(remainingMinor, ceilDiv(remainingMinor * 365, days * 12)),
    );
  }
}

abstract final class ShiftCalc {
  /// UTC interval for a shift starting on local [date]. End <= start means the shift ends the next day.
  static (DateTime, DateTime) interval(
    DateTime date,
    String startHms,
    String endHms,
  ) {
    final s = _parse(startHms);
    final e = _parse(endHms);
    final crosses = e.$1 * 60 + e.$2 <= s.$1 * 60 + s.$2;
    final endDate = crosses ? date.add(const Duration(days: 1)) : date;
    return (
      AppTime.toUtc(DateTime(date.year, date.month, date.day, s.$1, s.$2)),
      AppTime.toUtc(
        DateTime(endDate.year, endDate.month, endDate.day, e.$1, e.$2),
      ),
    );
  }

  static int workedMinutes(Json shift) {
    if (const {
      'leave',
      'holiday',
      'off',
      'cancelled',
    }.contains(shift['status'])) {
      return 0;
    }
    final start = shift.utc('startUtc');
    final end = shift.utc('endUtc');
    if (start == null || end == null) return 0;
    return math.max(
      0,
      end.difference(start).inMinutes -
          shift.integer('breakMinutes') +
          shift.integer('overtimeMinutes'),
    );
  }

  static (int, int) _parse(String hms) {
    final p = hms.split(':');
    return (int.parse(p[0]), int.parse(p[1]));
  }
}

abstract final class FinanceCalc {
  /// Signed effect of [tx] on [accountId]. Transfers move money between own accounts and never count as income/expense.
  static int effectOn(Json tx, String accountId) {
    if (tx.flag('isDeleted') || tx['status'] == 'expected') return 0;
    final amount = tx.integer('amountMinor');
    final from = tx['accountId'] == accountId;
    return switch (tx['transactionType']) {
      'income' when from => amount,
      'expense' when from => -amount,
      'adjustment' || 'investment' when from => amount, // investment: signed cash movement into/out of Invest360 holdings
      'transfer' when from => -amount,
      'transfer' when tx['toAccountId'] == accountId => amount,
      _ => 0,
    };
  }

  static int balance(Json account, Iterable<Json> txs) =>
      account.integer('openingBalanceMinor') +
      txs.fold(0, (sum, t) => sum + effectOn(t, account.id));

  static bool inMonth(Json tx, int year, int month) {
    final at = tx.utc('occurredAtUtc');
    if (at == null) return false;
    final l = AppTime.local(at);
    return l.year == year && l.month == month;
  }

  static MonthTotals month(Iterable<Json> txs, int year, int month) {
    var income = 0;
    var expense = 0;
    final byCategory = <String?, int>{};
    final (start, end) = (AppTime.startOfDayUtc(DateTime(year, month)), AppTime.startOfDayUtc(DateTime(year, month + 1)));
    for (final t in txs) {
      final at = t['status'] == 'expected' ? null : t.utc('occurredAtUtc');
      if (at == null || at.isBefore(start) || !at.isBefore(end)) continue;
      final amount = t.integer('amountMinor');
      if (t['transactionType'] == 'income') income += amount;
      if (t['transactionType'] == 'expense') {
        expense += amount;
        byCategory.update(
          t['categoryId'] as String?,
          (v) => v + amount,
          ifAbsent: () => amount,
        );
      }
    }
    return MonthTotals(income, expense, byCategory);
  }

  /// Budget usage for a month; a month-specific budget overrides the recurring one for the same category.
  static List<BudgetStatus> budgets(
    Iterable<Json> budgets,
    MonthTotals totals,
    DateTime month,
  ) {
    final monthKey = AppTime.isoDate(DateTime(month.year, month.month));
    final applicable = budgets.where(
      (b) =>
          b['isActive'] != false &&
          (b['month'] == null || b['month'] == monthKey),
    );
    final byCategory = <String?, Json>{};
    for (final b in applicable) {
      final key = b['categoryId'] as String?;
      if (!byCategory.containsKey(key) || b['month'] != null) {
        byCategory[key] = b;
      }
    }
    return byCategory.values.map((b) {
      final cat = b['categoryId'] as String?;
      final spent = cat == null ? totals.expense : totals.byCategory[cat] ?? 0;
      return BudgetStatus(b, spent);
    }).toList()..sort((a, b) => b.used.compareTo(a.used));
  }

  static int savingsProgress(String goalId, Iterable<Json> contributions) =>
      contributions
          .where((c) => c['savingsGoalId'] == goalId)
          .fold(0, (s, c) => s + c.integer('amountMinor'));

  static int monthlyCost(Json sub) {
    final a = sub.integer('amountMinor');
    return switch (sub['billingCycle']) {
      'weekly' => (a * 52 / 12).round(),
      'quarterly' => (a / 3).round(),
      'halfYearly' => (a / 6).round(),
      'yearly' => (a / 12).round(),
      _ => a,
    };
  }

  /// Reducing-balance EMI in minor units.
  static int emi(int principalMinor, int annualRateBps, int months) {
    if (months <= 0) return 0;
    if (annualRateBps == 0) return (principalMinor / months).ceil();
    final r = annualRateBps / 10000 / 12;
    final p = math.pow(1 + r, months);
    return (principalMinor * r * p / (p - 1)).round();
  }

  static int loanOutstanding(Json loan, Iterable<Json> payments) {
    final repaid = payments
        .where((p) => p['loanId'] == loan.id && p['status'] == 'paid')
        .fold(0, (s, p) => s + p.integer('principalComponentMinor'));
    return math.max(0, loan.integer('principalMinor') - repaid);
  }
}

final class MonthTotals {
  const MonthTotals(this.income, this.expense, this.byCategory);

  final int income;
  final int expense;
  final Map<String?, int> byCategory;

  int get savings => income - expense;

  double get savingsRate => income == 0 ? 0 : savings / income;
}

final class BudgetStatus {
  const BudgetStatus(this.budget, this.spent);

  final Json budget;
  final int spent;

  int get limit => budget.integer('limitMinor');

  int get remaining => limit - spent;

  double get used => limit == 0 ? 0 : spent / limit;

  bool get alert => used * 100 >= budget.integer('alertThresholdPercent', 80);

  bool get exceeded => spent > limit;
}

abstract final class HabitCalc {
  static bool isScheduled(Json habit, DateTime day) {
    final mask = habit.integer('daysOfWeekMask');
    if (mask == 0) return true;
    return mask & (1 << (day.weekday - 1)) != 0; // Monday = bit 0
  }

  static int countOn(Iterable<Json> logs, DateTime day) {
    final key = AppTime.isoDate(day);
    return logs
        .where((l) => l['date'] == key)
        .fold(0, (s, l) => s + l.integer('count', 1));
  }

  static int streak(Json habit, Iterable<Json> logs, DateTime today) {
    final target = habit.integer('targetCount', 1);
    final start = habit.date('startDate') ?? DateTime(2000);
    bool met(DateTime d) => countOn(logs, d) >= target;
    var day = AppTime.dateOnly(today);
    if (!met(day)) day = day.subtract(const Duration(days: 1));
    var streak = 0;
    while (!day.isBefore(start)) {
      if (!isScheduled(habit, day)) {
        day = day.subtract(const Duration(days: 1));
        continue;
      }
      if (!met(day)) break;
      streak++;
      day = day.subtract(const Duration(days: 1));
    }
    return streak;
  }

  /// Share of scheduled days in the last [days] on which the target was met.
  static double consistency(
    Json habit,
    Iterable<Json> logs,
    DateTime today, {
    int days = 30,
  }) {
    var scheduled = 0;
    var done = 0;
    for (var i = 0; i < days; i++) {
      final d = AppTime.dateOnly(today).subtract(Duration(days: i));
      if (!isScheduled(habit, d)) continue;
      scheduled++;
      if (countOn(logs, d) >= habit.integer('targetCount', 1)) done++;
    }
    return scheduled == 0 ? 0 : done / scheduled;
  }
}

abstract final class TaskCalc {
  static bool isOpen(Json t) =>
      t['status'] != 'done' && t['status'] != 'archived';

  static const _priorityRank = {
    'urgent': 4,
    'high': 3,
    'medium': 2,
    'low': 1,
    'none': 0,
  };

  static int priorityRank(Json t) => _priorityRank[t['priority']] ?? 0;

  /// Open tasks first by priority, then by due date.
  static int compare(Json a, Json b) {
    final p = priorityRank(b).compareTo(priorityRank(a));
    if (p != 0) return p;
    final da = a.utc('dueAtUtc');
    final db = b.utc('dueAtUtc');
    if (da == null && db == null) {
      return a.str('title').compareTo(b.str('title'));
    }
    if (da == null) return 1;
    if (db == null) return -1;
    return da.compareTo(db);
  }

  static double progress(Iterable<Json> items) {
    final list = items.toList();
    if (list.isEmpty) return 0;
    return list
            .where(
              (t) =>
                  t['status'] == 'done' ||
                  t['isDone'] == true ||
                  t['isCompleted'] == true,
            )
            .length /
        list.length;
  }
}

abstract final class WorkoutHabitRules {
  static String logId(String habitId, String date) => const Uuid().v5(
    Namespace.url.value,
    'core360:habit-log:${habitId.toLowerCase()}:$date',
  );
  static bool eligible(Json habit, DateTime day, num minutes) =>
      !habit.flag('isDeleted') &&
      !habit.flag('isArchived') &&
      habit['autoCompleteSource'] == 'workout' &&
      !(habit.date('startDate')?.isAfter(day) ?? false) &&
      HabitCalc.isScheduled(habit, day) &&
      minutes >= habit.integer('autoCompleteMinMinutes', 10);
}

/// Mirrored in DomainServices.cs. Half-open UTC intervals; fixed blocks are never moved.
abstract final class ShiftSyncCalc {
  /// Conservative eligibility heuristic; missing sleep is unknown, never zero.
  static int planningEnergy(int? energy, int? sleepMinutes, int sleepTarget, int workMinutes) {
    var level = energy ?? 3;
    if (sleepMinutes != null && sleepMinutes < sleepTarget - 120) level--;
    if (workMinutes > 600) level--;
    return level.clamp(1, 5);
  }

  static Json cabDefaults(Json template, DateTime date, DateTime shiftEnd) {
    DateTime? time(String key, DateTime day) {
      final value = template.strOrNull(key);
      if (value == null) return null;
      final parts = value.split(':');
      return AppTime.toUtc(
        DateTime(
          day.year,
          day.month,
          day.day,
          int.parse(parts[0]),
          int.parse(parts[1]),
        ),
      );
    }

    final pickup = time('cabPickupTime', date);
    final localEnd = AppTime.local(shiftEnd);
    var home = time('cabReturnTime', localEnd);
    if (home != null && home.isBefore(shiftEnd)) {
      home = time(
        'cabReturnTime',
        DateTime(localEnd.year, localEnd.month, localEnd.day + 1),
      );
    }
    return {
      if (pickup != null) 'cabPickupUtc': AppTime.isoUtc(pickup),
      if (home != null) 'cabReturnUtc': AppTime.isoUtc(home),
      'preparationMinutes': template.integer('preparationMinutes', 45),
      'travelMinutes': template.integer('travelMinutes', 60),
      'cabReminderMinutes': template.integer('cabReminderMinutes', 30),
      'cabReminderEnabled': true,
    };
  }

  static int? capacityScore(
    int? sleepMinutes,
    int sleepTarget,
    int? energy,
    int freeMinutes,
    int workMinutes,
  ) => sleepMinutes == null || energy == null || sleepTarget <= 0
      ? null
      : (math.min(40, sleepMinutes * 40 ~/ sleepTarget) +
                energy * 8 +
                math.min(20, math.max(0, freeMinutes) ~/ 12) -
                math.max(0, workMinutes - 480) ~/ 30)
            .clamp(0, 100)
            .toInt();
  static DateTime reminder(DateTime pickup, int lead) =>
      pickup.subtract(Duration(minutes: lead));
  static int countdownSeconds(DateTime pickup, DateTime now) =>
      math.max(0, (pickup.difference(now).inMicroseconds / 1000000).ceil());
  static bool overlaps(DateTime a, DateTime b, DateTime c, DateTime d) =>
      a.isBefore(d) && c.isBefore(b);
  static List<String> cabConflicts(Json s) {
    if (s.flag('isDeleted') ||
        s.flag('cabCancelled') ||
        !const {'scheduled', 'worked'}.contains(s['status'])) {
      return [];
    }
    final pickup = s.utc('cabPickupUtc'),
        home = s.utc('cabReturnUtc'),
        start = s.utc('startUtc'),
        end = s.utc('endUtc');
    return [
      if (pickup != null &&
          start != null &&
          pickup
              .add(Duration(minutes: s.integer('travelMinutes', 60)))
              .isAfter(start))
        'Scheduled cab travel arrives after the shift starts',
      if (home != null &&
          end != null &&
          home
              .subtract(Duration(minutes: s.integer('travelMinutes', 60)))
              .isBefore(
                end.add(Duration(minutes: s.integer('overtimeMinutes'))),
              ))
        'Return travel starts before work and overtime finish',
    ];
  }

  static List<ScheduleBlock> protected(Json s) {
    if (s.flag('isDeleted') ||
        !const {'scheduled', 'worked'}.contains(s['status'])) {
      return [];
    }
    final start = s.utc('startUtc'), end = s.utc('endUtc');
    if (start == null || end == null) return [];
    final blocks = [
      ScheduleBlock(
        'shift',
        'Work shift',
        start,
        end.add(Duration(minutes: s.integer('overtimeMinutes'))),
      ),
    ];
    if (!s.flag('cabCancelled')) {
      final pickup = s.utc('cabPickupUtc'), home = s.utc('cabReturnUtc');
      final prep = s.integer('preparationMinutes', 45),
          travel = math.max(1, s.integer('travelMinutes', 60));
      if (pickup != null) {
        if (prep > 0) {
          blocks.add(
            ScheduleBlock(
              'preparation',
              'Preparation',
              pickup.subtract(Duration(minutes: prep)),
              pickup,
            ),
          );
        }
        blocks.add(
          ScheduleBlock(
            'outbound',
            'Scheduled cab / travel',
            pickup,
            pickup.add(Duration(minutes: travel)),
          ),
        );
      }
      if (home != null) {
        blocks.add(
          ScheduleBlock(
            'return',
            'Return travel',
            home.subtract(Duration(minutes: travel)),
            home,
          ),
        );
      }
    }
    return blocks;
  }

  static ScheduleResult plan(
    DateTime start,
    DateTime end,
    Iterable<ScheduleBlock> protectedBlocks,
    Iterable<ScheduleRequest> requests, {
    int bufferMinutes = 10,
    int? energy,
  }) {
    int order(ScheduleBlock a, ScheduleBlock b) {
      final c = a.startUtc.compareTo(b.startUtc);
      return c != 0 ? c : a.id.compareTo(b.id);
    }

    final blocks = protectedBlocks.toList()..sort(order);
    final conflicts = <String>[], unscheduled = <String>[];
    for (var i = 0; i < blocks.length; i++) {
      for (
        var j = i + 1;
        j < blocks.length && blocks[j].startUtc.isBefore(blocks[i].endUtc);
        j++
      ) {
        if (overlaps(
          blocks[i].startUtc,
          blocks[i].endUtc,
          blocks[j].startUtc,
          blocks[j].endUtc,
        )) {
          conflicts.add('${blocks[i].title} overlaps ${blocks[j].title}');
        }
      }
    }
    final sorted = requests.toList()
      ..sort((a, b) {
        var c = b.priority.compareTo(a.priority);
        if (c == 0) {
          c = (a.deadlineUtc ?? DateTime.utc(9999)).compareTo(
            b.deadlineUtc ?? DateTime.utc(9999),
          );
        }
        return c != 0 ? c : a.id.compareTo(b.id);
      });
    for (final r in sorted) {
      var at = start;
      final limit = r.deadlineUtc != null && r.deadlineUtc!.isBefore(end)
          ? r.deadlineUtc!
          : end;
      if (r.minEnergy > (energy ?? 3) || r.durationMinutes <= 0) {
        unscheduled.add(r.id);
        continue;
      }
      for (final b in blocks.toList()..sort(order)) {
        if (!b.endUtc.isAfter(at)) continue;
        if (!at
            .add(Duration(minutes: r.durationMinutes + bufferMinutes))
            .isAfter(b.startUtc)) {
          break;
        }
        at = b.endUtc.add(Duration(minutes: bufferMinutes));
      }
      if (at.add(Duration(minutes: r.durationMinutes)).isAfter(limit)) {
        unscheduled.add(r.id);
        continue;
      }
      blocks.add(
        ScheduleBlock(
          r.id,
          r.title,
          at,
          at.add(Duration(minutes: r.durationMinutes)),
        ),
      );
    }
    blocks.sort(order);
    return ScheduleResult(blocks, conflicts, unscheduled);
  }
}

final class ScheduleBlock {
  const ScheduleBlock(this.id, this.title, this.startUtc, this.endUtc);
  final String id, title;
  final DateTime startUtc, endUtc;
}

final class ScheduleRequest {
  const ScheduleRequest(
    this.id,
    this.title,
    this.durationMinutes,
    this.priority, {
    this.deadlineUtc,
    this.minEnergy = 1,
  });
  final String id, title;
  final int durationMinutes, priority, minEnergy;
  final DateTime? deadlineUtc;
}

final class ScheduleResult {
  const ScheduleResult(this.blocks, this.conflicts, this.unscheduled);
  final List<ScheduleBlock> blocks;
  final List<String> conflicts, unscheduled;
}
