# Core360 — ShiftSync

## Goal
Implement ShiftSync inside the existing Core360 app as a centralized, shift-aware scheduling engine. Reuse the existing stack, design system, authentication, storage, task and notification services; inspect them first. Preserve existing data and functionality. No mandatory AI, cloud or GPS dependency.

## Functional requirements
1. **Shift profiles:** General, morning, afternoon, evening, night, rotational, flexible and custom shifts; working days, weekly offs, holidays, leave, overtime, breaks, preparation time, outbound/return travel and sleep preferences. Support multiple profiles, repeating rotations and date-specific overrides, including overnight shifts and timezone changes.
2. **Cab management:** Let users manually set pickup and return/drop-off times independently of office shift timings, per profile or date. Allow temporary delays, cancellation, snooze and configurable reminder intervals (default 30 minutes; optional 90, 60, 15 and 5 minutes). Display a live countdown calculated from the current clock and scheduled pickup, not actual cab location. Never claim actual arrival without confirmation. On update or cancellation, replace or cancel stale notifications and recalculate affected flexible activities. Flag inconsistent travel or shift timings instead of silently changing fixed commitments.
3. **Daily scheduling:** Protect sleep, cab pickup, preparation, travel, working hours, meals, existing locked commitments and deadlines. Allocate remaining time to exercise, hydration, learning/GATE, projects, family, relaxation and tasks according to duration, priority, deadlines, energy and flexibility. Include buffers. Show conflicts and unscheduled tasks when capacity is insufficient; never silently shorten protected sleep or move fixed commitments.
4. **Rescheduling:** Support automatic, approval-based and manual modes. Recalculate on shift/cab changes, overtime, late wake-up, missed tasks, unexpected commitments and energy updates. Preserve locks, provide change history and undo. Keep actual activity records separate from plans.
5. **Integrations:** Life OS (routine/calendar), Health (sleep, meals, activity), Career OS (study, jobs, learning), Dev Desk (project sessions), Finance OS (user-confirmed travel costs, overtime and allowances), Task Manager (priorities/deadlines) and existing notifications. Reuse existing entities and avoid duplicate scheduling logic. If a named module is missing, document the gap and integrate only with available functionality; do not invent financial records.
6. **Energy and analytics:** Optional energy check-ins, sleep and workload records; transparent daily capacity score with explained inputs, no medical claims, and incomplete status if data is missing. Weekly/monthly planned-versus-actual summaries, missed tasks, workload and study/project time.
7. **UI:** Shift settings, rotation calendar, date overrides, cab countdown, next activity, daily timeline, sleep and energy status, available time, conflicts and quick actions for delays, cancellations, overtime and rescheduling. Match existing navigation, accessibility and themes.
8. **Notifications:** Use appropriate existing platform scheduling APIs; support offline reminders where feasible, unique stable notification IDs, idempotent scheduling, reboot/timezone/clock-change reconciliation, permission denial and battery restrictions. Respect quiet hours with an explicit user-controlled exception for essential cab reminders. Explain limitations when precise delivery is unavailable. Do not require notification-reading, accessibility, screen capture or continuous location access.

## Concrete acceptance example
- Shift starts at 17:30 and ends at 03:30 next day.
- Manually configured cab pickup: 16:00; office preparation: 45 minutes; reminder lead: 30 minutes.
- Preparation starts at 15:15 (unless a conflict is surfaced); notification due at 15:30: “Only 30 minutes left until your scheduled cab pickup at 4:00 PM!”
- At 15:30 the countdown shows 30 minutes. Optional tasks cannot overlap preparation or pickup/travel.
- If pickup changes to 16:15 before the original reminder fires, cancel the 15:30 reminder and schedule the new one for 15:45; flag any shift/travel conflict. Cancellation removes pending pickup reminders. Repeated updates must not create duplicates.
- A 16:00 pickup is not proof that a cab has physically arrived. After the scheduled time, show an appropriate due/past-due status rather than a negative countdown.

## Implementation phases (continue without routine approval)
1. Inspect repository and baseline; add safe migrations and deterministic scheduling engine; shift/cab settings, countdown, reminders and daily timeline.
2. Integrate existing modules, conflict detection, overrides, change history and rescheduling.
3. Add energy-based planning, capacity scoring and analytics. Optional AI recommendations are explicitly future scope, not an MVP dependency.
4. Run builds, automated tests, security review and fix regressions. Provide final evidence-based report.

## Verification
Test normal/overnight/rotating shifts, holidays, date overrides, 30-minute cab reminder, countdown boundaries, delay/cancellation/snooze, repeated updates, notification permissions, reboot and timezone changes, offline operation, fixed activity protection, insufficient capacity, late wake-up, overtime, undo, concurrent updates, migration preservation/rollback, user isolation and existing module regressions. Use an injectable clock and platform fakes for deterministic tests; distinguish simulated results from emulator or physical-device verification. Run available lint/build/test tools; do not claim actual device notification delivery unless observed. Use existing test frameworks. Record expected/actual/pass/fail/skipped and evidence. Critical security or data-integrity defects block readiness regardless of any numeric score.

## Deliverables
Actual working source changes, migrations and rollback instructions, tests, updated documentation and SHIFTSYNC_FINAL_REPORT.md. Score functionality, quality, security/privacy, performance, reliability and readiness only where evidence supports it. Report blockers honestly. See AGENTS.md for execution rules.


## Phone interface simplification (2026-12-15)

The initial ShiftSync view prioritizes the scheduled cab countdown, current/next saved activity, a short actionable status and Add/Edit shift. Avoid showing capacity formulas, unknown-input diagnostics, finance shortcuts or scheduling controls before the daily summary.

- Today's routine expands to show the remaining saved activities; unapproved task proposals belong in planning details.
- Cab changes expands to reveal delay, cancellation and overtime controls; destructive confirmation remains required.
- Planning & settings expands to show mode, capacity explanation, conflicts, approval, missed tasks, undo, history and proposed timeline. Existing behavior and saved preferences are retained.
- Week & rota holds weekly totals and bulk scheduling below the daily summary.
- The home dashboard uses a compact summary with Open ShiftSync, without duplicate schedule rows or advanced controls.

This is a presentation change, with no changes to scheduling calculations, persistence, cab defaults or notification behavior. Validate narrow screens in light/dark themes and verify that collapsed controls remain reachable.
