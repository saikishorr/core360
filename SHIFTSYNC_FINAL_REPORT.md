# ShiftSync implementation report

Date: 2026-12-14. App: 0.13.0+21. **Automated verification complete. Production/device acceptance remains limited as described below.**

## Delivered source

- Existing ShiftTemplate/WorkShift models, forms and generic sync extended with manual pickup and arrival-home times, preparation/travel, reminder lead, cancellation and quiet-hours exception. Existing data receives safe defaults and no cab schedule.
- .NET/Dart UTC scheduling calculators and matching test vectors; protected work/overtime/preparation/travel/calendar/scheduled-task blocks, priority/deadline allocation, buffers, energy eligibility, conflict/unscheduled output, nonnegative countdown and explained incomplete capacity score.
- Idempotent, stable-id cab calendar hooks on backend and offline device; modified generated blocks remain protected. No new user-owned entity type or Drift schema is required.
- Shift UI: dated overrides, ordered repeating rotations, weekday selection and holiday/approved-leave exclusion, countdown, timeline/proposals, delay/cancel/overtime, energy/sleep/capacity/report links and explicit travel-cost/overtime-income entry.
- Device manual/approval/automatic planning, transactional local history (last 20 batches), guarded undo, stale-plan checks, and explicit skipped-activity logs for missed tasks/late wake-up. Actual records stay separate from plans.
- Existing LifeOS routines, sleep/meals, Career/DevDesk tasks, energy and weekly/monthly actual reports are reused. Financial amounts and accounts are entered and confirmed by the user; no automatic financial postings.
- User-scoped read-only REST proposal endpoint: `GET /api/v1/dashboard/shiftsync`.
- Cab reminders use the entered pickup timestamp, stable FNV notification ids, quiet-hour deferral/exception, cancellation and serialized replacement. Resume reconciliation and existing platform reboot/offline scheduling are retained. Snoozed cab text does not claim the original lead is still accurate.

## Verification

| Check | Actual result |
|---|---|
| Backend final build | Passed, 0 errors; 3 pre-existing xUnit analyzer warnings |
| Backend final tests | 225 unit + 83 integration passed |
| EF model validation | No pending model changes |
| Isolated PostgreSQL 18 | Apply, rollback, reapply and synthetic legacy/default preservation passed; test server stopped |
| Dart build_runner | Passed; 352 outputs; installed runner ignores deprecated delete-conflicting-outputs flag |
| Frozen source Flutter analysis | Passed, no issues (17.8 seconds); 205 source/test/configuration files matched the isolated copy |
| Focused ShiftSync Flutter tests | 12 passed on final source, including DST, cross-day reservations and simulated notification replacement |
| Full Flutter tests | Final frozen source: 370 passed; earlier full snapshot: 368 passed. Interrupted/invalidated runs are not counted as passes |
| Kotlin Full / Lite | 35 / 22 passed; both Gradle tasks successful |
| APK packaging | All six final APKs built; signatures, versions, flavor manifests, source fingerprints and universal/split app binaries verified |
| Actual Android notification delivery | Not observed |
| Device reboot/permission/battery/clock checks | Not observed; no device and missing emulator hypervisor driver |

Test/build logs are ignored under `mobile/build/shiftsync-*`. The isolated mobile verification copy is under `mobile/build/shiftsync-verify/mobile`; all 205 source/test/configuration files were compared and matched before the final run; SHA-256 evidence is in `mobile/build/shiftsync-source-equality.json`.

## Acceptance evidence

| Scenario | Expected | Observed evidence / status |
|---|---|---|
| 17:30 to 03:30 shift, 16:00 pickup, 45 min preparation, 30 min lead | Preparation 15:15, alert 15:30 | Shared C#/Dart assertions: 09:45Z and 10:00Z in Asia/Kolkata; passed |
| Countdown at 15:30 and after pickup | 1,800 seconds; never negative | Shared clock boundary assertions passed |
| Pickup delayed to 16:15 | One replacement alert at 15:45 | Planner timestamp and same-id assertions passed; platform fake replaces pending alert |
| Cancellation / reminders disabled | No pending pickup alert | Planner and platform-fake checks passed; generated cab blocks removed offline and by API |
| Quiet hours | Defer/suppress unless explicit exception | Planner checks passed; deferred text recomputes its remaining lead |
| Fixed sleep and conflicts | Keep protected blocks; report overlap/unscheduled work | Shared capacity, overlap, deadline and energy vectors passed |
| Stale approved task estimate | Reject old duration without partial writes | Offline transaction test passed |
| Undo | Restore only unchanged generated blocks; task actual status preserved | Offline undo test passed |
| Reservation on another day | Do not allocate the task again today | Matching API/device regressions passed |
| User isolation | Other user cannot read generated cab blocks | API integration test passed |
| Offline and repeated edits | Same ids, no duplicate blocks | In-memory local-store and notification-platform tests passed |
| Small light/dark UI | Render countdown and incomplete score without exception | Two 360 x 800 widget tests passed |
| Android permission denial | Planning remains usable; no exception | Platform fake passed; no real-device permission claim |
| DST return-date default | Advance calendar date, not 24 elapsed hours | Shared .NET and Dart assertions passed: 2026-11-02T05:00Z |
| Actual delivery, reboot, timezone/clock change, battery restrictions | Observe notifications and reconciliation on Android | Not run: no device / emulator acceleration unavailable |
| Rotations, holiday/leave exclusions and module analytics | Existing module integration and preserved dated records | Build/source reviewed; existing module suites cover underlying services; dedicated device flows remain pending |

