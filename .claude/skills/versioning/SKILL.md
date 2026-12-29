---
name: versioning
description: Give a Core360 change its version, and build and publish a release. Use when finishing any change in this repository (fix, feature, backend-only or docs), before every commit and APK build, and when the user asks to bump the version, write the changelog, build APKs or create a release.
---

# Versioning and releases

Every completed change gets a new version, however small. The repository has one version, in `mobile/pubspec.yaml`, also for backend-only changes.

## 1. Pick the version

`version: X.Y.Z+N`

| Change | New version |
|---|---|
| Fix or small change | `Z + 1` |
| New feature | `Y + 1`, `Z = 0` |
| Breaking change | `X + 1`, `Y = Z = 0` |

- `N` always goes up by 1 and never restarts. Android refuses an APK whose build number is not higher.
- One task is one version, even with several commits or both fixes and features (use the largest change).
- Never reuse a version that was committed, built or tagged.

## 2. Write it down, in the same commit as the change

1. `mobile/pubspec.yaml`: the `version:` line.
2. `README.md`: the line `Version **X.Y.Z** (build N).`, and the feature text if behaviour changed.
3. `CHANGELOG.md`: a new top section `## [X.Y.Z] - YYYY-MM-DD - Title`, written for users. Never "Unreleased".
4. `DEVELOPMENT_PROGRESS.md`: what changed, what was verified, and what was not (for example "not tried on a phone").

Check it:

```bash
bash .claude/skills/versioning/check-version.sh
```

## 3. Verify and commit

Run the checks in `AGENTS.md` ("Commands"). Commit locally with the existing git identity, no AI attribution, and the version in the subject: `Fix JSON import on Android 7 (0.15.0)`. Stage files by name.

## 4. Build the APKs (when asked for a build or a release)

Commit first, so the APKs match a commit.

```bash
bash scripts/build-apks.sh          # six files: dist/Core360-X.Y.Z-{full,lite}-{universal,arm64-v8a,armeabi-v7a}.apk
cd dist && sha256sum Core360-X.Y.Z-*.apk > Core360-X.Y.Z-SHA256SUMS.txt
```

Check the version inside one APK with `aapt2 dump badging` (Android SDK `build-tools`), and that it is signed with the same key as the previous release (`apksigner verify --print-certs`); otherwise phones cannot update.

## 5. Publish (only when the user asked for a release)

Permission to commit is not permission to publish.

```bash
git push origin main
gh release create vX.Y.Z --target <commit> --title "Core360 vX.Y.Z - Title" --notes-file <notes> dist/Core360-X.Y.Z-*.apk dist/Core360-X.Y.Z-SHA256SUMS.txt
```

Notes: which file to install, how to update without losing data, what is new, what is fixed, and what was not tested. Everything since the last *published* release belongs in them, not only the last version. Do not wait for CI.

## 6. Report

Tell the user the new version, the test results, the APK location or release link, and anything not verified.
