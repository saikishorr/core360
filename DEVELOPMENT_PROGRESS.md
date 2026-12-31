# Core360 – Development Progress

Last updated: 2026-12-31. Status legend: ✅ implemented & verified by build/tests · 🟡 implemented, not yet verified on a device/real infrastructure · 🟠 partial · ⬜ not started.


## Version 0.16.1+27: blue colours again (2026-12-31)

- The owner asked for the original colours back: `tokens.dart`, `app_theme.dart` and the sign-in logo have the values from before 0.16.0 again (navy, light blue in dark mode). Side rail, layout and `context.readable` of 0.16.0 stay.
- Work shifts, night shifts and two Invest360 values use the Core360 accent instead of `navyLight`, which could not be seen on dark cards.
- `life_ui_test` uses a higher screen, because the add button covered the empty end of a heading and the contrast check measured the button.
- App icon, home-screen widgets, server and database: unchanged. Verification: **638 Flutter tests**, clean analysis, eight screens drawn and looked at in light and dark mode. Backend and Kotlin tests not repeated, because nothing there changed.
- 🟡 Not tried on a phone. APKs not built for this version yet.


## Version 0.16.0+26: personal operating system (2026-12-31)

Stages, decisions and the list of older bugs fixed on the way: [PROGRESS_PERSONAL_OS.md](PROGRESS_PERSONAL_OS.md). Design: "Personal operating system layer" in [ARCHITECTURE.md](ARCHITECTURE.md).

- **Data:** 12 new synced types (124 in all) and two columns on `infra_assets`; migrations `PersonalOs` and `InfraDetails` only add. Update the server before the apps.
- **Core:** assistant (`core/assistant`), automation (`core/domain/automation.dart`), analytics and review (`core/domain/review.dart`), knowledge graph, encrypted backup (`core/backup`), GitHub and calendar file (`core/integrations`).
- **Screens:** knowledge, learning workspace, skill matrix, decisions, timeline, net worth & health, salary plan, tax estimate, assets, architecture lab, incidents, client conversations, integrations; new look, side rail, two dashboard columns.
- **Sync:** ids that are derived from a key now contain the account (`LocalStore.scopedId`, `recordId`). After an update that adds record types, the app pulls everything once (`sync.types`), because older versions skipped them.
- **Speed:** outbox index (device schema 5), decoded records are kept, record decoding off the UI thread; `test/large_data_test.dart` guards it with 40,000 records.
- Verification: **638 Flutter tests**, clean analysis, **88 Kotlin tests**, **262 backend unit tests**, integration tests **127 on SQLite, 132 on PostgreSQL 18**; migration up, down and up again with data in all 117 older tables; checks against a real API process; every screen opened at 320, 360 and 1280 px with text sizes up to 200 %.
- 🟡 Not verified: a phone or emulator, GitHub with a real token, a real model service, importing the `.ics` file into a calendar app, a server upgrade with real data.
- 🟠 Not built: Google Calendar sync, AWS, live share prices, brokers, desktop and web versions. The app shows the first four as not available.
- Known: Flutter 3.50.1 can log one "null check" error in its accessibility code when the whole page stack is replaced at 360 px and 200 % text. The app opens pages on top of each other, where it does not happen.


## Version 0.15.0+25: timed workouts, Android 7 import (2026-12-29)

- **Import:** the Android picker filters by MIME type, and before Android 10 the system table has no entry for `json`, `log`, `md` or `heic` (checked in the AOSP source), so those files were greyed out. All pickers now use `pickImportFile` (`core/utils/file_import.dart`): on Android every file can be chosen and the extension is checked afterwards.
- **Timed workouts:** `FitnessSeed.timedRoutines` (Chest, Back, Leg, Arm, Push, Pull Day) and `kegelSteps`, with 23 timed exercises. `addTimedRoutines` adds them once to existing setups: at start-up on local profiles, after a sync on signed-in devices, so two devices do not create them twice.
- **Weekly splits:** `TimedSplits` applies or restores a one-workout-a-day plan. It pauses the old days first because the server allows two conditioning days at a time. The meal plan is not touched.
- **Player:** intervals of 10 s or less are announced with one word (`shortCue`).
- `.claude/skills/versioning` holds the version and release steps and `check-version.sh`; `.gitattributes` keeps shell scripts on LF.
- No migration, server or Kotlin change. Verification: 455 Flutter tests, clean analysis, 241 backend unit and 121 integration tests on SQLite (4 PostgreSQL-only tests skipped). The DevDesk performance test missed its time limit while other suites ran in parallel and passed when run alone.
- 🟡 Not tried on a phone. To check on Android 7: Settings → Import my starter file, and the voice during the Kegel intervals.


## Version 0.14.2+24: repeats, export, health check (verified 2026-12-28)

- `RecurrenceRules.NextUtc` calculates repeats on the user's own calendar (was UTC); `nextOccurrence` on the device uses plain calendar arithmetic, which fixes 29 February and clock changes. Shared vectors: `ApiTests.Repeating_tasks_follow_the_users_own_time_zone` and `local_store_sync_test.dart`. Existing tasks are not changed.
- "Export all my data" saves and shares the complete server export; "Restore from a backup file" accepts it.
- `GET /health/ready` checks the database with a 5-second limit; `GET /health` stays process-only. Checked with a real API process while PostgreSQL was stopped and restarted.
- No migration or Android change. Verification: **442 Flutter tests**, clean analysis, **241 backend unit tests**, integration tests **121 on SQLite, 126 on PostgreSQL 18**. Not verified on a device; APKs not rebuilt for this version.


## Version 0.14.1+23 (2026-12-28)

- Covers the three sections below: sync reliability, sync fixes and security hardening. They were first committed under `0.14.0+22`; from now on every change gets its own version (see `CLAUDE.md`).


## Sync reliability: skipped changes, temporary failures, large pushes (verified 2026-12-28)

- `AppDbContext.SaveChangesAsync` takes a PostgreSQL advisory lock per user before it adds `SyncChange` rows, so sequence numbers become visible in order and a pull cannot skip a late commit. Users do not wait for each other. Code that adds `SyncChange` rows must keep saving through the context.
- `DatabaseFailure.IsTemporary` separates database faults from refused data. Faults now fail the request with 503 and the app retries; only refused data is reported as rejected.
- The app limits a push to 4 MB as well as 100 changes, halves it when it gets a 413, and sets aside a single record that can never fit. The API now answers 413 (was 400) for oversized requests.
- An accepted edit removes older rejections of the same record.
- **PostgreSQL tests:** set `CORE360_TEST_POSTGRES` (a connection string without a database, for a role that may create databases) to run all integration tests on PostgreSQL; each run migrates and drops its own database. CI does this too. Without it, the PostgreSQL-only tests are skipped.
- No migration or Android change; version unchanged, APKs not rebuilt. Verification: **436 Flutter tests**, clean analysis, **241 backend unit tests**, integration tests **115 on SQLite, 120 on PostgreSQL 18**. Not verified on a device; the new CI step has not run yet.
- Still open: `sync_changes`, `refresh_tokens` and `audit_logs` are never pruned.


## Sync fixes: linked records and edit-then-delete (verified 2026-12-28)

- `SyncEngine` now builds each push batch so that a queued record goes before the records that reference it. Id fields without a foreign key are listed in `SyncEngine.looseLinks` and ignored; a test compares that list with `docs/sql/initial_schema.sql`, so update it when adding such a field.
- One change per record per request; later queued changes move to the version the server returned. Editing then deleting no longer conflicts with itself; real conflicts still ask the user.
- Settings → Sync offers **Try again** for rejected changes, which also recovers changes rejected by the old order.
- `Outbox.attempts` now counts sends. Deleting a new record that was already sent queues a server delete without a base version, so it no longer comes back with the next pull. A record that was never sent is still just dropped, and erasing the device during a sync deletes nothing on the server.
- No server, schema or Android change; version unchanged, APKs not rebuilt. Verification: **432 Flutter tests**, clean analysis, **241 backend unit + 105 integration tests**. Not verified on a device or against PostgreSQL.


## Security assessment and hardening (verified 2026-12-28)

- 15 weaknesses fixed across the API, the app and the test dependencies, each with a regression test or re-scan. Findings, fixes and open risks: [assessment](docs/audits/SECURITY_ASSESSMENT_2026-12-28.md).
- Contract change: `POST /auth/change-password` returns `AuthResponse` instead of `true`. Older app versions still work, but are signed out after a password change.
- Server upgrades: the example `JWT_SIGNING_KEY` is refused; a reverse proxy on a public address must be listed in `ForwardedHeaders:KnownNetworks`.
- No migration, no Android change, version unchanged (`0.14.0+22`); APKs were not rebuilt.
- Verification: **412 Flutter tests**, clean analysis, **241 backend unit + 104 integration tests**, no vulnerable NuGet packages. Not verified on a device or against PostgreSQL.


## Personalised weight-gain plan (verified 2026-12-27)

