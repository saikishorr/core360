# Android full/lite distribution audit (2026-11-27)

Core360 0.7.2+13 adds a `distribution` dimension. `full` retains notification payment capture and interruption counts. `lite` excludes notification capture at the Android source-set and manifest level. Both use `com.core360.core360` and the existing release/debug signing selection, so one flavor updates the other while retaining app data. They cannot coexist. Keep the same ABI when updating a split APK: Flutter adds ABI-specific version-code offsets. Do not uninstall to switch flavors.

## Sensitive-access scope

[Google's India enhanced fraud protection announcement](https://blog.google/intl/en-in/products/launching-enhanced-fraud-protection-pilot-in-india/) identifies reading/receiving SMS, notification listening and accessibility as the four categories checked for Internet sideloads. The technical manifest audit checks both uses-permission declarations and component binding permissions, not just runtime permission requests. The exact APKs still need the physical-device install check below; passing these static checks does not establish that Play Protect will accept them.

| Declaration or component | Full | Lite |
|---|---|---|
| `android.permission.RECEIVE_SMS` | Absent | Absent |
| `android.permission.READ_SMS` | Absent | Absent |
| `android.permission.BIND_ACCESSIBILITY_SERVICE` / accessibility service action | Absent | Absent |
| `android.permission.BIND_NOTIFICATION_LISTENER_SERVICE` / notification listener action | Present | Absent |
| `PaymentNotificationListener` | Present | Absent |
| `DraftActionReceiver` | Present | Absent |
| VPN service, usage stats, coarse/fine/background location | Retained | Retained |

No plugin contributes an SMS, accessibility or notification-listener declaration to lite. Only the full listener and its receiver needed removal from the shared manifest; no blanket permission removal rules were added. Other plugin-merged permissions include `FOREGROUND_SERVICE_SHORT_SERVICE`, `ACCESS_NETWORK_STATE`, `USE_FINGERPRINT` and the application-scoped `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`. Other component bindings include `BIND_JOB_SERVICE` and `BIND_REMOTEVIEWS`; these are outside the four categories above.

## Implementation and data retention

- `src/full` contains the listener, action receiver, notification posting/capture helpers, payment parser and parser tests. `src/main` retains draft queue reading, daily historical count folding and deletion, preserving drafts/history across updates.
- Both source sets implement `NotificationCapture`; lite always returns false without naming or loading the absent listener. The existing `core360/signals` `status` response includes Gradle `BuildConfig.FLAVOR` and `notificationCapture`; no custom Dart define selects capability.
- Lite's payments and interruptions entries show "Not available in this build" with an explanation. Saved full settings do not re-enable their controls. Direct explanation routes also omit permission and activation prompts. The native settings-channel action is disabled in lite as well. Existing settings are retained so switching back to full preserves choices.
- Manual transactions, existing draft review, music, videos and the other signals remain available. `res/raw/keep.xml` continues to retain the music notification icon.
- The build script and CI explicitly select flavors. The script produces six files named `dist/Core360-0.7.2-{full,lite}-{universal,arm64-v8a,armeabi-v7a}.apk`.

## Verification

- Flutter analysis: no issues. `flutter test --timeout 60s`: 287 passed, including three lite widgets checking saved full choices, noninteractive unavailable entries and both direct explanation routes.
- `./gradlew :app:testFullDebugUnitTest :app:testLiteDebugUnitTest`: 31 full and 18 lite tests passed. Java is Android Studio's JBR with `JAVA_TOOL_OPTIONS=-Djava.net.preferIPv4Stack=true` and the existing `kotlin.incremental=false` workaround.
- `aapt2 dump xmltree --file AndroidManifest.xml` on all six full and lite release APKs confirms the table above, including absence of SMS/accessibility declarations contributed by plugins. Full retains both the listener binding permission and service; lite excludes both plus the receiver.
- `aapt2 dump resources` confirms `drawable/ic_stat_core360` in all six APKs after release shrinking.
- `apksigner verify --print-certs` confirms all six APKs use the same certificate as the existing `Core360-0.7.1-universal.apk`: SHA-256 `4557b61eb1bcd1e8a3c0a6e777d0cca9c0c11166283ab84e44345a3367566e55`. This machine still uses the existing Android debug-key fallback; the release-key configuration is unchanged.
- Package identity is `com.core360.core360`, version `0.7.2`, universal versionCode `13`; ARM64 split `2013`, ARMv7 split `1013`.
- Backend unchanged; backend tests intentionally not run for this task.
- Ignored verification logs live under `mobile/build/lite-*`; APK manifest dumps, icon references, certificates and package/hash results under `mobile/build/flavor-verification/`.

## Pending physical-device check

Install the **lite universal APK from WhatsApp on an Android phone in India with Play Protect enabled**. Confirm the install is accepted, including updating an existing full install without losing records. Verify music playback, notification controls, videos and the remaining signals. Verify payments and interruptions show their unavailable explanation without a permission prompt; manual transactions and existing drafts/history remain usable. A same-version switch and split-to-universal update can be subject to Android version-code restrictions; use a compatible newer build when needed.

Release artifacts verified:

| APK | Bytes |
|---|---:|
| `Core360-0.7.2-full-universal.apk` | 86,499,232 |
| `Core360-0.7.2-full-arm64-v8a.apk` | 31,278,157 |
| `Core360-0.7.2-full-armeabi-v7a.apk` | 29,884,255 |
| `Core360-0.7.2-lite-universal.apk` | 86,482,680 |
| `Core360-0.7.2-lite-arm64-v8a.apk` | 31,261,609 |
| `Core360-0.7.2-lite-armeabi-v7a.apk` | 29,867,707 |
