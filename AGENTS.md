# AGENTS.md – Working on Core360

Guidance for AI coding agents and contributors. The product brief is `PRODUCT_REQUIREMENTS.md`; current status is `DEVELOPMENT_PROGRESS.md` – read both before starting and update the latter when you finish.

## Environment (this machine)
* .NET SDK 9 (`dotnet`), PostgreSQL 18 service (credentials not stored here), Git, Java 23.
* Flutter SDK lives at `D:\Saikishor\tools\flutter` (not on PATH): use `/d/Saikishor/tools/flutter/bin/flutter` and `.../dart`.
* Android SDK: `C:\Users\AZAM IT\AppData\Local\Android\sdk`, used through the space-free junction `D:\Saikishor\tools\android-sdk` (`flutter config --android-sdk`). NDK 28.2 + cmdline-tools installed. AVD `Medium_Phone_API_37.0` (needs the Android Emulator Hypervisor Driver installed as administrator).
* Android builds: `export JAVA_HOME="/c/Program Files/Android/Android Studio/jbr" JAVA_TOOL_OPTIONS=-Djava.net.preferIPv4Stack=true` – this network's IPv6 route times out for Java (also set in `~/.gradle/gradle.properties`). `kotlin.incremental=false` works around a cross-drive Kotlin cache bug.
* `sdkmanager.bat` splits `;` in package names – pass packages via `--package_file`.
* No Docker installed.

## Commands
```bash
# backend
cd backend && dotnet build && dotnet test
dotnet tool run dotnet-ef migrations add <Name> -p src/Core360.Infrastructure -o Persistence/Migrations
dotnet tool run dotnet-ef migrations script -i -p src/Core360.Infrastructure -o ../docs/sql/initial_schema.sql
# mobile
cd mobile && dart run build_runner build --delete-conflicting-outputs && flutter analyze && flutter test --timeout 60s
```
```bash
# Kotlin unit tests (signals, parsers) – needs JAVA_HOME as below
cd mobile/android && ./gradlew :app:testFullDebugUnitTest :app:testLiteDebugUnitTest
```
```bash
# release APKs for sideloading → dist/Core360-<pubspec version>-{full,lite}-{universal,arm64-v8a,armeabi-v7a}.apk (overwrites the same version)
bash scripts/build-apks.sh
```
A task is done only when backend tests pass, `flutter analyze` reports no issues and `flutter test` passes (and the Kotlin unit tests when `android/` code changed).

## Architecture rules
* **Adding an entity:** create it in `Core360.Domain` deriving from `UserOwnedEntity`; register it in `Application/Entities/EntityRegistry.cs` (parents before children); add FKs in `AppDbContext.ConfigureRelationships`; add a migration; add an `IEntityValidator<T>` for business rules; mirror it in `mobile/lib/core/entities/entity_types.dart` (same `typeName`, search/sort fields, parent field in `local_store.dart` if it has a parent) and add a `FormDefinition` in `features/forms/entity_forms.dart`. REST, sync, export, search and the editor then work automatically.
* All writes go through `EntityWriteService` (server) / `LocalStore.save` (device). Never write user-owned tables directly except for server-generated records that also append a `SyncChange`.
* Cross-module automation: server `IEntityWriteHook<T>` **and** device `core/domain/local_hooks.dart`. Sync pushes skip server hooks (`ClientRunsHooks`) – keep both sides equivalent.
* Business maths lives in `Core360.Domain/Common/DomainServices.cs` and `mobile/lib/core/domain/calculators.dart`; change both and keep their test vectors identical.
* Money: `long`/`int` minor units only. Dates: UTC instants, `DateOnly` for calendar dates, user zone for display (`AppTime`). Enums are stored as strings – never compare enum order in LINQ that translates to SQL.
* JSON contracts are camelCase with camelCase enum values.
* UI: use tokens and components from `core/theme` and `core/widgets`; every async view needs loading/empty/error states; destructive actions use `confirmDestructive`. Import Material via `package:material_ui/material_ui.dart`.
* Riverpod 3: `Notifier`/`NotifierProvider`, `StreamProvider.family`; `AsyncValue.value` (no `valueOrNull`).

## Security rules
No secrets, tokens or personal data in source, logs, tests or commits. Configuration comes from environment variables / user secrets / `key.properties` (all git-ignored). Every query must be user-scoped (the global filter handles EF queries; `IgnoreQueryFilters()` only with an explicit `UserId` check).

## Git
Local commits are authorized after completed coding tasks and successful verification. Use the existing saikishorr git identity, with no AI attribution lines. Push, merge to remote branches, or publish GitHub releases only when explicitly requested; local commit authorization alone does not authorize publishing. Do not commit `.env`, `key.properties`, keystores or `appsettings.Local.json`.
