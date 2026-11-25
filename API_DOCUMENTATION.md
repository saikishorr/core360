# Core360 – API Documentation (v1)

Base path `/api/v1`. Interactive OpenAPI/Swagger UI at `/swagger` when `Swagger__Enabled=true` (default in Development). Health check: `GET /health`.

## Conventions

* **Auth:** `Authorization: Bearer <accessToken>` (JWT, 15 min). Refresh tokens rotate on every use (30 days).
* **Envelope:** every response is
  ```json
  { "success": true, "data": { … }, "error": null, "meta": { … } }
  { "success": false, "data": null, "error": { "code": "validation_failed", "message": "…", "details": { "amountMinor": ["Amount must be greater than zero."] }, "current": null }, "meta": { "traceId": "…" } }
  ```
  Error codes: `validation_failed` (400), `bad_request` (400), `unauthorized` (401), `forbidden` (403), `not_found` (404), `conflict` (409, `current` = server copy), `feature_disabled` (501), `server_error` (500). Rate limiting returns 429.
* **JSON:** camelCase properties, camelCase enum strings (`"transactionType": "expense"`), timestamps ISO-8601 UTC (`2026-03-10T16:30:00.000Z`), dates `yyyy-MM-dd`, times `HH:mm:ss`.
* **Money:** integers in minor units (`125050` = ₹1,250.50).
* **Rate limits (per minute):** auth endpoints 10/IP, heavy endpoints (search, export, insights) 30/user, global 600/user. Configurable under `RateLimits`.

## Authentication – `/api/v1/auth`

| Method | Path | Body | Notes |
|---|---|---|---|
| POST | `/register` | `{ email, password, displayName, timeZone?, deviceName?, seedDefaults? }` | Password ≥ 8 chars with letters and digits. Seeds 20 categories + Cash account unless `seedDefaults=false` (used when a local-only profile is being uploaded). Returns `AuthResponse`. |
| POST | `/login` | `{ email, password, deviceName? }` | Generic error on failure; 5 failures → 15 min lockout. |
| POST | `/refresh` | `{ refreshToken }` | Rotates. Re-using a rotated token revokes the whole token family. |
| POST | `/logout` 🔒 | `{ refreshToken }` | Revokes the token family. |
| POST | `/change-password` 🔒 | `{ currentPassword, newPassword }` | Revokes all refresh tokens. |
| GET | `/me` 🔒 | – | Current user. |
| POST | `/forgot-password` | – | Returns 501 until an email provider is configured. |

`AuthResponse = { accessToken, accessTokenExpiresAtUtc, refreshToken, refreshTokenExpiresAtUtc, user: { id, email, displayName, timeZone, currency, emailVerified, createdAtUtc } }`

## Account – `/api/v1/account` 🔒

| Method | Path | Notes |
|---|---|---|
| PUT | `/profile` | `{ displayName?, timeZone? (IANA), currency? ("INR") }` |
| GET / PUT | `/preferences` | `{ theme, dashboardLayoutJson, notificationSettingsJson, quietHoursStart, quietHoursEnd, weekStartsOn, intelligenceEnabled, version }` – PUT requires the current `version` (409 otherwise). |
| GET | `/export` | Streams `core360-export-YYYYMMDD.json` with every record you own. |
| POST | `/delete` | `{ password }` – permanently deletes the account and all data. |

## Generic resources 🔒

`GET /api/v1/resources` (public) lists every resource with its entity type, module and searchable fields.

| Method | Path | Notes |
|---|---|---|
| GET | `/{resource}?page=1&pageSize=50&q=&updatedSince=&includeDeleted=false&sortBy=&desc=true` | Paged list; `meta = { page, pageSize, totalCount, totalPages }`; max page size 200. |
| GET | `/{resource}/{id}` | 404 for missing, deleted or other users' records. |
| POST | `/{resource}` | Create. Optional client `id` (GUID). Optional `Idempotency-Key` header. 201. |
| PUT | `/{resource}/{id}` | Full update; body must include the current `version`. 409 + server copy on mismatch. |
| DELETE | `/{resource}/{id}?version=` | Soft delete. |

