# Security assessment – 2026-12-28

Scope: the API (`backend/`), the Flutter app (`mobile/`), the deployment files (`deploy/`, `backend/Dockerfile`) and the local APK builder, at commit `b2e2f1f`. Method: source review, probes against an in-memory copy of the API and app, dependency scans. No production system was touched.

Every fixed item was reproduced on the old code by a failing test or probe before the fix, except where marked *by reading*.

## Fixed

Backend tests are in `backend/tests/Core360.IntegrationTests/SecurityRegressionTests.cs`, app tests in `mobile/test/security_regression_test.dart`.

| # | Severity | Weakness and location | Attack scenario | Fix |
|---|---|---|---|---|
| 1 | Medium (only if deployed that way) | `JwtOptions.Validate` accepted the example `JWT_SIGNING_KEY` from `deploy/.env.example` | The value is public, so on a server started with an unedited `.env` anyone could sign a token for an account whose random id they know | The API refuses to start with it |
| 2 | Medium | Access tokens were never checked against the account (`Program.cs`; the `sstamp` claim was issued but not read) | A stolen token kept working for up to 15 minutes after a password change or account deletion | Every request checks that the account exists and the security stamp matches |
| 3 | Medium | Sign-in kept data left by an expired session (`providers.dart`, `auth_screens.dart`) | On a shared phone the next person to sign in saw the previous person's records, and pending changes were uploaded to the wrong account | The device remembers whose data it holds; another account must confirm erasing it, or cancel |
| 4 | Medium | The PIN cool-down was kept in memory only (`app_lock.dart`) | Restarting the app after each five guesses allowed unlimited fast guessing of a 4-digit PIN | Failures and cool-down are stored in the device keystore |
| 5 | Medium | Any refresh failure deleted the login (`api_client.dart`) | A dropped connection, a 429 or a 503 – all possible for someone on the network – signed the user out | Only a 401 from the refresh endpoint ends the session |
| 6 | Medium | `X-Forwarded-For` was trusted from any peer (`Program.cs`) | Where the API port is reachable directly, a new header value per request evades the login rate limit. The shipped compose file binds to 127.0.0.1 and was not exposed | Only loopback and private networks are trusted; `ForwardedHeaders:KnownNetworks` adds more |
| 7 | Low | Refresh-token rotation was not atomic (`AuthService.RefreshAsync`) | Two simultaneous uses of one stolen token produced two live sessions without triggering reuse detection | Conditional update in a transaction; the loser revokes the family |
| 8 | Low | The app counted as unlocked until the PIN state had loaded (`app_lock.dart`, `app_router.dart`) | Data could be visible briefly at cold start | Splash screen until the lock state is known |
| 9 | Low | Document type is client-editable and was used for the download (`DocumentService.DownloadAsync`) | A record edited to `text/html` was served as HTML (own files only, as an attachment); an invalid value caused a 500 | Types outside the allow-list are served as `application/octet-stream` |
| 10 | Low | The monitoring address guard missed IPv6 forms of private IPv4 addresses (`NetworkGuard.IsPublic`) | On a network with NAT64 or 6to4, a monitor could reach internal hosts | NAT64 and 6to4 addresses are judged by the embedded IPv4 address; Teredo and IPv4-compatible addresses are refused |
| 11 | Low | Plain http was allowed for every host starting `192.168.` (`auth_screens.dart`) | `http://192.168.example.com` passed as a LAN address and would receive the password unencrypted | Only real `192.168.x.x` addresses and the development hosts |
| 12 | Low | Error text named internal types (`EntityWriteService`, model binding) | Helps an attacker map the code | Generic messages with the field name |
| 13 | Low | Non-object JSON bodies caused a 500 and huge page numbers overflowed (`ResourcesController`, `EntityQueryService`) | Error noise; a wrong page of the caller's own data | 400, and an empty page |
| 14 | Low | No security headers on API responses | Personal data could be stored by intermediaries or browsers | `nosniff`, `no-store`, frame denial, no referrer, restrictive CSP |
| 15 | Low (tests only) | `SQLitePCLRaw.lib.e_sqlite3` 2.1.10, CVE-2025-6965 | Not in the shipped API | 2.1.14 in both test projects |

Related behaviour change: changing the password used to end the current device's session as well, although the app said otherwise. The endpoint now returns new tokens and the app stores them. When the server ends a session, the app goes to the welcome screen at once instead of after a restart; local data stays for the same account.

## Checked, no vulnerability found

- **SQL injection:** no raw SQL in the backend; the app's one custom statement with input is parameterised.
- **XSS:** no web client, WebView or HTML rendering.
- **CSRF:** not applicable, because the API uses bearer headers and no cookies.
- **Authorisation / IDOR:** the global user filter covers every synced table; each `IgnoreQueryFilters()` use is limited to the user or is the monitoring worker.
- **Path traversal:** storage keys are generated and checked against the owner's folder.
- **Uploads:** size limit and type allow-list. **Secrets:** none found in tracked files. **Containers:** non-root, database not exposed.

## Unresolved

| Risk | Severity | What is needed |
|---|---|---|
| Release APKs are signed with the debug key when `key.properties` is absent | Medium | The owner's release keystore. Changing the key means existing installs must be reinstalled |
| No email verification or password recovery; registration reveals whether an email has an account, and so does the lockout message | Low–Medium | An email provider |
| Screenshots and the recent-apps preview show app content | Low | A decision: blocking them also blocks the user's own screenshots. Needs a device to verify |
| Device JSON backups are not encrypted (documented in the app) | Low–Medium | A decision on a backup password; a forgotten one makes the backup useless |
| Password hashing uses PBKDF2-SHA512 with 100,000 iterations, below current OWASP guidance | Low | A higher count costs CPU per login; existing hashes upgrade at the next sign-in |
| Files of deleted documents stay on disk until the account is deleted; no storage quota per user | Low | A retention and quota decision |
| A refresh whose reply is lost, or that overlaps the background sync, ends the session | Low (availability) | A decision on a short reuse grace period, which weakens reuse detection slightly |
| Android (Maven) dependencies not scanned; CI actions pinned by tag, not commit | Low | A scanner in CI, pinned actions |

**Update 2026-12-31 (0.16.0):** three of these are done. Backups can be encrypted with a password, password hashing uses 220,000 iterations, and the Android libraries were checked once against the OSV database (one finding, fixed). A scanner in CI and pinned actions are still missing, and the other rows are unchanged. See [SECURITY.md](../../SECURITY.md).

## Verification

| Check | Before | After |
|---|---|---|
| Backend unit tests | 234 passed | 241 passed |
| Backend integration tests (SQLite) | 86 passed | 104 passed |
| Flutter tests, including the timing test | 400 | 412 passed |
| New backend security tests | 17 of 18 failed (the short-key case was already enforced) | 18 passed |
| New app security tests | the 5 that compile against the old code failed; the refresh fault was reproduced by separate probes | 12 passed |
| `dotnet list package --vulnerable --include-transitive` | 1 vulnerable package, tests only | none |
| `flutter analyze` | – | no issues |
| Pending EF model changes | – | none, so no migration |

In the "before" run the Flutter timing test exceeded its 2-second budget (2.2 s) while other jobs were running; run alone after the changes it took 1.6 s.

Not verified: a physical device, PostgreSQL (the integration tests use SQLite), and a container build. Kotlin tests were not run because no Android code changed. 206 Dart packages were checked against OSV with no findings.