## Database deployment and rollback

Migration: `20261213193604_ShiftSyncCab`; idempotent schema script: `docs/sql/initial_schema.sql`.
Only nullable cab timestamp/time fields and defaulted scalar settings are added to existing shift/template tables. No existing rows are rewritten or removed. The generic encrypted mobile records store needs no schema migration.

The migration was tested only on a disposable PostgreSQL cluster at loopback port 55438 with synthetic records, not the existing service/database. Template identity, name, timing and version survived both directions. New defaults were asserted after reapply.

For an authorized deployment, back up first and apply the migration with normal environment-supplied connection settings. To generate rollback SQL:

```text
cd backend
dotnet tool run dotnet-ef migrations script ShiftSyncCab WorkoutHabitAutomation --no-build -p src/Core360.Infrastructure -o <reviewed-rollback.sql>
```

Rollback drops the newly added ShiftSync columns, so export cab settings before rollback if they must be retained. Legacy shift/template rows remain. No production migration was run.

## Security and privacy review

- Existing authentication, global user filters, write service, optimistic concurrency and change feed remain in use. The new backend hook's IgnoreQueryFilters query includes an explicit UserId restriction; API integration tests verify isolation.
- Device changes use LocalStore.save/remove and the existing outbox. Undo checks current blocks before modifying them; fixed commitments and actual records are not silently overwritten.
- No added permissions, GPS, accessibility, screen capture, notification reading, AI or network dependency. Both Android distributions use the same ShiftSync Dart logic.
- No credentials, signing keys or personal records added. Test data is synthetic. Generated caches, local configuration, test databases and APKs remain ignored. AGENTS.md is unchanged.
- This is a source/test review, not an independent penetration test. NuGet's vulnerability feed was unavailable during initial sandbox restore; cached packages were used without changing dependency versions.

## Scope limits and readiness

- Notification APIs are inexact and subject to Android permission, Doze and OEM battery policy. No real delivery, reboot or timezone-change success is claimed.
- Rescheduling mode/history are device-local; generated calendar records synchronize normally. Backend REST provides equivalent proposals/cab hooks, not a background automatic task-plan worker.
- Outbound and return intervals use one configured travel duration. Pickup and arrival-home timestamps remain independently editable.
- Template defaults are copied when a dated shift is created; existing cab schedules are changed through their dated overrides, preserving fixed commitments.
- Rotations are materialized over a user-selected range. Existing dated entries are preserved; the app does not create an indefinite server-side rota job.
- Optional activities are represented by existing routine items, commitments and estimated tasks. Missing task estimates are not invented. Sleep protection is required to apply optional plans.
- Capacity score is an explicitly explained heuristic, not medical guidance; missing sleep/energy yields incomplete status. Real-device performance and accessibility have not been measured.
- A production release keystore is absent. Any sideload APKs use the established debug-signing fallback and are not production-signed releases.

**Production readiness: not signed off.** Device lifecycle/notification verification and release signing remain external requirements; automated verification passed. Numeric readiness scores are withheld because device reliability/performance evidence is unavailable.

## Delivery and interventions

All six APKs were built by `scripts/build-apks.sh` from the final source. They are signed with the existing Android Debug key, not a production release key. Version name: 0.13.0; version codes: universal 21, ARM32 1021, ARM64 2021. Full includes the existing opt-in notification listener; Lite excludes it. Each ARM app binary matches its flavor's universal APK.

| Flavor / ABI | APK path | Bytes |
|---|---|---|
| full-universal | `dist/Core360-0.13.0-full-universal.apk` | 87568704 |
| full-arm64-v8a | `dist/Core360-0.13.0-full-arm64-v8a.apk` | 31610349 |
| full-armeabi-v7a | `dist/Core360-0.13.0-full-armeabi-v7a.apk` | 30298367 |
| lite-universal | `dist/Core360-0.13.0-lite-universal.apk` | 87552152 |
| lite-arm64-v8a | `dist/Core360-0.13.0-lite-arm64-v8a.apk` | 31593801 |
| lite-armeabi-v7a | `dist/Core360-0.13.0-lite-armeabi-v7a.apk` | 30281819 |

Checksums: `dist/Core360-0.13.0-SHA256SUMS.txt`. Detailed audit: `mobile/build/shiftsync-artifacts.json`. Final logs: `shiftsync-backend-build-final.log`, `shiftsync-backend-tests-final.log`, `shiftsync-analyze-frozen.log`, `shiftsync-focused-frozen.log`, `shiftsync-tests-frozen.log`, `shiftsync-kotlin.log`, `shiftsync-apks-frozen.log` under `mobile/build/`. Build warnings include existing xUnit analyzer warnings, deprecated build_runner option, and future Kotlin-plugin migration warnings; none blocked this build.

Source and documentation are delivered in a local Git commit; its identifier is in the delivery message and local Git history. APKs, logs and test databases remain ignored. No push, remote merge or release publication.

**Manual interventions: 0 requested, 0 performed.** Restore, analyzer, test-process, disk-space and build fixes were handled autonomously. Tool permission reviews were automatic.