| Module | Resources |
|---|---|
| LifeOS | `tasks`, `task-checklist-items`, `task-dependencies`, `events`, `reminders`, `shift-templates`, `shifts`, `routine-templates`, `routine-items`, `routine-logs`, `close-outs`, `leaves`, `holidays`, `habits`, `habit-logs`, `health-records`, `energy-check-ins`, `goals`, `goal-milestones`, `notes` |
| FinTrack | `accounts`, `categories`, `transactions`, `recurring-transactions`, `budgets`, `savings-goals`, `savings-contributions`, `investments`, `loans`, `loan-payments`, `subscriptions`, `transaction-drafts` |
| CareerOS | `companies`, `job-applications`, `application-stage-changes`, `interviews`, `skills`, `skill-logs`, `roadmaps`, `roadmap-topics`, `study-sessions`, `projects`, `project-milestones`, `project-releases`, `work-journal`, `employments`, `salary-records`, `certifications` |
| Platform | `documents`, `notifications`, `insights` (server-generated: clients may only change `status`), `signal-days` |

Field names match the entities in `backend/src/Core360.Domain` (camelCase). Example – record an expense:

```http
POST /api/v1/transactions
{ "transactionType": "expense", "amountMinor": 45075, "accountId": "…", "categoryId": "…", "occurredAtUtc": "2026-03-10T07:15:00Z", "merchant": "Cafe", "paymentMethod": "upi" }
```

Validation highlights: transfers need a different `toAccountId` in the same currency and no category; income/expense categories must match the kind; amounts > 0 (adjustments ≠ 0); a `sourceType/sourceId` pair can back only one live transaction; every referenced id must be one of **your** live records; shifts ≤ 24 h with end after start; task dependencies cannot form cycles; RRULE subset `FREQ, INTERVAL, BYDAY, BYMONTHDAY, COUNT, UNTIL`.

Server-side automation for REST clients: creating an interview creates a preparation task + reminder and moves the application to *Interview scheduled*; every application stage change is recorded in `application-stage-changes`; creating, moving, cancelling or **deleting** a shift regenerates that day's routine blocks (see below).

### Shift-worker resources (v0.3)

| Resource | Key fields | Rules |
|---|---|---|
| `routine-templates` | `name`, `appliesTo` (`shiftDay`/`offDay`), `shiftTemplateId?`, `isActive`, `minSleepMinutes` (60–960, default 420), `recoveryBufferMinutes` (0–480, default 120) | Off-day templates cannot be tied to a shift template. A shift-day template without `shiftTemplateId` is the default for every shift. |
| `routine-items` | `routineTemplateId`, `title`, `kind` (`sleep`/`meal`/`study`/`workout`/`custom`), `anchor` (`shiftStart`/`shiftEnd`/`dayStart`), `offsetMinutes` (±1440), `durationMinutes` (5–960), `reminderMinutesBefore?` | Off-day items use `dayStart` (offset = minutes after local midnight); shift-day items use the shift start/end. |
| `events` (generated blocks) | `routineItemId`, `routineShiftId`, `routineDate`, `routineKind`, `isUserEdited` | Ids are UUIDv5 of `core360:routine:{shiftId}:{itemId}` (off days: `core360:routine:{yyyy-MM-dd}:{itemId}`). A REST edit of start/end/title/reminder sets `isUserEdited`; edited blocks are never regenerated. |
| `routine-logs` | `date` (routine date), `calendarEventId`, `kind`, `title`, `status` (`done`/`partial`/`skipped`), `plannedMinutes`, `actualMinutes?` | Skipped items have no actual time. |
| `close-outs` | `date`, `workShiftId?`, `completedAtUtc`, `expensesLogged`, `draftsConfirmed` | One per day. Only created when the user finishes a close-out. |
| `energy-check-ins` | `atUtc`, `level` (1–5), `context` (`manual`/`shiftStart`/`midShift`/`shiftEnd`/`closeOut`), `workShiftId?`, `note?` | Not in the future. |
| `health-records` (additions) | `source` (`manual`/`routine`/`phoneSignals`/`paymentNotification`), `interruptions?` (sleep only) | |
| `goals` (additions) | `targetMetric` (`weight`), `targetValue` (kg) | A weight target needs a positive value. |
| `signal-days` | `date` (unique), `isApproximate`, `screenOnMinutes`, `unlockCount`, `longestFree{Start,End}Utc`, `longestFreeMinutes`, `firstUnlockAfterFreeUtc`, `sleepEstimate{Start,End}Utc`, `wakeUnlockUtc`, `lateNightScreenMinutes`, `distractionMinutes`, `studyAppMinutes`, `distractionDuringStudyMinutes`, `studyAppDuringStudyMinutes`, `doomscrollSessions`, `steps`, `longestStillOnShiftMinutes`, `workplace{Arrival,Departure}Utc`, `notificationsByHour` (24 comma-separated counts) | Daily aggregates only; plausibility ranges validated. Sent only when the user enables "Sync signal data". |
| `transaction-drafts` | `status` (`pending`/`confirmed`/`dismissed`), `direction` (`debit`/`credit`), `kind` (`payment`/`foodDelivery`/`income`/`refund`), `amountMinor`, `merchant?`, `occurredAtUtc`, `sourceApp?`, `dedupeKey` (unique), `transactionId?` | Never counted in balances or reports. Confirming = create a transaction with `sourceType: "TransactionDraft"`, `sourceId: <draftId>` (unique → posted once) and set `status: confirmed` + `transactionId`. Confirmed/dismissed drafts cannot be reopened. |

