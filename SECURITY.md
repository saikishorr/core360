# Core360 – Security

## DevDesk security review (Phase 5)
| Area | Finding / control | Evidence |
|---|---|---|
| User isolation | Every DevDesk foreign key (projects, environments, releases, tasks, bugs, snippets, time, deployments, API workspace, databases, infrastructure, monitors, clients, invoices, payments, accounts) goes through the writer's ownership check: a reference must be a live record of the same user. The only cross-user query is the monitoring worker, which then scopes every read/write by the monitor's own `UserId`. | `DevDeskSecurityTests.References_to_another_users_records_are_rejected` (8 record types) |
| Secrets in records | Literal auth tokens, stored secret variable values, `user:pass@` hosts and `password=` / private keys in infrastructure and database fields are rejected; API secret values live only in the device keystore; code, notes and logs are masked on screen. | `DevDeskSecurityTests.Exports_never_contain_secret_values`, `ApiWorkspaceTests`, `devdesk_test` (scanner) |
| Exports & backups | Server export and device backup contain records only, so keystore secrets are never exported; API run history is device-only and already masked; Postman export writes secret variables by name. | same tests, `api_workspace_test` |
| Outbound requests | Monitoring: public http(s) only, connect-time address check, no redirects, GET/HEAD, limits; the API workspace sends only from the device on an explicit tap with confirmation for non-GET/production. | `MonitorTests`, `ProbeLiveTests`, `api_workspace_test` |
| Abuse limits | Manual monitor checks: one a minute per monitor and the *heavy* rate-limit policy; 25 enabled monitors per user; 5-minute minimum interval. | `MonitoringTests` |
| Logging | No HTTP body logging is configured; the monitoring worker logs counts and exception types only (never URLs, headers or responses). | code review (`MonitorWorker`) |
| Code execution | Snippets, saved SQL and API responses are stored/displayed as text only; Markdown links are copied, not opened; nothing is evaluated. | code review |

## Monitoring (DevDesk)
- The server makes outbound requests only to public http(s) URLs: private, loopback, link-local (incl. cloud metadata 169.254.169.254), CGNAT, multicast and IPv6 local ranges are refused when a monitor is saved and again at connect time (resolved addresses are checked, preventing DNS rebinding). Redirects are not followed, URLs with credentials are refused, only GET/HEAD are allowed, intervals are at least 5 minutes, at most 25 monitors per user and one manual check per minute.
- Worker logs contain only counts and error types – never URLs or responses.

## API workspace (DevDesk)
- Secret variable values (tokens, API keys, passwords) are stored only in the device keystore (`flutter_secure_storage`), never in records, sync, backups or exports; the server rejects stored secret values and literal auth values.
- Requests are sent only from the device on an explicit tap; non-GET methods and production environments require confirmation. Run history is device-only and masks secret values, auth headers and cookies.
- Postman import drops values of secret-looking variables; export writes secret variables by name only.

## Reporting
This is a personal project. Report vulnerabilities privately to the repository owner; do not open public issues containing exploit details.

## Controls in place

| Area | Implementation |
|---|---|
| Password storage | ASP.NET Core Identity `PasswordHasher` (PBKDF2-HMAC-SHA512, 100k iterations, per-user salt); automatic rehash when parameters change. |
| Password policy | ≥ 8 characters, letters and digits, ≤ 128. |
| Brute force | 5 failed logins → 15 min lockout; per-IP rate limit 10/min on auth endpoints; uniform "Invalid email or password" message and dummy hashing for unknown emails. |
| Tokens | JWT access tokens (HS256, 15 min, issuer/audience/lifetime validated, 30 s skew). Opaque 384-bit refresh tokens, **stored only as SHA-256 hashes**, rotated on every use; reuse of a rotated token revokes the whole family; logout revokes the family. Every request also checks the account and its security stamp, so a password change or account deletion ends all sessions immediately; the device that changed the password receives new tokens. |
| Secrets | No secrets in source. `Jwt:SigningKey` (≥ 32 bytes) and the connection string come from environment variables / user secrets; the API refuses to start without a valid key or with the example value. Templates: `deploy/.env.example`, `mobile/android/key.properties.example`. |
| Transport | HTTPS redirection + HSTS outside Development; the app rejects non-HTTPS server URLs except localhost/LAN dev hosts; Android `usesCleartextTraffic=false`. Run the API behind a TLS-terminating proxy (`X-Forwarded-*` is honoured only from loopback and private networks; add others with `ForwardedHeaders:KnownNetworks`). Every response carries `nosniff`, `no-store`, frame-denial, referrer and CSP headers. |
| Authorization & isolation | All endpoints except register/login/refresh/resources/health require auth. EF global query filter `UserId == currentUser` on every user-owned table; writes re-check ownership ignoring filters (ids belonging to another user are rejected); every foreign key must reference the caller's own live record. Covered by integration tests. |
| Input validation | Server-side validation for every entity (lengths, ranges, formats, cross-field and money rules), JSON payload type checks, request size limit on sync (5 MB), page size limits. EF parameterised queries only. CSV export neutralises formula injection. |
| Concurrency & integrity | Version concurrency tokens, idempotent mutation ids, unique indexes (`sync_changes` mutation id, transaction source), atomic SaveChanges / account-deletion transaction. Financial records are never silently overwritten. |
| Logging | Structured JSON logs. Unhandled errors log method, path and trace id only – never bodies, tokens, amounts or credentials. EF SQL command logging is off by default. |
| Audit | `audit_logs`: register, login, failed login, lockout, refresh-token reuse, logout, password change, export, account deletion (anonymised). |
| Account rights | Full JSON export (`GET /account/export`) and permanent deletion (`POST /account/delete`, password required). |
| Device data | Database encrypted with SQLite3MultipleCiphers using a random 256-bit key in Android Keystore (flutter_secure_storage); tokens in secure storage; Android backups disabled (`allowBackup=false`); sign-out wipes local data and credentials. Data of an expired session is kept for the same account only; another account must erase it first. |
| App lock | Optional 4-digit PIN (salted, 20k-iteration SHA-256, constant-time compare, escalating cool-down after 5 failures that survives restarts), optional biometrics (`local_auth`, biometric-only), auto-lock after configurable inactivity, lock on cold start. |
| Integrations | All future integrations (GitHub, calendars, Gmail, Drive, statement import, OCR, AI) are disabled until explicitly configured; no automatic access to accounts, emails or documents. |
| Documents | Files stored under `{Storage:Root}/{userId}/{random}`; keys never derive from user input and every read checks the key's owner; storage fields are server-managed (clients cannot point a record at another blob); 25 MB limit; MIME allow-list (no HTML/executables); downloads use `nosniff`; account deletion removes the user's files. On the device files live in app-private storage and are deleted on sign-out. Device JSON backups are **not encrypted** – store them safely. |
| Containers | API runs as the non-root `app` user; Postgres is only on an internal network; API port bound to 127.0.0.1 for the reverse proxy. |

