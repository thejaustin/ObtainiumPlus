---
name: gradle_doctor
description: Diagnose and fix Android Gradle (Kotlin DSL) and Flutter build errors in Obtainium+, both locally and in GitHub Actions CI.
---

# Gradle Doctor

Resolve Gradle dependency conflicts, Kotlin DSL issues, and Android/Flutter build failures in Obtainium+.

## Project Toolchain Constraints

- **Flutter SDK**: pinned to `3.50.1` in `.github/workflows/build-apk.yml` (AGP `8.11`; raising Flutter beyond 3.50 requires migrating to AGP 9+).
- **Gradle scripts**: Kotlin DSL (`android/build.gradle.kts`, `android/app/build.gradle.kts`, `android/settings.gradle.kts`).
- **Flavors**: `normal` (main release) and `fdroid`.

## Instructions

1. **Inspect exact failure output**:
   - In CI: `gh run view <run_id> -R thejaustin/ObtainiumPlus --log-failed`
   - Locally: capture full `./gradlew` or `flutter build apk` stderr.
2. **Check SDK & plugin alignment** in `android/app/build.gradle.kts` (`compileSdk`, `minSdk`, `targetSdk`, `ndkVersion`, `jvmTarget`) and `pubspec.yaml` / `pubspec.lock`.
3. **Check native Kotlin compilation errors** in `android/app/src/main/kotlin/dev/thejaustin/obtainiumplus/MainActivity.kt` (e.g. reflection calls for API 34+ APIs, nullable `PackageInfo` fields).
4. **Resolve dependency / cache issues**:
   - Check `android/settings.gradle.kts` plugin versions and repositories.
   - For local stale caches: `cd android && ./gradlew clean`.

## When to use
- The `Build APK` GitHub Actions job fails during Gradle assembly or Kotlin compilation.
- Upgrading Flutter, AGP, Kotlin, or AndroidX plugin dependencies.