### Planning, revision and safe-to-spend resources (v0.4)

| Resource | Key fields | Rules |
|---|---|---|
| `planning-profiles` | `sleepTargetMinutes` (180–960, default 480), `commuteMinutes?` (0–600), `paydayDayOfMonth?` (1–31) | One live profile per user. |
| `commitments` | `name`, `kind` (`examPrep`/`jobPrep`/`fitness`/`project`/`learning`/`other`), `weeklyMinutes` (0–10080), `isActive`, `goalId?`, `roadmapId?`, `skillId?`, `projectId?`, `sortOrder` | Linked roadmap/skill/project must be your own live record. `study-sessions`, `routine-items` and `tasks` gain `commitmentId?`. |
| `exams` | `name`, `examDate`, `status` (`preparing`/`completed`/`dropped`), `roadmapId?`, `maxScore?`, `targetScore?` | Target ≤ max. |
| `syllabus-topics` | `examId`, `parentTopicId?`, `title`, `marksWeight` (0–10000), `status` (`notStarted`/`inProgress`/`covered`/`revised`), `coveredOn?`, `sortOrder` | Parent must be a topic of the same exam; no cycles. |
| `mock-tests` | `examId`, `takenOn`, `score`, `maxScore`, `durationMinutes?`, `weakTopics?` | 0 ≤ score ≤ max. |
| `review-decks` | `name`, `kind` (`general`/`exam`/`interview`), `examId?`, `skillId?`, `roadmapId?`, `jobApplicationId?`, `isArchived` | |
| `review-cards` | `deckId`, `question`, `answer?`, `topic?`, `tags?`, `syllabusTopicId?`, `source` (`manual`/`previousYear`/`import`), `year?`, `repetitions`, `intervalDays`, `easePermille` (1300–5000, default 2500), `lapses`, `dueDate`, `lastReviewedOn?`, `isSuspended` | The topic must belong to the deck's exam. |
| `card-reviews` | `cardId`, `deckId?`, `syllabusTopicId?`, `reviewedAtUtc`, `grade` (0–5), `durationSeconds?` | A REST create reschedules the card (SM-2) and copies deck/topic. Sync pushes do not (the device reschedules and pushes the card). |
| `subscriptions` (additions) | `kind` (`subscription`/`recharge`/`bill`), `validityDays?` (1–3650), `lastPaidOn?` | With validity + last recharge, `nextRenewalDate` is set to last recharge + validity. |

