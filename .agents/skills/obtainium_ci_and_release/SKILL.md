---
name: obtainium_ci_and_release
description: Run Obtainium+ local pre-flight checks, follow commitlint/branch rules, monitor GitHub Actions CI/APK builds, and download/smoke-test built APKs.
---

# Obtainium+ CI & Release Workflow

Standard verification and delivery loop for `thejaustin/ObtainiumPlus`.

## Pre-Flight Checks (Before Pushing)

1. **Fast Dart syntax check**:
   ```bash
   bash scripts/dev/check-syntax.sh
   ```
2. **Translation JSON validation** (required if any `assets/translations/*.json` or `tr('...')` keys changed):
   ```bash
   python3 scripts/dev/check-translations.py
   ```
   Remember: every new key in `en.json` must exist with matching shape in all locale JSON files (`test/translation_shape_test.dart`).
3. **Dead-code check** before editing unfamiliar files:
   ```bash
   bash scripts/dev/analyze-live.sh --dead
   ```

## Branching & Commit Rules

- Use **`feature/<short-name>`** branches for multi-commit work or CI verification before merging to `main` (pushing to `feature/*` runs `Lint and Test` and builds signed `Obtainium-Plus-Dev-*` APKs without auto-bumping `main`).
- Follow **Conventional Commits** (`commitlint.config.js`): `<type>(<scope>): <lowercase subject>` (header ≤ 100 chars).
- Add user-facing release notes under `## [Upcoming]` in `CHANGELOG_USER.md` before merging to `main` (CI archives them automatically on release).
- Before pushing to `main`, always run `git fetch origin && git merge origin/main --no-edit` because CI auto-bump commits land on `main`.

## Watching CI & Testing Builds

1. List and watch runs:
   ```bash
   gh run list -R thejaustin/ObtainiumPlus --branch <branch> --limit 5
   gh run watch <run_id> -R thejaustin/ObtainiumPlus --exit-status
   ```
2. On failure, inspect only failed steps:
   ```bash
   gh run view <run_id> -R thejaustin/ObtainiumPlus --log-failed
   ```
3. Download the latest built APK (`bash scripts/dev/fetch-apk.sh`) and run post-install smoke check (`bash scripts/dev/device-smoke.sh`).