- New **Weight-gain plan** page (`/life/fitness/gain`, Home fitness → Weight-gain plan): progress to the target weight, planned and actual-pace dates, daily/weekly/monthly weight chart, calculated targets, today's tracking, 7-day calories/protein, exercise progress, missed sessions and recommendations. Two columns from 900 px.
- Optional reversible program `GainProgram`: Upper/Lower A/B on Mon/Tue/Thu/Sat, recovery walks Wed/Fri, Sunday rest, six Indian budget meals a day with a vegetarian Saturday. Turning it off restores the earlier plan and schedule; nothing logged is deleted. Loads are fitted to the equipment list.
- Setup now edits target weight, surplus, protein, fat and weekly gain range. **Fixed:** the device plate previously ignored the saved surplus and protein, and feedback ignored the saved gain range.
- ShiftSync: meals and workouts avoid preparation, cab and commute time; sleep is estimated around late/night/early shifts when no sleep block exists; blocks the user moved are kept. App upkeep moves a missed session once to a free slot within two days; missed meals can be moved or skipped.
- New insights on both sides: low calories, low protein, irregular training, stalled gain. Shared Dart/C# vectors in `gain_program_test.dart` / `GainPlanTests.cs`.
- No migration, new table, package or Android change. The program, page and missed-session handling run on the device; the server re-plans shifts and computes insights.
- Verification: **400 Flutter tests**, clean analysis, **234 backend unit + 86 integration tests**; version `0.14.0+22`. Not verified on a physical device. There is no Windows or web target: wide layouts were checked at 1280 px in widget tests.


## Windows Command Prompt and HTML APK builder (verified 2026-12-16)

- Added root `apk-builder.cmd`: opens a local HTML build page via Python's standard-library server. Choose Full/Lite/both and universal/all ARM packages; one button starts a build, displays progress/logs, supports retry and provides APK/checksum downloads. No Python or JavaScript packages required.
- Added root `build-apks.cmd` and native `scripts/build-apks.ps1` for direct Command Prompt builds without Git Bash. Defaults match the existing six-package shell workflow; the page defaults to Full universal. Existing signing/version/IPv4 behavior retained. Selection-specific checksums and successful-run output metadata prevent presenting old APKs as new build results.
- Loopback-only server, fixed build command/allowlisted options, Host/Origin checks, session token, restricted download paths and cross-process build lock. No changes to app source, backend, native Android, user records or signing keys. Original shell script remains available.
- Verified **8 Python tests**, JavaScript syntax, PowerShell parsing, desktop/390px browser rendering, real button click and disabled duplicate button. A concurrent native Command Prompt build was correctly rejected by the exclusive lock. The button built `dist/Core360-0.13.0-full-universal.apk` (87,798,144 bytes), including the simplified ShiftSync UI from `fbc536d`; HTTP download, SHA-256, ZIP integrity, version and existing signing certificate verified. Checksum: `dist/Core360-0.13.0-full-universal-SHA256SUMS.txt`.
- App verification remains **380 Flutter tests, clean analysis, 229 backend unit + 84 integration tests** on the unchanged app source. This task's real build exercised Full universal; other flavor/package selections reuse the native build loop but were not separately rebuilt. Earlier APK variants remain from prior packaging.
- Instructions: [local build page](scripts/apk_builder/README.md). Ignored evidence: `mobile/build/apk-builder-{desktop,mobile}.png`, `apk-builder-real-build.log`, `apk-builder-delivery-verification.json`. No remote publication.


## ShiftSync phone interface simplification (2026-12-15)

- Main view now leads with scheduled cab pickup, current/next saved activity, concise action-needed feedback and Add/Edit shift. Routine, cab changes and planning/settings expand only when needed; capacity formulas, finance shortcuts, modes, history, missed-task tools and proposed slots no longer crowd the initial view.
- Weekly totals and bulk rota scheduling moved into Week & rota below the daily summary. Home dashboard uses a compact overview and Open ShiftSync link, removing duplicate schedule rows and advanced controls. Daily summaries use saved task times instead of unapproved proposals.
- Existing automation, manual cab values, locks, destructive confirmations and notification behavior retained; no schema, backend or native Android changes. The design is recorded in SHIFTSYNC_SPEC.md.
- Verification: Flutter analysis clean; **380 Flutter tests passed**, including narrow-screen light/dark expansion checks and compact saved-task display. Backend **229 unit + 84 integration tests passed**. Logs: ignored `mobile/build/shiftsync-simple-{analyze,tests,backend}.log`. No physical-device verification or APK rebuild in this UI-only task; the earlier packaged APKs predate this change.


## Automation APK packaging (2026-12-15)

- Built all six `0.13.0+21` Full/Lite APKs from application source commit `812a504` using `scripts/build-apks.sh`, replacing the same-version files in `dist/`. Includes the latest ShiftSync and workspace changes; application source unchanged during packaging.
- Signature verification matches the previous sideload certificate. Versions: universal 21, ARM32 1021, ARM64 2021. Archive integrity, notification icon, cleartext disabled, Full/Lite notification-listener distinction, and universal/split ARM application-binary consistency checks passed. Flutter's installed fingerprint algorithm matched all **143 Dart source files in each flavor compilation cache**.
- Files: `dist/Core360-0.13.0-{full,lite}-{universal,arm64-v8a,armeabi-v7a}.apk`; checksums: `dist/Core360-0.13.0-SHA256SUMS.txt`. Evidence: ignored `mobile/build/automation-apk-build.log`, `automation-apk-verification.json`, and `automation-compilation-sources.json`.
- Existing debug-key signing fallback retained for sideloading. No physical-device installation or remote publication. Source validation remains the 313 backend / 379 Flutter tests and clean analysis recorded below.


## Automatic planning and workspace tools (verified 2026-12-15)

- ShiftSync now preserves completed/partial routine and fitness blocks, including matching completed workout sessions; overtime moves shift-end routine anchors and is included in fitness planning. Manual cab timestamps and existing locks remain authoritative. Completed activity reminders are suppressed during the existing cancellation/replan flow.
- Automatic mode defaults on only when the device has no saved preference. Relevant local writes and app upkeep reschedule elapsed unfinished generated tasks and today's movable blocks; future-day reservations and ongoing/completed/locked work remain fixed. Matching .NET/Dart energy eligibility incorporates recorded sleep, energy and workload.
- DevDesk now exposes ProjectRelay (context/handover), DevMedic (reviewed diagnostic text imports and solution history), ReleaseGuard (regression/security evidence), and WorkLens (reusable templates, SQL library, issues and handovers), using existing synced entities and editors. The home schedule includes ShiftSync; weekly reviews add actionable recovery/learning/project recommendations.
- Verification: backend build and **229 unit + 84 integration tests passed**; final focused backend **8 unit + 12 integration passed**. Code generation passed, Flutter analysis reports **no issues**, full Flutter suite **379 passed**, final focused suite **53 passed**. No Android source changes, new migrations or packages; existing Lite regressions passed. No APK packaging or remote publishing.
- Operational limits: existing routine/fitness/meal configuration and task estimates remain prerequisites. Conflicting fixed commitments require resolution; energy is an eligibility heuristic. Diagnostic reports are imported as reviewed notes, and release readiness reflects recorded evidence rather than executing scanners. Device delivery/background behavior remains unverified. Full evidence and scope: [completion report](docs/AUTOMATION_COMPLETION_REPORT.md).


## ShiftSync v0.13.0+21 (2026-12-14) - automated verification complete; device acceptance pending

- Existing shift/template entities extended with independent cab timestamps, configurable lead/reminders, quiet-hours exception, preparation/travel and cancellation; additive `20261213193604_ShiftSyncCab` migration and SQL regenerated. AGENTS.md unchanged.
- Matching domain calculators and cab write hooks; stable generated calendar ids, conflict detection, protected fixed blocks, task proposals with deadlines/buffers/energy, and a nonnegative schedule countdown. Backend read-only endpoint: `GET /api/v1/dashboard/shiftsync`.
- Existing shift screen gains ordered repeating rota creation, holiday/leave exclusion, countdown/timeline, delay/cancel/overtime, task planning modes, local history/guarded undo, missed-task logs, energy/sleep/report links and manual finance entry actions. Resulting plans sync through the existing outbox; no automatic financial transactions.
- Backend final build passed, **225 unit + 83 integration tests passed**. Both Kotlin tasks passed (**35 Full + 22 Lite**). Isolated PostgreSQL apply/rollback/reapply preserves synthetic legacy data and safe defaults; existing databases untouched. Flutter code generation completed. Final Flutter analysis is clean, all **370 Flutter tests passed**, and 12 focused ShiftSync tests passed. All six Full/Lite APKs built and passed signature/version/flavor/source/binary checks; see SHIFTSYNC_FINAL_REPORT.md.
- Android delivery/reboot/permissions remain unobserved: no device connected; hypervisor driver absent; the normal software-emulator attempt failed. Existing debug signing fallback is used for sideload builds, not a production keystore. Actual evidence, APK paths, checksums and scope limits are recorded in SHIFTSYNC_FINAL_REPORT.md. No remote publication.

## Radio APK packaging (verified 2026-12-03)

- Built all six APKs with `scripts/build-apks.sh` from application source commit `9405e52`: `dist/Core360-0.12.1-{full,lite}-{universal,arm64-v8a,armeabi-v7a}.apk`. These replace the same-version files and include the radio responsiveness/browsing changes. No application source changes during packaging.
- All six signatures and package versions verified: `0.12.1`, universal code 20, ARM32 code 1020, ARM64 code 2020. Both flavors' ARM app binaries match their universal APKs. Checksums: `dist/Core360-0.12.1-SHA256SUMS.txt`. Build log: ignored `mobile/build/radio-apk-packaging.log`.
- Source verification remains 358 Flutter tests, 301 backend tests and clean Flutter analysis, with 33 final focused radio/media tests. Physical-device playback checks remain pending. Keep the same flavor and ABI when updating an installed split APK. No remote publication.

## Radio responsiveness and browsing upgrades (2026-12-02)