### DevDesk resources (v0.5)

| Resource | Key fields | Rules |
|---|---|---|
| `projects` (additions) | `projectType` (`other`/`website`/`mobileApp`/`api`/`saas`/`desktop`/`openSource`/`freelance`/`library`), `category?`, `priority`, `currentVersion?`, `colorHex?`, `logoDocumentId?`, `goalId?` | Name required; colour `#RRGGBB`; repository/live URLs http(s); target ≥ start. |
| `project-releases` (additions) | `title?`, `status` (`planned`/`inProgress`/`released`/`cancelled`, default `released`), `releaseType?` (`major`/`minor`/`patch`/`preRelease`/`hotfix`), `changelog?`, `breakingChanges?`, `knownIssues?` (one per line), `gitHubReleaseUrl?`, `publishedAtUtc` | With a type the version must be SemVer; one live release per version and project; `publishedAtUtc` is stamped when released and cleared otherwise. |
| `deployments` | `projectId`, `releaseId?`, `environmentId?`, `environmentKind` (`development`/`testing`/`staging`/`production`), `versionName`, `branch?`, `commitRef?` (≤ 100), `status` (`planned`/`inProgress`/`succeeded`/`failed`/`rolledBack`/`cancelled`), `scheduledAtUtc?`, `deployedAtUtc?`, `finishedAtUtc?`, `releaseNotes?`, `preDeployChecklist?`, `migrationChecklist?`, `postDeployChecklist?` (Markdown task lists), `rollbackInstructions?`, `notes?` | Environment/release must belong to the project; the environment's kind wins. Planned clears both times, in progress sets the start, finished states set start and finish (finish ≥ start). Tracking only. |
| `dev-time-entries` | `projectId`, `taskItemId?`, `description?`, `state` (`running`/`paused`/`stopped`), `startedAtUtc`, `lastResumedAtUtc?` (running only), `stoppedAtUtc?`, `accumulatedSeconds` (0 – 7 days), `isManual`, `isBillable` | At most one running or paused entry per user; running needs a resume time ≥ start; stopped needs an end ≥ start and a duration ≤ end − start; no start in the future; the task must belong to the project. |
| `api-collections` | `name`, `description?`, `projectId?`, `authType` (`none`/`bearer`/`basic`/`apiKey`), `authKeyName?`, `authValue?`, `sortOrder` | `authValue` must be a `{{variable}}` reference – literal credentials are rejected. |
| `api-environments` | `collectionId`, `name`, `kind`, `variables?` (`name=value` lines), `secretNames?` | A secret variable may not have a stored value (values live in the device keystore). |
| `api-requests` | `collectionId`, `name`, `method` (normalised upper case; GET/POST/PUT/PATCH/DELETE/HEAD/OPTIONS), `endpoint` (http(s) or `{{variable}}`), `headers?`, `queryParams?`, `body?`, `bodyType` (`none`/`json`/`text`/`form`), `authType?` (null = collection), `authKeyName?`, `authValue?`, `folder?`, `notes?`, `sortOrder` | The server never sends these requests. Run history is device-only and not part of the API. |
| `databases` | `name`, `projectId?`, `engine` (`postgreSql`/`mySql`/`mariaDb`/`sqlServer`/`sqlite`/`oracle`/`mongoDb`/`redis`/`other`), `engineVersion?`, `environmentKind`, `host?`, `description?`, `notes?` | `host` may not contain `user:pass@` or `password=`. |
| `db-tables` | `databaseId`, `schemaName?`, `name`, `description?`, `sortOrder` | Cannot move to another database. |
| `db-columns` | `tableId`, `name`, `dataType`, `isNullable`, `isPrimaryKey`, `isUnique`, `defaultValue?`, `referencesTableId?`, `referencesColumn?`, `description?`, `sortOrder` | Primary keys are not nullable; a reference must point to a table of the same database. |
| `saved-queries` | `title`, `databaseId?`, `projectId?`, `kind` (`query`/`view`/`procedure`/`function`/`trigger`/`migration`/`script`), `sql`, `description?`, `tags?`, `isFavorite` | Stored text only – never executed. |
| `db-change-records` | `databaseId`, `kind` (`migration`/`backup`/`restore`), `name`, `status` (`planned`/`succeeded`/`failed`), `occurredAtUtc`, `location?`, `sizeBytes?`, `notes?` | No credentials in `location`. |
| `infra-assets` | `kind` (`domain`/`subdomain`/`hosting`/`server`/`databaseServer`/`sslCertificate`/`service`), `name`, `projectId?`, `parentAssetId?`, `provider?`, `plan?`, `region?`, `ipAddress?`, `endpoint?`, `environmentKind?`, `status` (`active`/`expired`/`cancelled`), `renewalDate?`, `autoRenew`, `reminderDaysBefore` (0–365, default 30), `costMinor?`, `currency`, `cycle?` (`monthly`/`quarterly`/`yearly`/`twoYears`/`threeYears`/`oneTime`), `subscriptionId?`, `notes?` | No passwords (`password=`, `user:pass@`) or private keys; a subdomain's parent must be a domain. |
| `dns-records` | `domainAssetId`, `type` (`a`/`aaaa`/`cname`/`mx`/`txt`/`ns`/`srv`/`caa`), `name`, `value`, `ttl?`, `priority?`, `notes?` | Belongs to a domain or subdomain. |
| `backup-schedules` | `name`, `assetId?`, `databaseId?`, `frequency` (`daily`/`weekly`/`monthly`), `retentionDays?` (1–3650), `location?`, `lastSucceededOn?`, `isActive`, `notes?` | No credentials in `location`. |
| `monitors` | `name`, `projectId?`, `infraAssetId?`, `targetUrl` (public http(s), no credentials), `method` (`GET`/`HEAD`), `expectedStatus?`, `intervalMinutes` (5–1440), `failureThreshold` (1–10), `timeoutSeconds` (2–60), `isEnabled`, `notes?` | Max 25 enabled per user; private/local addresses are refused. |
| `monitor-results` (read-only) | `endpointId`, `checkedAtUtc`, `isUp`, `statusCode?`, `durationMs`, `error?`, `sslExpiresAtUtc?`, `consecutiveFailures`, `isManual` | Written by the server only (sync pull / GET); kept 7 days. |
| `monitor-incidents` (read-only) | `endpointId`, `startedAtUtc`, `resolvedAtUtc?`, `reason?`, `failedChecks` | Opened at the failure threshold, resolved at the first success. |
| `clients` | `name`, `companyName?`, `email?`, `phone?`, `address?`, `taxId?`, `currency`, `paymentTermsDays` (0–365, default 15), `maintenanceTerms?`, `isActive`, `notes?` | `projects` and `infra-assets` gain `clientId?`. |
| `quotations` | `clientId`, `projectId?`, `number` (unique), `title?`, `issuedOn`, `validUntil?`, `status` (`draft`/`sent`/`accepted`/`rejected`), `currency`, `terms?` | |
| `invoices` | `clientId`, `projectId?`, `quotationId?`, `number` (unique), `issuedOn`, `dueOn` (≥ issued), `status` (`draft`/`sent`/`cancelled`), `currency`, `notes?` | Paid / partly paid / overdue are derived. An invoice with payments cannot be cancelled. |
| `billing-lines` | exactly one of `quotationId` / `invoiceId`, `description`, `quantityMilli` (quantity × 1000, > 0), `unitPriceMinor` (negative = discount), `taxRateBps` (0–10000), `sortOrder` | Line amount = quantity × rate rounded half up; tax per line rounded half up. |
| `payment-milestones` | `clientId`, `projectId?`, `title`, `amountMinor` (> 0), `dueOn?`, `status` (`pending`/`invoiced`/`paid`), `invoiceId?` | |
| `invoice-payments` | `invoiceId`, `amountMinor` (> 0, ≤ still due), `receivedOn`, `accountId`, `method?`, `reference?` | A REST create adds one income transaction (id = UUIDv5 of `core360:invoice-payment-tx:{paymentId}`, `sourceType` `InvoicePayment`); a delete removes it. Sync clients create the same transaction themselves. |
| `project-environments` | `projectId`, `name`, `kind` (`development`/`testing`/`staging`/`production`), `url?`, `branch?`, `notes?`, `sortOrder` | URL http(s). Never store credentials here. |
| `tasks` (additions) | `kind` adds `epic`/`userStory`/`improvement`/`techDebt`; `devStage?` (`backlog`/`planned`/`inProgress`/`codeReview`/`testing`/`completed`), `acceptanceCriteria?`, `actualMinutes?`, `releaseId?` | A new or changed stage sets the status (backlog/planned → todo, in progress/code review/testing → inProgress, completed → done); a changed status moves the stage; blocked/archived keep their status. Release must belong to the task's project. |
| `dev-issues` | `projectId`, `title`, `description?`, `severity` (`low`/`medium`/`high`/`critical`), `priority`, `status` (`open`/`investigating`/`inProgress`/`resolved`/`verified`/`reopened`/`closed`), `environmentId?`, `environmentText?`, `affectedVersion?`, `fixedVersion?`, `fixedInReleaseId?`, `stepsToReproduce?`, `expectedBehavior?`, `actualBehavior?`, `errorLog?`, `rootCause?`, `resolution?`, `relatedRefs?`, `tags?`, `taskItemId?`, `reportedAtUtc`, `resolvedAtUtc?`, `closedAtUtc?` | `reportedAtUtc` defaults to now; resolved/verified/closed stamp `resolvedAtUtc` (and `closedAtUtc` for closed); open states clear both. Environment and release must belong to the same project. |
| `snippets` | `title`, `description?`, `language` (lower-case key, e.g. `csharp`), `category?`, `tags?`, `isFavorite`, `usageExample?`, `projectId?` | |
| `snippet-files` | `snippetId`, `fileName`, `language?`, `content`, `sortOrder` | A file cannot move to another snippet. A REST update that changes `content` adds a `snippet-revisions` row with the previous content (sync pushes do not – the device records it). |
| `snippet-revisions` | `snippetId`, `snippetFileId`, `fileName`, `content`, `capturedAtUtc` | Written by the device or the hook. |
| `notes` (additions) | `kind` adds `knowledge`; `knowledgeType?` (`concept`/`troubleshooting`/`errorSolution`/`sqlQuery`/`command`/`installation`/`serverConfig`/`apiDoc`/`architectureDecision`/`bestPractice`/`resource`), `projectId?`, `sourceUrl?` | |

