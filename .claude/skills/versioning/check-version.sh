#!/usr/bin/env bash
# Checks that pubspec, README and CHANGELOG agree on the version, and that it is newer than the last commit and not released yet.
# Run before committing a change: bash .claude/skills/versioning/check-version.sh
set -uo pipefail
cd "$(dirname "$0")/../../.."

fail=0
problem() { echo "PROBLEM: $1"; fail=1; }
read_version() { grep -m1 '^version:' | tr -d '\r' | sed -E 's/version:[[:space:]]*//'; }

current="$(read_version < mobile/pubspec.yaml)"
previous="$(git show HEAD:mobile/pubspec.yaml | read_version)"
name="${current%+*}"
build="${current#*+}"

[[ "$current" =~ ^[0-9]+\.[0-9]+\.[0-9]+\+[0-9]+$ ]] || { problem "pubspec version '$current' is not X.Y.Z+N"; exit 1; }
[ "$name" != "${previous%+*}" ] || problem "version $name is already used by the last commit"
[ "$build" -eq $(( ${previous#*+} + 1 )) ] || problem "build number is $build; expected $(( ${previous#*+} + 1 )) after $previous"
[ "$(printf '%s\n%s\n' "${previous%+*}" "$name" | sort -V | tail -1)" = "$name" ] || problem "$name is lower than $previous"
grep -qF "Version **$name** (build $build)" README.md || problem "README.md does not say: Version **$name** (build $build)"
[[ "$(grep -m1 '^## \[' CHANGELOG.md)" == "## [$name] - 20"* ]] || problem "the top CHANGELOG.md section is not '## [$name] - date - title'"
[ -z "$(git tag -l "v$name")" ] || problem "tag v$name already exists"

[ $fail -eq 0 ] && echo "OK: $previous -> $current"
exit $fail
