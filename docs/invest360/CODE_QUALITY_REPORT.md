# Invest360 – Code quality report

Date: 2026-11-26.

## Static analysis

| Tool | Result |
|---|---|
| `dotnet build` (.NET 9, nullable enabled, analyzers) | 0 errors. Warnings are pre-existing xUnit analyzer suggestions in DevDesk/Freelance tests (xUnit2029/2031); none in Invest360 code. |
| `flutter analyze` (project lints) | No issues |
| Dependency scans | See `SECURITY_AUDIT.md` |

## Coverage (measured 2026-11-26)

Backend: Cobertura from `dotnet test --collect:"XPlat Code Coverage"` (unit + integration merged). Device: `flutter test --coverage` (lcov).

| Code | Lines | Branches |
|---|---|---|
| `Domain/Common/InvestServices.cs` (all Invest360 maths) | 369/370 – 99.7 % | 236/246 – 95.9 % |
| `Application/Validation/InvestRules.cs` (validators + cash hook) | 179/179 – 100 % | 144/186 – 77.4 % |
| `Application/Invest/InvestService.cs` (portfolio read model) | 115/115 – 100 % | 61/96 – 63.5 % |
| `Application/Invest/MarketData.cs` (providers, AMFI, NAV sync) | 133/158 – 84.2 % | 51/66 – 77.3 % |
| `Api/Controllers/InvestController.cs` | 11/11 – 100 % | – |
| `Api/Infrastructure/NavRefreshWorker.cs` | 0/19 – 0 % | 0/2 |
| **Invest360 backend total** | **807/852 – 94.7 %** | **492/596 – 82.6 %** |
| `mobile/lib/core/domain/invest.dart` | 322/334 – 96.4 % | (lcov has no branch data) |
| `mobile/lib/features/invest/invest_screens.dart` | 178/439 – 40.5 % | – |

Uncovered, explained: `HttpAmfiFeed` (real network – exercised by the live test `Real_amfi_nav_file_downloads_and_parses`, run separately with `CORE360_NET_TESTS=1` and therefore not in the coverage run); `NavRefreshWorker` (hosted service, disabled in tests – its logic `RefreshAllAsync` is covered); null-coalescing fallbacks in DTO mapping (branch counts). Screens other than the dashboard and SIP calculator have no widget tests.

Against the §30.4 targets: critical financial maths 95.9 % branches (target 100 %) – **not met**; validators/risk 77.4 % (target 95 %) – **not met**; overall Invest360 backend lines 94.7 % (target 85 %) – met for lines. High coverage does not by itself establish correctness.

## Design review

* **Single source of truth:** holdings, cost and gains are derived from transactions on every read; the only stored derived record is the FinTrack cash mirror, which has a deterministic id and is reconciled on every edit.
* **No duplicated business maths beyond the mandated mirror:** server `InvestServices.cs` and device `invest.dart` implement the same algorithms and share test vectors (AGENTS.md rule).
* **No floating point for money;** `Int128`/`BigInt` intermediates.
* **No placeholder implementations:** unbuilt features are absent and listed as not connected / not implemented, not stubbed with fake data.
* **Exceptions:** network failures become a typed `MarketDataUnavailableException` → user-facing 400; worker catches and logs type only (no silent swallow without logging).
* **Technical debt:** the device editor cannot validate over-selling; `InvestService` loads all transactions per request (fine for personal portfolios, not for thousands of trades); no price retention policy.
