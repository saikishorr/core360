# ShiftSync and workspace enhancements - verified 2026-12-15

## Delivered behavior

| Request | Implementation |
|---|---|
| ShiftSync | Existing UTC shift/template and rotating-rota generation retained. Routine items anchored to shift end now include overtime on both platforms. Completed/partial routine logs protect their calendar blocks from movement and deletion; existing user-edited locks remain authoritative. Workout/meal reconciliation has the same protection, and completed/partial workout sessions protect their matching date/routine blocks. Manual cab timestamps remain independent. |
| Smart rescheduling | Automatic mode is the default when no preference exists; explicitly saved manual/approval choices are respected. Unfinished elapsed generated task blocks and today's future generated blocks can be allocated again around changed commitments. In-progress intervals, completed tasks, locked blocks and future-day reservations remain fixed. Overdue deadlines remain on the task but no longer prevent scheduling recovery work. Existing transactional history/guarded undo and sync outbox are reused. |
| Energy planning | Equivalent .NET/Dart eligibility rule uses latest daily energy, latest recorded sleep day from today/yesterday, configured sleep target and shift workload. Sleep more than two hours below target and work above ten hours each reduce eligibility by one level, bounded to 1-5. Missing sleep remains unknown. The existing planner defers demanding tasks when eligibility is low. |
| ProjectRelay | DevDesk entry point with project filter, reusable context notes and clipboard handover generated from current project description/stack, completed counts, pending tasks and open issues. Recognized credentials are masked. |
| DevMedic | UTF-8 txt/json/log/md diagnostic import, 1 MB accepted content limit, credential masking and editor review before normal note persistence/sync. Project-filtered troubleshooting history and reusable error/solution notes. No report commands are executed. |
| ReleaseGuard | Existing project tasks track regression checks; existing issues track security findings and bugs. Displays completed checks and unresolved findings, with unknown readiness when evidence is absent. Existing release association/editing remains available in the task/issue editors. |
| WorkLens | Reusable note templates with copy-to-editor, current project shift-handover generation, existing SQL/solution library and issue tracking. |
| Smart daily dashboard | Existing ShiftSync panel is embedded in the schedule card: countdown, next activity, timeline, capacity/allocated work, conflict feedback and task planning controls alongside existing priority cards. |
| Weekly review | Existing cross-module period reports retained; adds actionable overdue-task, overtime/recovery, learning and project-blocker recommendations. |
| Notifications | Existing serialized replan cancels outdated pending notifications and rebuilds them from records. Completed routine/task/workout blocks are excluded. Existing cab category preferences and quiet-hours handling remain intact. |

## Data and compatibility

No new entities, schema migrations, packages, native Android source, permissions or flavor-specific APIs. New workspace records use existing notes/tasks/issues, generic editors, REST contracts, encrypted local store and sync. No database reset or existing-record bulk rewrite. Existing automatic-plan undo/history stays device-local; resulting records sync. Generated routines continue to use configured routine/fitness/meal templates rather than inventing personal health schedules.

Automation runs after relevant local writes, on startup/resume upkeep and during foreground upkeep (30-minute throttle). Android can suspend the process; this is not a promise of continuously running background execution. The backend proposal endpoint remains read-only, with matching calculations; REST shift writes continue to run routine/cab/fitness hooks.

## Verification

| Check | Result |
|---|---|
| Backend build | Passed; three pre-existing xUnit analyzer warnings in unrelated tests |
| Full backend suite | 229 unit + 84 integration tests passed (313 total) |
| Final backend focused verification | 8 unit + 12 integration tests passed; includes completed workout preservation after shift cancellation |
| Dart code generation | Passed; no schema-generated source changes |
| Flutter analysis | No issues found |
| Full Flutter suite | All 379 tests passed |
| Final focused Flutter suite | All 53 tests passed, including routine/fitness preservation, notification suppression, cab behavior, handover scoping and four offline workspace screens |
| Diff whitespace check | Passed |
| Kotlin tests | Not required: no android/ code changed |
| Full/Lite | Shared Dart implementation; existing Lite regressions passed in the full suite. No new APK build or device installation performed |

Regression additions cover logged routine preservation on cancellation, overtime anchoring, identical energy vectors, elapsed task replanning with completed/locked/in-progress protection, completed-reminder removal, completed workout plan preservation, scoped handovers with credential masking and empty workspace states.

Execution logs are retained locally under ignored `mobile/build/automation-*`: `automation-tests.log`, `automation-focused-final.log`, `automation-analyze-final.log`, `automation-codegen.log`, `automation-backend-final.log`, and `automation-backend-focused.log`. Initial Flutter launcher cache access needed execution outside the workspace sandbox; an orphaned Core360 test runner from an earlier session held the SQLite DLL and was stopped after confirming its parent had exited. Final checks ran successfully using the installed Flutter tool directly. No automatic approval rejection occurred.

Verification was run on December 14 and results finalized December 15. No remote publication.

## Practical limits

- Automatic task allocation requires an existing protected sleep block and a conflict-free fixed schedule. Tasks need duration estimates; impossible/low-energy work stays unallocated and visible. Manual cab conflicts are reported rather than silently changing the user's times.
- Routines, workout schedules and meal plans must already be configured. Existing overnight UTC arithmetic, template selection and ordered rotations are reused; no inferred personal routine is seeded.
- Energy is a conservative eligibility heuristic, not a learned hourly energy prediction.
- Diagnostic import preserves reports as searchable notes; it does not execute desktop diagnostics or guarantee that heuristic masking catches every private value. The editor provides review before saving/syncing.
- ReleaseGuard summarizes recorded evidence; it does not execute tests/scanners or certify production readiness. Evidence should be reviewed for the intended release.
- ProjectRelay/WorkLens generate local text from stored records; they do not send it to an external AI or colleague.
- Full and Lite use the same changed Dart paths. Physical-device notification delivery, reboot/battery behavior and APK installation require device acceptance; no APK or remote publication is part of this change.


## APK delivery (2026-12-15)

User-requested packaging completed after source verification. All six Full/Lite universal/ARM64/ARM32 APKs are available in `dist/` as `Core360-0.13.0-<flavor>-<abi>.apk`, with `Core360-0.13.0-SHA256SUMS.txt`. Built from source commit `812a504`; version `0.13.0+21`. Signature, version, manifest, ZIP integrity, notification icon and ARM binary consistency checks passed. All 143 Dart source fingerprints match each compilation cache using the installed Flutter fingerprint algorithm. Signing uses the existing debug certificate for sideloading. Device acceptance and remote publication remain pending/not requested.