## Document files – `/api/v1/documents/{id}/content` 🔒

| Method | Notes |
|---|---|
| PUT | `multipart/form-data` with field `file`. The document record must exist (create it via `POST /api/v1/documents` or sync). Max 25 MB; allowed types: PDF, JPEG/PNG/WEBP/HEIC, TXT/CSV, DOC/DOCX, XLS/XLSX, PPTX, ZIP. Sets `storageKey`, `sha256`, `sizeBytes`, `contentType`, bumps `version`. Replacing deletes the old blob. |
| GET | Streams the file (`Content-Disposition: attachment`, `X-Content-Type-Options: nosniff`). 404 if none uploaded or not yours. |

`storageKey`, `sha256` and `sizeBytes` are server-managed: values sent by clients through the generic endpoints or sync are ignored. Versions: create a new document with `previousVersionId` pointing at the older one.

## Sync – `/api/v1/sync` 🔒

**Push** `POST /push` (≤ 500 mutations, 5 MB):
```json
{ "deviceId": "android-1", "mutations": [
  { "mutationId": "uuid", "entityType": "TaskItem", "entityId": "uuid", "operation": "upsert", "baseVersion": null, "payload": { "title": "Offline task" } },
  { "mutationId": "uuid", "entityType": "Transaction", "entityId": "uuid", "operation": "delete", "baseVersion": 3, "payload": null } ] }
```
Response: `{ results: [{ mutationId, entityType, entityId, status: "applied|duplicate|conflict|rejected", version, serverRecord, message, errors }], cursor }`. Mutations are applied in order, each atomically. Retrying the same `mutationId` returns `duplicate`. Sync pushes skip server-side automation hooks because the client performs them locally.