- Implemented selected options 1-11, 15 and 16. Directory browsing now uses 50-row pages with Load more, deduplicates station ids, preserves continuation across HTTPS-filtered pages, and shows a matching cached first page while refreshing or offline. Saved station lookups reuse a bounded device cache and resolve missing entries with at most four concurrent requests; mirror discovery is shared. Search is debounced and outdated results cannot replace a newer filter selection.
- Removed independent favourite-card audio probes that competed with playback; ICY titles still come from the active player. Station rows remain lazily built, artwork decode dimensions are bounded, and playback status updates are isolated from list rebuilding. Android startup buffering is 1.5 seconds, rebuffering remains five seconds, and the stall watchdog waits 15 seconds before resetting a stream. Initial radio loading has a 12-second timeout; individual reconnect attempts are capped at eight seconds within the existing roughly 30-second budget.
- Rapid station switches supersede pending loads; pause/stop cancel reconnect and pending autoplay. Stale load failures cannot overwrite the active station. Added Connecting/Buffering/Playing/Reconnecting/error feedback and previous/next favourite controls in the radio screen.
- Added pinnable language shortcuts, retained category/country shortcuts, favourite collections with custom names and membership removal, native station sharing, and remembered filters/search/section/collection/last selected station. Selection restoration does not start audio automatically. Public station metadata and HTTPS links are cached locally; audio is never downloaded or recorded. Existing favourites/recent-id format and radio opt-in remain compatible.
- Verification: backend build and all **221 unit + 80 integration tests passed**. Final Flutter analysis reports **no issues**. All **358 Flutter tests passed**, followed by **33 focused radio/media tests** on the final source. Nine new regressions cover collections/sharing, pagination through hidden rows, cache persistence/expiry/consent, rapid replacement, invalid replacement, pause during startup/reconnect, and offline preference restoration. Generated NuGet restore paths initially prevented test discovery; restored using the existing absolute package-cache path and verified actual test execution. No native Android source changed.
- Device checks pending: playback startup and sustained listening on Wi-Fi/mobile data; Wi-Fi/mobile handoff and brief network loss; rapid switching and pause while connecting; long-list scrolling; native share sheet and lock-screen playback. These changes address observed code paths; no physical-device latency measurement or zero-buffering guarantee is claimed. App version remains `0.12.1+20`; no APK packaging or remote publication requested.

## v0.12.1 - Workout habit automation (2026-11-30)

- Version bumped once to `0.12.1+20`. Habits can link to completed workouts with a configurable minimum (default 10 minutes). Equivalent server/device hooks handle sessions and manual workout health entries, deterministic habit/day ids, schedule/start-date checks, capped counts, replay deduplication, edits, date moves and deletion. Session health mirrors do not count twice.
- Habit form switch and minimum, locally dismissed exercise-name linking cards (including Hindi), saved-workout habit feedback, and explicit home-widget refresh. Existing widget check-offs and manual edits take ownership of a log so automation never changes it afterwards.
- **Decisions made:** completed status only; elapsed session duration (matching the existing workout health log), with the start instant converted to the user's zone. Manual health entries use their calendar date and canonical `min` unit. Minimum range is 1-360 minutes. Weekly/monthly habits retain the existing schedule semantics: progress on any weekday allowed by the mask, without inventing an anniversary day. Linking is prospective; it does not backfill history.
- **Decisions made:** separate nullable `HabitLog.AutoWorkoutSources` JSON metadata keeps source ids out of visible notes; null means manual ownership. Retain contributions above the cap so deletion recomputes correctly. An emptied automatic log remains at count zero and can be reused. Preserve local session/log deletion tombstones to avoid restoring a dismissed log or counting a deleted session's mirror. Existing manual logs, including legacy random ids, are left untouched. Habit/day UUID v5 is identical on both platforms. Workout-save retries reuse the session id.
- Additive EF migration `WorkoutHabitAutomation` and regenerated `docs/sql/initial_schema.sql`; existing habits receive minimum 10 and remain unlinked. No new entity type or relationship is needed; mobile uses the existing generic records table. Migration generated, not applied to the local PostgreSQL service.
- Verification: backend build passed; **221 unit + 80 integration tests passed**. Dart build_runner completed; ten new Dart tests passed (shared vectors/UUID, hook reversals, manual ownership, form and Link/Dismiss persistence). **349 Flutter tests passed** and Flutter analysis reports **no issues**. No native Android code changed; no APK build, merge, release publication or CI watching.

## v0.12.0 action widgets (2026-11-30)

- Water: daily target, +250/+500 ml and last-widget-record Undo; energy 1?5 writes EnergyCheckIn headlessly. Fitness shows kcal and active minutes; radio offers foreground Play/Pause and next favourite; quick actions has shared 2?8 tile configuration. Settings includes Hide sensitive values on widgets. Version bumped once to `0.12.0+19`.
- Decisions made: local-only profiles remain eligible, matching existing habit actions. Debounce is persisted for one second per action family inside the SQLite transaction. Water Undo is single-level and stores the generated record id locally, so manually added water cannot be removed. Radio always takes the safe foreground-screen path before invoking MusicHandler; disabled radio opens its opt-in setting. Quick-action selection is shared by instances; resize to 4x2 for eight tiles.
- Decisions made: **Focus timer widget dropped**. No existing focus countdown/pause/session logic exists in this repository; Focus Shield is a VPN and the existing DevDesk timer requires a project. A separate headless 25/50-minute state machine would not reliably reuse the existing logic as requested. Only this widget is dropped. The Start focus quick tile invokes the existing project-picker/timer flow.
- Local verification: Flutter analysis has no issues; full suite passed 338 tests, with the final privacy regression bringing coverage to 339 (22 focused widget tests passed). Backend passed 216 unit and 74 integration tests; Kotlin passed 35 full and 22 lite tests. APK packaging and GitHub CI are completed in the release entry above when published.
- Device checks pending: launcher sizing (especially 1?1 Water), light/dark and TalkBack; signed-out stale taps, rapid taps, process-death actions, radio foreground startup/ICY/favourites, privacy, and full/lite sideload with Play Protect.

## GitHub release v0.11.0 (2026-11-30)

