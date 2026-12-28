# CLAUDE.md

@AGENTS.md

## Versioning (every change)

Every completed change gets a new version, however small. Never commit a change, or build APKs from it, under a version that was already used.

* Raise `version: X.Y.Z+N` in `mobile/pubspec.yaml` in the same commit as the change. This also applies to backend-only changes: the repository has one version.
  * Fixes and small changes: `Z + 1`. New features: `Y + 1` and `Z = 0`. Breaking changes: `X + 1` and `Y = Z = 0`.
  * The build number `N` always goes up by 1 and never restarts. Android needs a higher number to treat an APK as an update.
* One task means one new version, even if it takes several commits.
* Update the version line in `README.md`, and add a `## [X.Y.Z] - date - title` section to `CHANGELOG.md`. Do not use "Unreleased".
* APK file names contain the version, so a new version keeps the earlier APKs in `dist/`.
* State the new version in the final report to the user.