**Pull** `GET /pull?cursor=0&limit=500` (≤ 1000): `{ changes: [{ entityType, entityId, version, isDeleted, record }], nextCursor, hasMore }` – latest state per record, parents first.

## Read models 🔒

| Method | Path | Returns |
|---|---|---|
| GET | `/dashboard` | Greeting, tasks (due/completed/overdue/priorities), upcoming events, current/next shift + weekly hours, month finance summary, net worth, savings goals, career pipeline, habits. |
| GET | `/dashboard/adherence?from=&to=` | Plan adherence for a date range (default last 7 days, max 1 year): `plannedItems`, `completedPercent` (done = 1, partly = ½), `done`, `partial`, `skipped`, `studyPlannedMinutes`, `studyActualMinutes`, `mealsPlanned`, `mealsCompleted`, `days`, `daysWithSpending`, `closeOutStreak`, `spendingStreak`. |
| GET | `/dashboard/recovery?days=7` | Upcoming short recovery windows: `previousShiftId`, `nextShiftId`, `previousEndUtc`, `nextStartUtc`, `gapMinutes`, `sleepOpportunityMinutes`, `minSleepMinutes` (needs a routine template). |
| GET | `/dashboard/energy-forecast?hours=48` | `sleepDebt` (`targetMinutes`, `debtMinutes`, `loggedDays`, `sleptMinutes`, `windowDays`) and `shifts[]` (`shiftId`, `startUtc`, `endUtc`, `level` `low`/`medium`/`high`, `score`, `reasons[]` of `{key, points, text}` – keys `lastSleep`, `sleepDebt`, `awake`, `recovery`, `history`) for scheduled shifts in the next 1–168 h. |
| GET | `/dashboard/capacity?weekStart=` | Monday-based week containing the date (default this week): `capacity` (`totalMinutes`, `shiftMinutes`, `shiftDays`, `sleepMinutes`, `mealMinutes`, `commuteMinutes`, `freeMinutes`, `allocatedMinutes`, `status` `ok`/`tight`/`overcommitted`) and `commitments[]` (`allocatedMinutes`, `actualMinutes`, `studyMinutes`, `routineMinutes`, `taskMinutes`). |
| GET | `/revision/due` | `today`, `dueCount`, `estimatedMinutes` (≈ 20 s per card), `decks[]` (`deckId`, `name`, `kind`, `due`, `total`) – archived decks and suspended cards excluded. |
| GET | `/revision/exams/{id}/progress` | `totalWeight`, `coveredWeight`, `coveragePercent`, `daysLeft`, `remainingWeight`, `requiredPerWeekTenths` (null on/after exam day), `actualPerWeekTenths` (last 14 days), `onTrack`, `subjects[]` / `topics[]` (weakest first) of `{topicId, title, reviews, correct, percent}`, `latestMockPercent`, `mockAveragePercent` (last 3), `mockCount`. 404 for unknown or other users' exams. |
| GET | `/devdesk/summary?projectId=` | `today`, `projects` {`total`, `active` (active + planning), `paused`, `completed`, `archived`, `ideas`}, `pendingTasks`, `overdueTasks`, `tasksByStage` (open tasks per stage), `bugs` {`total`, `open`, `criticalOpen`, `openBySeverity`, `resolvedInWindow` (30 days), `averageResolutionMinutes` (null = no resolved bugs), `reopened`}, `deadlines[]` {`kind` project/milestone/task, `id`, `title`, `projectId`, `date`} (overdue + 14 days, max 10), `upcomingReleases[]`, `recentReleases[]`, `recentNotes[]` (knowledge), `snippets`, `deployments` {`total`, `succeeded`, `failed`, `rolledBack`, `successRatePercent` (null = none finished), `scheduled`}, `recentDeployments[]`, `renewals[]` {`id`, `name`, `kind`, `renewalDate`, `daysLeft`, `state` (`dueSoon`/`overdue`), `autoRenew`} (active items within their reminder window or past the date), `backupsOverdue`, `scheduledDeployments[]` {`id`, `projectId`, `versionName`, `environmentKind`, `status`, `scheduledAtUtc`, `deployedAtUtc`}, `projectProgress[]` {`projectId`, `name`, `status`, `progressPercent` (null without tasks), `openTasks`, `openBugs`, `targetDate`}. 404 for a project that is not yours. |
| GET | `/devdesk/releases/{id}/changelog-draft` | `releaseId`, `versionName`, `markdown` (generated draft – nothing is saved), `tasks` (completed linked), `fixedBugs`, `knownIssues` (open bugs whose `affectedVersion` matches), `unreleasedCompleted[]` {`id`, `title`, `kind`, `completedAtUtc`} (project tasks done and in no release), `suggestedNextVersions` {`major`, `minor`, `patch`, `preRelease`, `hotfix`}. 404 for a release that is not yours. |
| GET | `/devdesk/time?from=&to=&projectId=` | Local dates (inclusive, default the last 7 days, at most a year). `summary` {`totalMinutes`, `entries`, `byDay` (local start date → minutes), `byProject`, `byTask`}, `active` (the running/paused entry or null), `activeElapsedSeconds`. Minutes are rounded down per entry; an entry counts on the day it started. |
| POST | `/devdesk/monitors/{id}/check-now` | Runs one real check now and returns the `MonitorResult` (400 if a manual check ran in the last minute; 404 for a monitor that is not yours). |
| GET | `/devdesk/freelance` | `outstandingMinor` (sent, partly paid and overdue invoices), `overdueMinor`, `receivedThisMonthMinor`, `pendingMilestonesMinor`, `invoices[]` {`id`, `number`, `clientId`, `clientName`, `dueOn`, `totalMinor`, `paidMinor`, `state`}. |
| GET | `/devdesk/projects/{id}/finance` | `finance` {`incomeMinor`, `expenseMinor`, `profitMinor`, `marginPermille` (null without income), `budgetMinor`, `budgetUsedPermille` (null without budget), `overBudget`}, `invoicedIncomeMinor`, `otherIncomeMinor`, `recurringInfraMonthlyMinor`, `transactions`. `projects` gain `budgetMinor?` and `showInPortfolio`; `transactions` gain `projectId?`. |
| GET | `/finance/safe-to-spend` | `configured` (false until a payday is set) and `result`: `cycleStart`, `nextPayday`, `daysLeft`, `incomeMinor`, `upcomingIncomeMinor`, `spentMinor`, `spentTodayMinor`, `committedMinor`, `availableMinor`, `dailyAllowanceMinor` (floor, may be negative), `safeTodayMinor`, `upcoming[]` of `{kind, name, date, amountMinor}`. |
| GET | `/finance/balances` | Derived balance per account. |
| GET | `/finance/summary?year=&month=` | Income, expense, savings, savings rate, breakdown by category, budget status (spent/remaining/used %/alert/exceeded). Month boundaries in the user's time zone. |
| GET | `/finance/cash-flow?months=6` | Monthly income/expense/net (1-36 months). |
| GET | `/finance/net-worth` | Accounts + investments + receivables − liabilities. |
| GET | `/search?q=&module=life&type=TaskItem&perType=5` | Grouped results across all entities (≥ 2 chars). |
| POST | `/insights/refresh` | Runs the rule engine; returns open insights (idempotent, dismissed insights are not recreated). Shift-worker rules: `life.energy_sleep`, `life.energy_shift_change`, `life.late_screen_energy`, `life.routine_drift`, `career.study_distraction`, `career.study_below_plan`, `life.weight_flat`, `finance.food_pace`, `life.interruption_peaks`, `finance.subscription_candidate`. Their `suggestedActionJson` is `{ "type": "create", "entityType": "Reminder", "record": { … } }` – apply it (e.g. `POST /api/v1/reminders`) only after the user approves. |