## Passive signals and notification capture (Android, opt-in)

Every signal is **off by default**, has its own switch and an explanation screen (what is read, what is kept, what never leaves the phone, battery use) shown before any permission is requested. With every switch off the app requests no new permission and schedules no background work.

| Signal | Permission | Read | Kept | Never stored |
|---|---|---|---|---|
| Screen & app usage | `PACKAGE_USAGE_STATS` (granted by the user in system settings) | Screen on/off, keyguard unlock, foreground time of the user's chosen distraction/study apps | Daily totals (`signal_days`) | Raw event log, other apps' usage, URLs |
| Steps | `ACTIVITY_RECOGNITION` (API 29+) | One step-counter reading per job run | Steps per day, longest still stretch on shift | Continuous sensor data |
| Workplace | `ACCESS_FINE_LOCATION` + `ACCESS_BACKGROUND_LOCATION` | Enter/exit of one 150 m geofence | First arrival / last departure time per day | Any location; the geofence centre stays in app-private storage on the phone and is never synced or exported |
| Payment capture | Notification access (`BIND_NOTIFICATION_LISTENER_SERVICE`, enabled by the user) | Title/text of notifications from the editable allow-list of payment/bank/UPI/food apps, parsed in memory | Amount, direction, merchant, time, source app as a **draft** | Notification text (discarded right after parsing) |
| Interruptions | Notification access | That a notification arrived | Count per local hour | App, sender or content |

* **Battery:** no foreground service, no polling, no persistent screen receivers. Data is read when the app opens and by one native WorkManager job every 4 h (battery not low, no network). Each run processes only events after a stored checkpoint.
* **Sync:** aggregates and drafts are device-only unless the user turns on *Sync signal data*; turning it off stops further uploads. *Delete all signal data* removes the daily totals locally (and on the server if they were synced), the Kotlin-side state, counts, queued drafts and the workplace.
* **Drafts** never change balances or reports; a draft becomes a transaction only after explicit confirmation (close-out, drafts list or the notification's *Add* action), and the `(SourceType, SourceId)` unique index prevents double posting.
* Payment notifications from apps that are not on the allow-list are not read. Notification capture does not read OTPs into drafts (OTP/request/offer/failed messages are rejected by the parser).

## Known gaps / roadmap
* Email verification and password recovery need an email provider (endpoint returns 501 until then).
* Open risks from the last review: [security assessment 2026-12-28](docs/audits/SECURITY_ASSESSMENT_2026-12-28.md).
* Firebase Cloud Messaging is not wired (requires your Firebase project files); reminders use on-device notifications.
* A formal penetration test / dependency audit is part of Phase 8.

## Operational checklist
1. Generate a random signing key: `openssl rand -base64 48` → `JWT_SIGNING_KEY`.
2. Use a strong, unique `POSTGRES_PASSWORD`; never expose port 5432 publicly.
3. Terminate TLS (Let's Encrypt via Caddy/Nginx) in front of `127.0.0.1:8080`.
4. Keep `SWAGGER_ENABLED=false` in production.
5. Schedule `deploy/backup.sh` and test restores regularly; store backups encrypted off-site.
6. Keep the Android release keystore and `key.properties` out of Git and backed up securely.
