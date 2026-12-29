---
name: logcat_analyzer
description: Analyze Android logcat output for Obtainium+ (dev.thejaustin.obtainiumplus) via ADB or on-device Shizuku (rish) to diagnose crashes, install failures, and download/integrity errors.
---

# Logcat Analyzer (Obtainium+)

Extract focused diagnostic logs for **Obtainium+** (`dev.thejaustin.obtainiumplus`) without drowning in Android system log noise.

## Instructions

1. **Choose transport**:
   - On-device in Termux with Shizuku: `~/.rish/rish -c '<cmd>'`
   - Over ADB: `adb shell '<cmd>'`
2. **Find the running process ID**:
   ```bash
   pidof dev.thejaustin.obtainiumplus
   ```
3. **Inspect Obtainium+ Flutter, install, and integrity logs**:
   ```bash
   logcat -d -t "MM-DD HH:MM:00.000" | grep -E " <PID> |PackageInstaller|PackageManager|INSTALL_|flutter|Shizuku" | grep -vE "HttpFlagsLoader|WindowManager|SurfaceFlinger|InputDispatcher|Insets|VRI\["
   ```
4. **Inspect crashes / ANRs**:
   ```bash
   logcat -d -b crash | grep -A 30 "dev.thejaustin.obtainiumplus"
   ```
5. **Cross-check installed target app metadata** when diagnosing an update/install failure (versionCode, versionName, signing cert, installer package):
   ```bash
   dumpsys package <target.package.name> | grep -E "versionCode|versionName|signatures|installerPackageName|lastUpdateTime|codePath"
   ```
6. Map Dart errors (`I flutter : ...`) and native exceptions (`E DartMessenger`, `PackageInstallerSession`) back to `lib/` or `android/app/src/main/kotlin/dev/thejaustin/obtainiumplus/`.

## When to use
- An app fails to download, verify (SHA-256 / cert), or install from Obtainium+.
- Obtainium+ crashes, freezes (ANR), or logs unexpected `DartMessenger` exceptions.
- Verifying background update checks (`TSBackgroundFetch` / `WorkManager`).