- Release: [Core360 v0.11.0](https://github.com/saikishorr/core360/releases/tag/v0.11.0), app `0.11.0+18`, restoring live radio while keeping Audius removed. Includes the six verified full/lite universal/ARM64/ARM32 APKs and `Core360-0.11.0-SHA256SUMS.txt`. Only APKs and checksums are release assets; signing keys and local configuration remain private.
- Local checks passed: Flutter analysis clean, all **322 Flutter tests** (the timing benchmark isolated), **216 backend unit + 74 integration tests**, and **33 full + 20 lite Kotlin tests**. APK signature, version, icon, cleartext, lite permission, source-cache and universal/split consistency checks passed as recorded below. Release notes contain the final CI status and uploaded-asset verification.
- Enable Settings → Media → Live radio, then Music → Radio. Keep the same ABI variant when updating an existing split APK. The existing debug-signing certificate matches previous releases. Physical-device checks remain pending as listed below.
- Initial release CI passed backend and **321 Flutter tests**, including all radio tests, but the existing time-report widget test assumed sessions started 42 minutes and three hours ago must be in the current week. Its run just after Monday midnight correctly excluded those previous-week sessions. The assertion now checks the displayed week while retaining the independent all-session total of 102 minutes. The corrected file passed all **6 tests** locally and Flutter analysis remains clean. This is a test-only correction; release application source and APKs remain unchanged. Final CI status is linked in the release notes.

## Radio APK packaging (2026-11-30)

- Built all six restored-radio APKs using `bash scripts/build-apks.sh`: `dist/Core360-0.11.0-{full,lite}-{universal,arm64-v8a,armeabi-v7a}.apk`. App version `0.11.0+18`, application source commit `fcb22d3`; no app source changed during packaging. Checksums: `dist/Core360-0.11.0-SHA256SUMS.txt`.
- Verified all six APK signatures match the previous release's signing certificate, version names, retained `drawable/ic_stat_core360`, cleartext disabled and lite without notification listening. Universal/split Dart libraries match for each flavor and architecture; eight build-cache checks match the final media source files. Both flavors' merged release manifests also passed inspection. Ignored logs and verification results are under `mobile/build/radio-*`.
- These APKs include live radio without Audius. Enable Settings → Media → Live radio, then Music → Radio. Use the matching ABI variant when updating an existing split APK. Physical-device playback checks below remain pending; see the v0.11.0 release entry above for publication.

## v0.11.0 - Restore live radio without Audius (2026-11-29)

- Corrects the earlier removal: only Audius was intended to be removed. Restores the existing Radio Browser implementation from local Git recovery objects, strips Audius clients, shelves, login/key configuration and related UI, and retains the final local-folder changes. Version `0.11.0+18`.
- Settings → Media → Live radio defaults off using the new `media.radioEnabled` preference, without reusing old online-music consent. Music → Radio works even with an empty or inaccessible local library. The explanation covers directory searches/filters/station ids, IP addresses, device-only history and no downloads. Disabled radio performs no directory or DNS requests; artwork is gated by consent too.
- Restores discovered/randomized mirrors with failure fallback, India-first votes ordering, ten language filters, eleven tag filters, station-name search, other-country choices, HTTPS/lastcheckok filtering, favourites and recent stations (UUID/name/logo only), visible-only Live now ICY probes at most every 30 seconds, and data saver preferring lower bitrates on cellular transport.
- The existing app-wide MusicHandler plays radio as a single live item replacing the queue. Source extras distinguish local/radio; LIVE has no seek action, and ICY titles reach the media item, mini-player, notification and widget. Reconnect uses a roughly 30-second deadline and a recoverable error. Local queue playback remains intact. Reports separate local and radio minutes. Online items expose station homepages rather than file actions.
- Official source/terms reviewed: [Radio Browser discovery guidance](https://api.radio-browser.info/) and [server API](https://de1.api.radio-browser.info/); details in [music-sources.md](docs/music-sources.md). No API key or new package. Generic `Core360/0.11.0` User-Agent. The development query returned **734** Indian stations with **128 HTTP-only stations hidden** on 2026-11-29. Cleartext remains disabled; lite excludes notification listening.
- Verification complete: Flutter analysis **no issues**; **321 Flutter regression tests passed** with concurrency 2, plus the unchanged DevDesk timing test run separately (**1 passed**, **1,926 ms** against 2,000 ms), covering all **322 tests** including **9 radio tests**. Backend **216 unit + 74 integration tests passed**; Kotlin **33 full + 20 lite passed**, including both flavors' Android compilation. Both merged debug manifests retain cleartext disabled and lite excludes notification listening. The first suite exposed a radio refresh callback returning a Future, premature unhandled network errors and a short-screen error layout; these were fixed and covered by the passing radio screen test. Its unrelated initial DevDesk timing failure (2,078 ms) passed in isolation without changing its threshold. Verification logs remain ignored under `mobile/build/radio-*`.
- Physical-device checks pending: radio on Wi-Fi and mobile data, ICY title changes in mini-player/notification/widget, data saver, network loss/recovery, favourites/recent stations and local folders on Android 9/14. At implementation time the published v0.10.1 predated this restoration.

## v0.10.1 - Local music folders and release cleanup (2026-11-29)

- Version `0.10.1+17`. Retains Songs / Albums / Artists and adds Folders with album-art covers under the current sort, song counts, total duration, Play folder / Shuffle, displayed-order playback, saved `media.musicView`, and header/system Back.
- Music folder names and stable SHA-256 ids come from `relative_path` on Android 10+ and the parent of `_data` on Android 7-9. Full filesystem paths never reach Dart. Album metadata remains separate from folder metadata.
- Removed the unreleased online music experiment in full: Audius, live radio, discovery/search clients, stream/ICY/reconnect code, online settings, favourites/history views, build-key configuration, fixtures and source-specific docs. Music playback and reporting use the established local player. Old unreferenced device preference/history rows are left untouched; no network code reads them.
- Android Gradle wrapper files are included so CI can run flavor unit tests on a fresh checkout. Generated Kotlin cache files are ignored. User preference recorded in `AGENTS.md`: create local commits after verified coding work; remote publishing still requires an explicit request.
- Local verification: backend build clean, **216 unit + 74 integration tests passed**; Flutter analysis **no issues**, **313 Flutter tests passed**; Kotlin **33 full + 20 lite passed**. The unchanged DevDesk performance check passed at **1,314 ms**. Logs are ignored under `mobile/build/local-music-*`.
- Release package: [Core360 v0.10.1](https://github.com/saikishorr/core360/releases/tag/v0.10.1), full/lite x universal/arm64-v8a/armeabi-v7a, plus `SHA256SUMS.txt`. See the release notes for final APK manifest/resource checks and GitHub CI results.
- Release verification: all six local APKs built successfully; signatures match v0.9.0, cleartext is disabled, lite excludes the notification listener, notification icons survive shrinking, and universal/split Dart libraries and final source caches match. All seven draft upload sizes and SHA-256 digests match local files. Initial CI passed backend, Flutter, Kotlin and full release checks but exhausted the hosted runner's disk during lite packaging. The mobile job now removes unused preinstalled .NET, Haskell, Swift and CodeQL toolchains before Android builds; backend runs on its own runner. Final CI confirmation is recorded in the release notes.
- Physical-device checks pending: music folders on Android 9 and Android 14, folder cover/order/duration, Play folder / Shuffle, Back navigation, playback notification and home-screen widget. No connected Android device is currently available. Existing signing configuration/fallback is retained.

## GitHub release v0.9.0 (2026-11-29)

- Published https://github.com/saikishorr/core360/releases/tag/v0.9.0 from commit `33ea4c4`, app version `0.9.0+15`, in the private repository. Includes six APKs (full/lite × universal/arm64-v8a/armeabi-v7a) and `SHA256SUMS.txt`; no personal exports or signing keys were uploaded.
- Existing APKs match the recorded verified build hashes. Rechecked package/version, archive integrity and signatures; Flutter's own cache-hash check confirms the final illustration, seed and player sources. GitHub asset sizes and SHA-256 digests match all seven local files. Existing debug-signing fallback and pending physical-device checks are explained in the release notes.
- GitHub CI now confirms backend build/tests, PostgreSQL migrations, Docker build, Flutter analysis and Flutter tests passed. The Android step fails on a fresh checkout because `./gradlew` is ignored and absent; subsequent CI APK builds were skipped. This workflow issue remains open. Local Kotlin tests and the attached local APK builds passed as documented below. No application source changed for release publication.

## Repository publication verification (2026-11-29)

- Repository: https://github.com/saikishorr/core360
- Reviewed the pending Android full/lite, media and exercise illustration changes. Backend build passed with three existing xUnit analyzer warnings; **216 unit + 74 integration tests passed**. Flutter analysis reported **no issues**; a complete sequential rerun passed **312 tests**. Kotlin tests passed for both flavors: **31 full + 18 lite**.
- The first concurrent Flutter run passed 311 tests and failed the existing DevDesk performance threshold (2,517 ms versus 2,000 ms). The clean sequential suite passed that check at 1,305 ms without source changes.
- Scanned all 58 existing local commits with per-revision text searches and the full history patch, plus tracked and non-ignored pending files. No real credentials or private personal records were identified; matches were synthetic fixtures, example configuration, public merchant references and code patterns. `secrets.dart` contains the device credential scanner. Gitleaks was unavailable, so Git-based scans were used.
- Verified ignore coverage for personal exports and APKs under `dist/`, environment files, Android signing configuration, local app settings and build outputs. Added repository-wide `*.jks` and `*.keystore` exclusions. No historical Git object or publishable working file reaches 50 MiB. Ignored personal exports, signing material and build artifacts remain local.
- Confirmed `feature/devdesk` contains `feature/concepts-batch-a`; `main` was created from the integrated work and set as the GitHub default. All three branches were pushed with upstream tracking. Commit authors and committers are all `saikishorr`; the configured identity is retained.


## v0.9.0 - Offline exercise illustrations (2026-11-27)

- Version `0.9.0+15`. Adds original offline start/end vector figures for all **40 seeded exercise definitions** (29 catalog entries, 11 generated bodyweight/pause variants; 25 movement illustrations with shared tempo art). Figures show equipment, directional arrows and LifeOS-accent muscle highlights with theme foreground tokens. No new package, downloaded image or remote asset. Art source and **CC0-1.0** dedication: [exercise illustration documentation](docs/exercise-illustrations.md).
- The workout player uses a large picture above a compact readable timer, alternating once per second. Pause, background, reduced motion, disabled TickerMode and the saved Exercise animation switch stop decorative playback. Reduced motion shows both positions. Timed per-side sets label left/right and mirror at the existing switch threshold; untimed rep sets retain the existing left-then-right workflow. Rest/get-ready shows Up next, the next picture and first cue. Instructions pause the workout, show numbered cues, muscles, equipment and common mistakes; dismissal leaves Resume available. Safety note stays visible. Library, exercise picker and routine editor use new thumbnails; the exercise form has an optional visual picker.
- New seeds use `exercise:<base-key>`; unknown and legacy muscle keys keep icon fallback. The insert-only seed now has an idempotent upgrade through LocalStore.save/outbox for recognized built-ins with the original unchanged muscle key. It preserves user-created rows, changed keys, cues, notes and deletions, recognizes renamed records in saved local/account namespaces, and runs at startup/seeding/after sync pulls. Old generated variants with null keys resolve by built-in name without being mutated. New seed Notes and the bundled guidance catalog include original common-mistake text. No backend exercise seeder exists; no schema, maths, timing, cue, TTS or vibration code changed.
- Validation: backend build **0 warnings/errors**, **216 unit + 74 integration passed**. Flutter analysis **no issues**; final full suite **312 passed**, including every seeded key, fallback, scoped/idempotent outbox upgrade, movement-direction arrows, light/dark rendering, work/rest pictures, per-side mirroring, instructions pause/resume and a **320 x 568 reduced-motion viewport**. Original renderer contact sheets were inspected in light and dark themes. No build_runner generation was needed; no Android source was changed in this task, so Kotlin tests were not rerun.
- All **six final release APKs** built through `bash scripts/build-apks.sh`. `aapt2 dump resources` lists **drawable/ic_stat_core360 in all six**; badging confirms package/version (0.9.0, base build 15). Universal and ARM split `libapp.so` SHA-256 hashes agree within each flavor, and Flutter build-cache hashes match the final fitness seed, player and illustration source. Validation logs, resource/badging dumps and SHA-256/size metadata are ignored under `mobile/build/exercise-*`.
- APK sizes versus the existing **0.8.0** artifacts; no added dependency or raster asset:

| Flavor | ABI | Bytes | Increase |
|---|---|---:|---:|
| full | universal | 86,990,928 | +262,144 bytes (0.3023%) |
| full | arm64-v8a | 31,474,945 | +131,072 bytes (0.4182%) |
| full | armeabi-v7a | 30,048,275 | +65,536 bytes (0.2186%) |
| lite | universal | 86,974,380 | +262,144 bytes (0.3023%) |
| lite | arm64-v8a | 31,458,393 | +131,072 bytes (0.4184%) |
| lite | armeabi-v7a | 30,031,727 | +65,540 bytes (0.2187%) |

- **Device checks pending:** no connected Android device (`adb devices` empty), so no mid-range profile frame-time claim. Check arm's-length readability during a workout, small phone/large-text layout, dark mode, reduced motion, side orientation and native TTS/vibration/notification behavior. No native Android source was changed in this task. Existing lite/full and media changes were retained; no commit created.

## v0.8.0 - Media folders, queues, loading and report (2026-11-27)

- Version `0.8.0+14`. Shared per-kind sorting preserves video preference compatibility; photo Date/Folders views now show folder cards and drill down, with system Back and folder-scoped swiping. Date headers appear only for newest/oldest. Music sorts songs and playback queues in displayed order, with alphabetic album/artist groups, selection within Songs or a group, Select all / Play / Play next / Add to queue, per-song queue actions, deduplication and shuffle-aware insertion.
- Loading: 64 MiB byte-bounded RAM LRU (uri + thumbnail size), memory-pressure eviction, four Dart requests at a time with newest-visible-first priority and disposal cancellation, native cancellation signals and a CPU-sized 2-4-thread pool. Tiles decode at 320 px; full viewer decoding remains separate. Library queries stream 120-row pages and reuse RAM snapshots only while MediaStore generation/version is unchanged (older Android: count + latest date; selected-photo grants also fingerprint visible ids). Folder/date groups update as pages arrive. No disk cache.
- Performance evidence: synthetic warm-scroll harness, 100 visits to one tile with a simulated 2 ms decode: **421 ms / 100 calls before; 11 ms / 1 call after; 99% cache hits** (repeat: 366 ms / 11 ms). Mocked first-page query: **15-16 ms for two rows**. These are host test measurements, not Android library/decode measurements. Debug builds log first-page latency, thumbnail throughput and hit rate without names/uris. Native code benchmarks JPEG 80 versus WebP 75 on the same first thumbnail per process and retains the faster encoder in RAM, logging only microsecond timings in debug builds. **No connected device: actual first-page <300 ms, big-library throughput and codec timings are unmeasured.**
- Media report from the library and full player: music/video today, Monday-based week, month and all-time totals, 7/30-day bars, top songs/videos, artists/albums and day streak. Position deltas count only ready playback, reject seeks, cap samples at 3 seconds, split at user-zone midnight through AppTime, flush at most every 30 seconds and on pause/stop. Clear media history is confirmed. Missing ids display Removed file.
- New stored items, all device-only: `media.photoSort` and `media.musicSort` (enum mode), `media.photoView` (Date/Folders). Existing `media.videoSort` / `media.videoView` remain compatible. Drift **v4** adds `media_days(day, kind, media_id, milliseconds)` with one aggregate per user-zone calendar day / kind / id; no titles, artists, albums, paths or file bytes. It is outside the entity registry, sync, outbox, backup and export and is deleted by local-data wipe. Queue contents, library metadata, generation signatures, selection and thumbnails stay in RAM; nothing is uploaded or copied.
- Validation: build_runner completed; Flutter analysis **no issues**; **301 Flutter tests passed**, including report chart/range/confirmed-clear UI and Drift v3-to-v4 / v1-to-v4 migration preservation. Backend **216 unit + 74 integration tests passed**. Kotlin **31 full + 18 lite tests passed**. All six release APKs built through `bash scripts/build-apks.sh`: `dist/Core360-0.8.0-{full,lite}-{universal,arm64-v8a,armeabi-v7a}.apk`. `aapt2 dump resources` confirms **drawable/ic_stat_core360 in all six**; package/version dumps match. Validation transcripts are ignored under `mobile/build/media-upgrade-*.log`; artifact details are in `mobile/build/media-upgrade-artifacts.json`. No commit created.
- **Device checks pending:** Folders with a large Screenshots folder and arrow/system Back; scrolling a big library and timing/codec debug counters; photo swipe collection and full-size zoom; music sort and queue order; selection from albums/artists; shuffle Play next and queue reorder/remove; totals across real listening, pauses, seeks, midnight and app death; clear history. Full/lite sideload checks remain applicable.

## v0.7.2 — Full and lite Android distributions (2026-11-27)

- Version `0.7.2+13`. Adds `distribution` flavors `full` and `lite`, both using `com.core360.core360` and the existing signing configuration so updates retain data. Full keeps notification capture; lite omits its listener, action receiver, parser and capture code. Shared draft/history reading remains available. Flavor/capability comes from Android through `core360/signals`, without a custom Dart define.
- Lite payment capture and interruption counts show **Not available in this build** with an explanation and no permission or activation prompt, including direct routes and saved full settings. Manual transaction entry, existing drafts, music, videos, VPN, usage stats, location and other signals remain available. The music notification icon keep rule is preserved.
- Build script produces `dist/Core360-0.7.2-{full,lite}-{universal,arm64-v8a,armeabi-v7a}.apk`; CI and build/test documentation select flavors explicitly. [Manifest audit and validation details](docs/audits/android-lite-distribution-2026-11-27.md).
- Verification: Flutter analysis clean; **287 Flutter tests passed**, including three lite widget tests. Kotlin **31 full + 18 lite tests passed**. Backend untouched; backend tests not run as requested. All six release APKs built successfully; manifest and resource dumps pass: listener/receiver present only in full; no SMS/accessibility declarations in either; `drawable/ic_stat_core360` retained in both. All six certificates match the current release (`4557b61e…6e55`).
- **Device check pending:** install the lite APK from WhatsApp on an Android phone in India with Play Protect on; verify installation/update with existing data retained, music, videos and remaining signals. Static manifest verification cannot establish device acceptance. Keep the same ABI when updating an existing split APK because of Flutter's ABI version-code offsets.

## v0.7.1 — Music crash fix, video sorting and folders (2026-11-27)

- **Fixed: the app closed whenever music started.** Release resource shrinking removed `drawable/ic_stat_core360`, which only Dart references by name (`AudioServiceConfig.androidNotificationIcon`). audio_service then posted its foreground playback notification without a valid small icon, and Android killed the app. `res/raw/keep.xml` now keeps the icon. This applied only to release APKs; debug builds don't shrink resources.
- Videos: an **All videos / Folders** toggle (folders are MediaStore buckets, with count, total size and a cover), a drill-down into a folder (system Back returns to the folder list), and a sort menu: newest, oldest, name A–Z/Z–A, longest, shortest, largest, smallest. Ties are stable. The sort and view are remembered in the local key/value store. MediaStore `_size` is now read; rows show duration · size · date · folder.
- Version `0.7.1+12`. Verification: `flutter analyze` clean; 284 Flutter tests passed (one new test for sorting, folder grouping and size formatting); 31 Kotlin tests passed. `aapt2 dump resources` confirms `drawable/ic_stat_core360` is in the release APK. APKs: `dist/Core360-0.7.1-{universal,arm64-v8a,armeabi-v7a}.apk`. Device check pending: start a song from Songs/Albums/Artists and use the notification controls.

## v0.7.0 — Local media player and home screen widgets (2026-11-27)

- Version `0.7.0+11`. Retains the offline gallery/video/music players and filename search below, with exactly three notification actions (Previous, Play/Pause, Next), full media metadata and stop on notification dismissal.
- Five additional Android providers and XML layouts: Tasks (2×2, resizable to 4×2, up to five task editor links), Finance (2×1, safe-to-spend and net worth using the existing calculations), Habit tracker (4×2, six scheduled habits in two columns, completion circles and streaks), Fitness (4×1, planned routine Start link or completed session kcal), Now Playing (4×1, bounded in-memory artwork, title, artist and native media-session controls; Open Player when no track is loaded). Today retains its playing-track/pause row; Clean streak is retained.
- All seven widgets refresh after record changes and every ~15 minutes via an offline WorkManager job, including local-only sessions. Media widgets update on track/playback changes; provider metadata also requests hourly refresh. Widget surfaces/text/borders match light/dark design tokens with a theme overlay. Android scheduling remains subject to battery/Doze delays.
- Habit widget actions run headlessly through `LocalStore.save` and the normal outbox, complete the target once, and reject stale-date, archived, future-start, unscheduled and missing habits. No backend entities or migrations. Shared Drift isolates/busy timeout and resume snapshot refresh support concurrent background engines.
- Added `photo_manager 3.12.0`, `chewie 1.18.1`, `on_audio_query 2.9.0`; existing `video_player`, `just_audio`, `audio_service`, `audio_session`, `permission_handler` and `home_widget` remain. The BSD-3-Clause Android implementation of `on_audio_query` is vendored under `mobile/third_party` with a documented namespace/SDK/JVM build compatibility patch for AGP 9. Native in-place MediaStore access and custom video controls continue to avoid file copies and persistent media caches.
- Verification: `flutter analyze` reports no issues; **283 Flutter tests passed** (277 baseline + five widget data/action tests + one notification-control/metadata test). **31 Kotlin tests passed**; backend **216 unit + 74 integration tests passed**. Existing dependency/Gradle deprecation and three backend xUnit analyzer warnings remain. Validation transcripts are ignored under `mobile/build/media-widgets-*.log`.
- Release APK built successfully: `dist/core360-v0.7.0-media-widgets.apk` (86,400,336 bytes; source/copy SHA-256 verified). APK manifest confirms version 0.7.0, build 11, min SDK 24 and all seven widget providers. No release keystore is configured; this machine uses the existing debug-signing fallback for sideloading. Device checks remain: Android 28/33/34+ permissions and media behavior listed below; launcher rendering/resizing in both themes; cold task/fitness/music links; offline habit check-off with the app closed/reopened; notification/lock-screen/widget playback actions and dismissal; periodic refresh across midnight.

## Local media player (2026-11-27)

- LifeOS Media provides photo album/date grids, swipe/pinch/double-tap viewing, sharing and confirmed deletion; video thumbnails/durations and a landscape player with seek/skip, brightness/volume swipes, lock, screen-on, foreground-only playback and saved positions; songs/albums/artists, mini/full music players, background notification, shuffle/repeat and a reorderable/removable queue. Notification dismissal stops playback. Global search includes granted media file names; Today shows the playing track and a native pause action.
- Android MediaStore bridge reads files in place and decodes thumbnails/artwork in memory. No file copies, persistent media cache, network, backend entities, migrations, outbox entries or backup media. Drift's existing local key/value store holds only ids, modes, video positions and permission-explanation flags. First-open explanations precede permission requests; API 24–32 legacy storage, API 33+ granular media, API 34+ selected photos/videos and API 28 deletion write access are handled separately. Minimum SDK remains 24.
- Packages: `video_player 2.14.1`, `just_audio 0.10.6`, `audio_service 0.18.19`, `audio_session 0.2.4`, `permission_handler 13.0.2`. `AudioServiceFragmentActivity` retains biometric support. Widget pause goes directly to the media session without launching the UI.
- Verification: backend build passed (3 existing xUnit analyzer warnings); 216 unit + 74 integration tests passed. Flutter analysis is clean; all 277 tests passed (269 baseline + 8 media tests covering permissions, denied-access UI in both themes, filename search without permission prompts, video resume, queue edits/dismissal and exclusion from sync/backup). Kotlin 31 tests passed (27 baseline + 4 high-resolution image memory-bound tests), including compilation of the new Android bridge and media service configuration.
- Device checks pending: no Android device is connected. Verify API 28, 29, 33 and 34+ permission denial/revocation/selection, system delete approval/cancel, photo sharing/zoom, landscape/back/lock and background video pause, brightness reset, saved video resume, audio focus/headset unplug, background music/notification dismissal and widget rendering/pause on a phone. The widget media row is placed immediately below its header to stay visible at compact sizes.
- Release APK built successfully and copied to `dist/core360-v0.6.0-media-player.apk` (86,342,072 bytes; universal, v0.6.0+10, min SDK 24). No release keystore is configured on this machine, so this sideload build uses the project's debug-signing fallback.

## Goal-aware home fitness and diet (2026-11-27)

- Extends the existing fitness feature and `PlanningProfile`; no duplicate workout, meal, weight or goal entities. Nullable `FitnessGoal` distinguishes an unselected goal from gain/lose. Settings and first-launch setup use the same two cards; switching is confirmed and device writes run in one transaction through `LocalStore.save`.
- Two stable-id meal plans, a bodyweight circuit and harder bodyweight variants, gain-only 500 kcal shake, loss BMR floor, goal chips and shared server/device trend suggestions. Existing fitness integrations consume the selected plan and schedule. History is retained on switches and repeated seeding.
- EF `GoalAwareFitness` generated and SQL regenerated; Drift v3 preserves existing records/outbox and leaves the goal unselected until the user chooses. Migration has not been applied to the local PostgreSQL service in this task.
- Validation: backend 216 unit + 74 integration tests passed; Flutter analysis: no issues; all 269 tests passed (including first-launch goal selection, confirmation cancellation, loss targets/BMR floor, inclusive feedback boundaries, stable seeding and retained history). Kotlin 27 tests passed; no Android source changes. An existing exam UI fixture now initializes the user's timezone before building relative dates, fixing its near-midnight failure.
- Decisions: keep Burn 100 at most twice weekly for both paths; 615 s work/rest + 10 s preparation = 625 s elapsed. Inclusive trend thresholds follow the requested vectors. Loss keeps the existing shift-anchored schedule/integrations; additional conditioning days are not seeded.
- Release APK built successfully (83,185,484 bytes): `dist/core360-v0.6.0-fitness.apk`. Build/test transcripts are in the ignored `mobile/build/fitness-validation/` directory.
- Physical-device checks remain: native voice/beeps/vibration, countdown notification, screen-on and lock/background/process-restart behavior. The existing player catches up from persisted wall-clock deadlines; background cue alarms can be delayed by Android.

## Home workout player, weight-gain program and home diet (2026-11-26) ✅ (🟡 device) – unreleased with Invest360 phase 1 as app version 0.6.0+10

| Check | Result |
|---|---|
| Scope | Equipment inventory, exercise library, timed player (wall clock, cues, restore), routine builder, "Burn 100 Calories" + Full Body A/B, weekly A/B template in shift-free windows, progressive overload + deload (approval only), diet target with explained inputs, Indian home-food plan with a vegetarian Saturday, today's plate, grocery list → FinTrack draft, weight-gain feedback, dashboard/planner/close-out/reviews/notifications/widget/exports/starter import |
| Entities | 12 new (100 → 112): `EquipmentItem`, `ExerciseDefinition`, `WorkoutRoutine`, `RoutineStep`, `WorkoutSession`, `WorkoutScheduleSlot`, `FoodItem`, `MealPlan`, `MealPlanDay`, `MealSlot`, `MealSlotItem`, `DietRule`; `PlanningProfile` (diet setup) and `DayCloseOut` (workout/ate-to-plan) extended; workouts and meals still log to `HealthRecord`, blocks are `CalendarEvent` routine blocks |
| Backend | Build 0 errors; **215 unit + 73 integration passed** (baseline 200 + 69; new `FitnessTests` = the 7 shared vectors + planner/ids/capacity, `FitnessApiTests` = validation, Saturday rule, conditioning cap, shift-moves-workout, session log + sync order) |
| Flutter | Analysis clean; **265 tests passed** (baseline 236; new `fitness_test.dart` 23, `fitness_ui_test.dart` 6 incl. light/dark accessibility of 14 screens and player restore-after-kill) |
| Kotlin | **27 passed** (24 + 3 `WorkoutCuesTest`) |
| Database | Migration `HomeFitnessAndDiet` (additive, defaults for existing profiles) applied to local PostgreSQL 18 on API start, 0 errors; `docs/sql/initial_schema.sql` regenerated (117 tables); device schema v2 (index only, v1 → v2 upgrade tested) |
| Not verified | On a phone: TTS voice/language, beeps and vibration, keep-screen-on, the ongoing countdown notification and background cue alerts (inexact alarms – may arrive late while the app is frozen), drag-to-reorder ergonomics, home-widget line rendering |

Decisions (spec unclear): see `CHANGELOG.md` 0.6.0 and the final report – integer grams for loads, enum values in camelCase (`pullUpBar`, `nonVeg`), generic `records` table instead of new Drift tables, `HealthRecordId` as a plain id, birth year instead of age, base plan ≈ 3,300 kcal scaled to the target, workout placement nearest wake + 7 h, water target 2.5 l (+500 ml on workout days).

## Invest360 phase 1 – portfolio foundation (2026-11-26)

| Check | Result |
|---|---|
| Scope | Investment accounts, instruments, buy/sell/dividend/split/bonus, FIFO P&L, XIRR, allocation & exposure alerts, SIPs + calculator, AMFI NAV sync, FinTrack cash mirror / net worth / safe-to-spend. Details: `PROGRESS_INVEST360.md` |
| Backend | Build 0 errors; 184 unit + 64 integration passed (baseline 156 + 58); live AMFI test passed with `CORE360_NET_TESTS=1` |
| Flutter | Analysis clean; 200 tests passed (186 + 14) |
| Database | Migration `Invest360Foundation` (additive, 6 tables) applied to local PostgreSQL 18; smoke run with a live AMFI refresh, 0 server errors; SQL script regenerated |
| Audit | `docs/invest360/` – evidence-based safety score 53/100 (not ready for financial decision-making: research/IPO/integrations not built, no device testing) |
| Not verified | On-device screens; backup/restore of the new tables; performance |
| Phase 2 step (same day) | CSV/xlsx trade import with duplicate detection and holdings reconciliation (device); Flutter 208 tests passed, analyze clean |
| Watchlists & alerts (same day) | Watchlists, price alerts (crossing rule shared server/device), SIP reminders; migration `InvestWatchlistsAndAlerts` applied; backend 191 + 65, Flutter 215 passed |
| Bug fix | Device reminders for monitoring, infrastructure, deployments and energy/forecast were never scheduled (records not loaded by the notification service) – fixed with a regression test |
| Hardening (same day) | Editor over-sell check, price retention, SIP dates in the calendar, monthly review reminder, a11y tests for all Invest360 screens (fixed FinTrack accent contrast); backend 192 + 66, Flutter 220 passed |
| Research journal (same day) | Thesis entries with version history, then-vs-now and review reminders; migration `InvestResearchJournal` applied; backend 194 + 67, Flutter 224 passed |
| Periodic review (same day) | Investments section in day/week/month/quarter/year reviews and exports; Flutter 226 passed |
| Value history (same day) | Month-end values, returns and drawdown derived from recorded trades and prices (no migration); backend 198 + 68, Flutter 231 passed |
| Paper portfolio (same day) | Notional practice portfolios with fixed entry prices and no backdating; migration `InvestPaperPortfolio` applied; backend 200 + 69, Flutter 236 passed |
| Note | One synthetic smoke-test user (`smoke…@example.com`) remains in the local dev database |

## Android sensitive-access audit (2026-11-25)

| Check | Result |
|---|---|
| Audit report | [Permission inventory, regression matrix, findings, device steps and recommendations](docs/audits/android-sensitive-access-2026-11-25.md) |
| Provisional privacy-readiness score | 4/10 under the report's explicit rubric; privacy sign-off withheld |
| Production behavior | Unchanged; only audit docs and synthetic regression tests added |
| Backend | Build passed (2 existing xUnit analyzer warnings); 156 unit + 58 integration tests passed |
| Flutter | Analysis clean; 186 tests passed (178 existing + 8 audit tests) |
| Kotlin / APK | 24 tests passed (20 existing + 4 audit tests); debug APK built; merged manifest regenerated (0.5.0+9, min 24, target 36) |
| Android device testing | Not Run: adb has no devices; AVD hypervisor driver missing; software emulation not attempted |
| Main findings | Pending uploads survive sync opt-out; native signals survive sign-out; usage can backfill consent gaps; disclosure/retention/export defects; no production fixes applied |
| Evidence | Sanitized logs, manifest merger inventory, JUnit summary and APK hash in docs/audits/evidence |

## Verification log – DevDesk phases 2–5 (2026-11-25)

- `dotnet test`: 156 unit + 58 integration passed (new: releases, deployments, time tracking, API workspace, database docs, infrastructure, monitoring incl. retention, freelance, profitability, DevDesk insight rules, DevDesk security (cross-user references, secret-free exports), offline sync batch). `ProbeLiveTests` (real HTTPS check + loopback block) ran and passed with `CORE360_NET_TESTS=1`.
- Migrations `ReleaseManagement`, `Deployments`, `DevTimeTracking`, `ApiWorkspace`, `DatabaseDocs`, `Infrastructure`, `Monitoring`, `Freelance`, `ProjectFinance`, `Portfolio` applied to local PostgreSQL 18; the monitoring worker ran against it without errors; `docs/sql/initial_schema.sql` regenerated (92 tables).
- `flutter analyze`: no issues; `flutter test`: 178 passed (incl. accessibility guidelines in light and dark, and a worst-case performance smoke test: rules 96 ms, full DevDesk pass ~0.9 s at 5k tasks / 7.5k checks).
- Not verified on a phone: see `PROGRESS_DEVDESK.md` → *Needs device testing*.

## Verification log – DevDesk phase 1 (2026-11-25)

- `dotnet test`: 77 unit + 44 integration passed (new: `DevDeskTests` shared vectors – workflow, issue timestamps, bug statistics, progress, deadlines; `DevDeskApiTests` – stage/status, bug lifecycle, cross-project rejections, summary incl. filter and user isolation, snippet revisions on REST vs sync).
- Migration `DevDeskFoundation` applied to local PostgreSQL 18 on API start; `docs/sql/initial_schema.sql` regenerated.
- `flutter analyze`: no issues; `flutter test`: 124 passed (new `devdesk_test.dart`, `devdesk_ui_test.dart`). Drift codegen re-run (no table changes – generic `records`).
- Not verified on a phone yet: navigation with five tabs + floating Quick Add, Kanban drag between stages, attachments on bugs, clipboard copy, Markdown rendering of long notes.

## Verification log – planning concepts, Batch A (2026-11-25)

| Check | Result |
|---|---|
| `dotnet test` | ✅ 103/103 (61 unit incl. shared vectors for sleep debt/forecast, capacity, SM-2/exam progress, safe-to-spend/recharge; 42 integration incl. planning profile, energy forecast, capacity, revision review hook + progress, safe-to-spend) |
| EF migrations `PlanningAndForecast`, `Commitments`, `RevisionEngine`, `SafeToSpend` | ✅ generated; `docs/sql/initial_schema.sql` regenerated (65 tables); ✅ applied to local PostgreSQL 18; smoke test (forecast, capacity, review → reschedule, exam progress, recharge, safe-to-spend, export, account deletion) with 0 server warnings |
| `flutter analyze` | ✅ No issues |
| `flutter test` | ✅ 108/108 (forecast, capacity, revision, revision UI incl. import + review session + exam screen, safe-to-spend + UI) |
| Kotlin unit tests | ✅ 20/20 (widget layout/HomeWidgets changed) |
| On-device | ⬜ needs a phone/emulator: pre-shift forecast notification, safe-to-spend widget line, review session ergonomics |

## Verification log – shift-worker features (2026-11-25)

| Check | Result |
|---|---|
| `dotnet test` | ✅ 69/69 (34 unit incl. shared vectors for routines, weight trend, adherence, insight maths; 35 integration incl. routine regeneration on create/move/delete, energy sync, close-out/adherence endpoint, signal days, drafts, shift-worker insights) |
| EF migrations `ShiftRoutines`, `EnergyAndWeight`, `CloseOut`, `PassiveSignals`, `PaymentDrafts` | ✅ generated; `docs/sql/initial_schema.sql` regenerated (57 tables). ✅ applied to local PostgreSQL 18; smoke test (routine generation, adherence, insights, account deletion) with 0 server errors |
| `flutter analyze` | ✅ No issues |
| `flutter test` | ✅ 74/74 (routine + reconciliation, wellbeing, close-out incl. widget test, signals model + device-only storage, drafts, shift-work insights, dashboard summary/widget lines) |
| Kotlin unit tests (`./gradlew :app:testDebugUnitTest`) | ✅ 20/20 – signal processing (midnight crossing, missing events, API 24–27 fallback, incremental runs, doomscroll, steps/reboot, geofence, notification counts) and payment parsing/de-duplication with real Indian UPI/bank samples |
| `flutter build apk --debug` | ✅ built (new manifest entries, Kotlin module, play-services-location, work-runtime) |
| `flutter build apk --release --split-per-abi` (R8) | ✅ built (arm64-v8a, armeabi-v7a, x86_64) with R8 – debug-signed until a release keystore exists |
| On-device behaviour (usage access, notification listener, geofence, step sensor, WorkManager job, widgets, notification actions) | ⬜ needs a physical Android phone – see "Shift-worker features: device checks" below |

## Verification log (2026-11-24)

| Check | Result |
|---|---|
| `dotnet build` (backend, .NET 9) | ✅ 0 warnings, 0 errors |
| `dotnet test` | ✅ 46/46 passed (20 unit, 26 integration through the full HTTP pipeline on SQLite in-memory) |
| EF Core migration `InitialSchema` | ✅ generated; idempotent SQL script `docs/sql/initial_schema.sql` (51 tables, 112 indexes) |
| Apply migration to PostgreSQL | ✅ applied to local PostgreSQL 18 (database `core360`, dedicated `core360` role; connection string in .NET user-secrets) |
| End-to-end smoke test (API + PostgreSQL) | ✅ register, accounts/transfers/balances, budgets, overnight shift, interview hook, dashboard, sync idempotency + conflict, insights, search, Swagger, user isolation, account deletion – 0 warnings in server log |
| `flutter analyze` (Flutter 3.50.1 / Dart 3.14) | ✅ No issues |
| `flutter test` | ✅ 35/35 passed (domain maths incl. savings pace, local store, sync engine incl. conflicts, cross-module hooks, recurring tasks, notifications planner, insights, CSV/Excel/PDF exports, backup restore, starter import, recovery streak, home-widget summary, widgets) |
| `flutter build apk` (debug, release per-ABI + universal) and `flutter build appbundle` | ✅ built – min SDK 24 (Android 7.0), target 36, ABIs arm64-v8a / armeabi-v7a / x86_64. Release builds are signed with the debug key until a release keystore is created. Copies in `dist/` |
| Run app on emulator/device | ⬜ emulator needs the Android Emulator Hypervisor Driver (admin install); no USB device available |
| `docker build` / compose | ⬜ not run – Docker is not installed on this machine |
| GitHub Actions CI | 🟡 workflow written (`.github/workflows/ci.yml`), not yet executed (repository not pushed) |

## Phase status

### Phase 1 – Core foundation ✅ (device run pending)
- ✅ Flutter project (Riverpod 3, GoRouter 18, Drift 2.35, Dio, secure storage, local_auth, fl_chart, local notifications)
- ✅ ASP.NET Core Web API (modular monolith: Domain / Application / Infrastructure / Api), Swagger, health check, rate limiting, central exception handling, consistent envelope, structured JSON logging, API versioning (`/api/v1`)
- ✅ PostgreSQL (EF Core 9 + Npgsql) and encrypted SQLite (Drift + SQLite3MultipleCiphers) configuration
- ✅ Database architecture for all modules (45 synchronisable entities + identity/platform tables)
- ✅ Auth: register, login, lockout, JWT, refresh rotation with reuse detection, logout, change password, account deletion, data export, audit log
- ✅ Offline storage foundation: LocalStore + outbox + sync engine + conflict resolution UI
- ✅ Design system (tokens, light/dark themes, component library)
- ✅ Navigation (5-destination bottom bar, Quick Add, secondary navigation, auth/lock guards)
- ✅ User settings (profile, theme, app lock PIN/biometric/auto-lock, notification preferences, server URL, sync, sign-out)
- ✅ Unified dashboard (13 widgets, reorder/hide, quick actions, recommendations)

### Phase 2 – LifeOS MVP ✅ (🟡 device)
Tasks (subtasks, checklist, dependencies with cycle check, priorities, categories, tags, due dates, recurrence rule, reminders, list/Kanban/2-week calendar views, done/archived), daily planner (hour blocks, time blocking, free time), shifts (templates, overnight handling, bulk rota scheduling, overtime, leave, holidays, weekly hours, break reminders), calendar (month grid + agenda across tasks/shifts/events/interviews/renewals/leave/holidays), reminders (snooze), goals + milestones + linked tasks, notes & journal (Markdown text, categories, tags, favourites, mood, search).
- ✅ Recurring tasks: completing a repeating task creates the next occurrence (device for offline/sync clients, server hook for REST clients).
- ✅ Attachments on tasks and job applications (file picker → encrypted-app storage → upload after sync). Notes/transactions attachments: UI not yet added.
- 🟠 Rich text: Markdown is stored; rendering is plain text for now.

### Phase 3 – FinTrack MVP ✅ (🟡 device)
Accounts (cash, bank, credit card, wallet, investment, custom; opening balance; derived balances; archive), income/expense/transfer/adjustment with validation, expected payments, categories (20 defaults), recurring transactions with deterministic auto-posting, budgets (overall/category, monthly/recurring, alert threshold, history), savings goals + contributions, financial dashboard (income/expense/savings rate, month-over-month, category donut, 6-month cash flow, net worth), CSV export.

### Phase 4 – CareerOS MVP ✅ (🟡 device)
Job applications (all fields, 9 stages, Kanban/list, stage history), interviews (rounds, prep notes, questions, feedback, outcome; auto prep task + reminder + stage move, on device and server), skills (proficiency/target, gap analysis, categories), learning roadmaps (topics, sub-topics, hours, deadlines, assessments, study sessions, progress), projects (features/tasks/bugs, milestones, releases, notes, URLs), work journal (+ monthly/quarterly/annual achievement summaries), employment & salary history (linked to FinTrack once, without duplicates), certifications, companies.

### Phase 5 – Advanced features 🟠
- ✅ Habits (streaks, consistency, weekly chart, reminders) & health tracking (sleep, water, weight, workouts, meals, steps, mood)
- ✅ Investments (manual valuations, returns), loans & EMI (EMI calculator, principal/interest split, outstanding, history, reminders), subscriptions (monthly/annual commitment, renewal reminders)
- ✅ Certifications with renewal reminders; global offline search with filters, categorised results and history; reports (day/week/month/quarter/year review)
- ✅ Resume & document management: categories, version history (new version → chain), upload/download API with per-user blob store, size/type limits, hash; device storage + share/open
- ✅ Exports: CSV, Excel (review + transactions + budgets), PDF review, JSON (server export and device backup), all shareable

### Recovery, Focus Shield, widgets, starter import (2026-11-24) 🟡 device
- ✅ Recovery screen (streak, check-in, SOS, journal, checklist) – tested logic; UI not yet seen on a device
- 🟡 Focus Shield VpnService DNS filter – compiles into the APK; needs on-device verification (blocking, Always-on, revoke notification)
- 🟡 Home-screen widgets (Today, Clean streak) – summary logic tested; rendering needs a device
- ✅ Starter-file import (template bundled; shared from Settings) + ChatGPT prompt (`docs/templates/CHATGPT_STARTER_PROMPT.md`)

### Phase 6 – Sync & integrations 🟠
- ✅ Cross-device sync, record versioning, soft-delete sync, duplicate prevention, conflict detection & user resolution, retries with backoff, status indicator
- 🟡 Background sync: foreground triggers + WorkManager periodic task (15 min, network required) – needs on-device verification
- ✅ Backups: `deploy/backup.sh` (database + uploaded files, retention, integrity check), server JSON export, device JSON backup and restore (adds missing records, never overwrites)
- ⬜ GitHub, Google/Outlook calendar, Gmail, Drive integrations (extension points only)

### Phase 7 – Personal Intelligence Engine 🟠
- ✅ Deterministic, explainable rules on server and device: budget alerts with contributing categories, salary allocation, subscription impact, certification expiry, interview prep with shift-free days, project deadlines, learning delays, shift-change routine, goal deadlines, overdue tasks, salary-goal path; approve-to-apply actions; dismissals
- ✅ Weekly/monthly personal review (achievements, pending responsibilities, areas needing attention)
- ⬜ Optional AI assistant

### Phase 8 – Production readiness 🟠
- ✅ Security controls documented in SECURITY.md; Docker/compose/env templates; Android release signing config (key.properties), minify/shrink
- ⬜ Run CI, security audit, performance profiling, accessibility audit on device, Android release build, backup/restore drill
- ⬜ Firebase Cloud Messaging (needs your Firebase project)

### DevDesk – phases 2–5 (2026-11-25) ✅ (🟡 device; GitHub waiting for a client id)
Releases & changelog drafts, deployments, time tracking, analytics, API workspace, database documentation, infrastructure, monitoring, freelance billing, budgets & profitability, career links, DevDesk insight rules, security review, performance, offline sync and accessibility checks. Details and open items in `PROGRESS_DEVDESK.md`.

### DevDesk – phase 1 foundation (2026-11-25) ✅ (🟡 device)
Navigation (Dev tab), DevDesk dashboard, project workspace on the existing projects, development workflow on tasks, bug tracker, snippet library, knowledge base on notes, secret masking. Phases 2–5 (GitHub, releases/deployments, time tracking, analytics, API/database workspaces, infrastructure, monitoring, freelance, intelligence rules, security review) are planned in `PROGRESS_DEVDESK.md`.

### Planning concepts – Batch A (2026-11-25) ✅ (🟡 device)
- ✅ A1 Sleep debt + rule-based energy forecast (dashboard card, `/forecast`, opt-in pre-shift notification, `GET /dashboard/energy-forecast`)
- ✅ A2 Weekly capacity planner with commitments, overcommit warning, actuals, weekly review (`GET /dashboard/capacity`)
- ✅ A3 Revision engine: SM-2 decks, review session, exam mode (syllabus, coverage, accuracy, mocks, pace), interview decks, planner due reviews, JSON import (`GET /revision/due`, `/revision/exams/{id}/progress`)
- ✅ A4 Safe-to-spend (dashboard card, screen, widget line) + recharge prediction (`GET /finance/safe-to-spend`)
- ⬜ Batch B (B1–B8) – see `PROGRESS_CONCEPTS.md`

### Shift-worker features (2026-11-25) ✅ (🟡 device)
- ✅ Shift-anchored routines (templates, items, regeneration on shift create/edit/bulk/cancel/delete, edited blocks preserved, off-day routine, recovery warnings on planner/routines/dashboard, `GET /dashboard/recovery`)
- ✅ Energy check-ins (screen, widget deep link, opt-in prompts at shift start/mid/end), sleep log with pre-fill, weight goal card (`WeightTrend` on both sides)
- ✅ Close-out screen, routine logs, adherence (dashboard, reviews, `GET /dashboard/adherence`), opt-in close-out reminder, widget "Close out today"
- 🟡 Passive Signals (Kotlin processor unit-tested; UsageStats, step sensor, geofence and native WorkManager job compile into the APK but are unverified on a phone)
- 🟡 Payment capture (parser/dedupe unit-tested; NotificationListenerService and Add/Ignore actions unverified on a phone)
- ✅ 10 explainable insights on device and server with approve-to-apply actions
- ✅ Dashboard cards + widget lines (hidden until each feature has data)

#### Shift-worker features: device checks
1. Usage access: enable Screen & app usage, use the phone across midnight, reopen the app next morning → Settings → Passive signals → View signal data shows a phone-free stretch and a sleep estimate; the sleep log pre-fills it. On Android 7–8.1 days are marked approximate.
2. WorkManager: `adb shell dumpsys jobscheduler | grep core360` shows the periodic `core360.signals` job only while a periodic signal is on.
3. Notification access: send a UPI payment → one draft (even if the bank, UPI app and merchant all notify); Add/Ignore on the notification is applied the next time the app opens.
4. Geofence: set the workplace, allow "all the time" location, arrive/leave → close-out shows arrival/departure and overtime.
5. Steps: with physical-activity permission, steps appear per day after a job run.
6. Widgets: Today widget shows Close out / Energy buttons and, when in use, the phone-free and drafts lines.
7. Energy/close-out notifications: enable the opt-in categories; tapping a prompt opens the check-in / close-out screen (also from a cold start).

## Known issues / remaining work (prioritised)
-2. Home fitness: verify the player on a phone (voice, beeps, vibration, screen-on, countdown notification, lock/background/kill-and-reopen), and consider a foreground service if background cues arrive too late on the device.
-1. Invest360: next items in `PROGRESS_INVEST360.md` (phase 2 imports, Groww read-only once API access is provided, alerts).
0. Shift-worker features: run the device checks above; commute time is not derived (a single workplace geofence cannot tell when you leave home) – consider a home geofence or manual commute field.
1. Verify on a device: install the emulator hypervisor driver (admin) or sideload `dist/Core360-0.3.0-universal.apk` – check Focus Shield blocking, Always-on VPN, widgets; create the release keystore.
2. Verify document upload, sharing and WorkManager on a device.
3. FCM push (needs a Firebase project).
4. Email provider for verification and password recovery.
5. Integrations (GitHub first), optional AI assistant.
6. Attachments on notes and transaction receipts (reuse `AttachmentsSection`).
