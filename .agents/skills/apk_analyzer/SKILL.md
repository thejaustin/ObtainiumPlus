---
name: apk_analyzer
description: Inspect Android APK builds for package metadata, permissions, signing certificates, ABI splits, and size breakdown using aapt2, apksigner, and apkanalyzer.
---

# APK Analyzer

Examine built or downloaded APKs to verify package ID, version codes, signing certificates, permissions, and binary size.

## Instructions

1. **Dump manifest metadata and permissions** (works in Termux and desktop):
   ```bash
   aapt2 dump badging <path/to/app.apk> | head -n 40
   ```
   Verify `package: name=`, `versionCode`, `versionName`, `minSdkVersion`, `targetSdkVersion`, and `uses-permission` entries.
2. **Verify signing certificates** (essential when diagnosing `INSTALL_FAILED_UPDATE_INCOMPATIBLE` or signature mismatches):
   ```bash
   bash ~/android-sdk/build-tools/*/apksigner verify --print-certs <path/to/app.apk>
   ```
3. **Check APK SHA-256 digest** (compare against GitHub release asset `digest` or `sha256sums.txt`):
   ```bash
   sha256sum <path/to/app.apk>
   ```
4. **Inspect size breakdown**:
   - With `apkanalyzer` (desktop Android SDK): `apkanalyzer apk summary <apk>` and `apkanalyzer apk file-size <apk>`
   - Lightweight (Termux / CI): `unzip -l <path/to/app.apk> | sort -k1 -n | tail -n 30`
5. For release size regressions or ProGuard/R8 shrinking issues, inspect `android/app/build.gradle.kts` and `android/app/proguard-rules.pro`.

## When to use
- Comparing an installed APK against a newly downloaded update (signing cert, versionCode, targetSdk).
- Auditing Obtainium+ release APKs before publishing.
- Investigating unexpected APK size growth or unwanted plugin permissions.
