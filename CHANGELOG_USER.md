## [Upcoming]

<!-- Add upcoming user-facing release notes here. When empty, CI automatically generates clean release notes from commit logs. -->

### ✨ Features

- **Button style** — choose Standard, press morph or Material UI buttons in Settings → Theme
- **Press squeeze** — with press morph selected, a slider sets how far button corners tighten while pressed
- **Cleaner app grid** — icons stay clear, and updates show as a slim, tappable pill around the app's name. Turn off "Update pill on title" in Settings → Home for the old look
- **Longer app names** — names in the grid and list can now use up to three lines, so similar apps like Proton VPN and Proton Drive are easy to tell apart. Set it with "App name lines" in Settings → Home
- **Confirmations** — setup now asks whether you want to confirm mirror downloads, track-only apps and Update all, or see fewer pop-ups

### 🛠️ Fixes

- **False updates from Google Play** — releases older than the version you have installed (such as Termux and MapComplete) are no longer offered as updates
- **Signing key check before downloading** — when a Google Play version is signed with a different key than your installed app, you're told before the download instead of after it
- **Failed updates now say why** — updating from the app list, grid, swipe, menus or Update all shows the error instead of stopping silently
- **No more taps on the wrong app** — the list ignores taps for the moment it moves when an update check ends.
- **Fewer freezes** — app icons and the system font now load in the background.
- **Error pop-ups close safely** — a second tap on OK no longer crashes the app.

---

## [1.7.5-p38] — 2026-12-14

### 🛠️ Fixes

- **Stale SHA-256 update failures** — GitHub apps that reuse the same APK filename across releases (such as `app-release.apk`, e.g. Buge Files) no longer fail integrity verification against a hash saved from an older release. GitHub API release digests are now verified per asset URL, and a corrupted cached file is automatically cleared and re-downloaded once.
- **System update scanner actually finds updates — and runs much faster** — fixed an inverted version check that skipped real updates, switched to batched update queries instead of downloading full version histories one app at a time, and included updated system apps (like Chrome or YouTube) while keeping OS stubs filtered out.
- **Download notifications & update checks** — fixed progress notifications occasionally sticking after a download ends, and sped up normal app updates by skipping unnecessary variant probing when the exact package is already installed.

### ✨ Improvements

- **Live system scan UI** — System updates now stream in as batches finish, show real app icons and release notes previews, include a Cancel button, and display an up-to-date confirmation when no updates are found.

---

## [1.7.5-p34] — 2026-11-26

### ✨ Features

- **Credits** — Settings → the Credits icon at the bottom lists who built Obtainium+, Obtainium and Claude, who co-developed it, and whose ideas we borrowed, with links to their GitHub profiles.
- **Credit where it's due in release notes** — a `@name` in a note shows in a soft colour and opens that person's profile. The timeline changelog and credits list were inspired by Morphe Manager by @MorpheApp, whose timeline and changelog screens @MarcaDian wrote.
- **Pick different sources** — the Add App search results now have a button to go back and search other sources, and the selection rows show a proper tap ripple. Thanks to @omeritzics for the idea in Updatium.

### 🎨 Design

- **What's New is simpler** — entries show in full with no per-line dropdowns, and a release with one kind of change no longer repeats its heading.
- **Card tint** — Settings → Appearance can now tint app cards with your accent colour (Standard, Tinted or Vivid), with a live preview. The idea came from Morphe Manager by @MorpheApp.

### 🛠️ Fixes

- **Changelog retries once** — a network hiccup right after launch no longer lands on the error screen.

---

## [1.7.5-p32] — 2026-11-25

### 🛠️ Fixes

- **Told when an update fixes your crash** — if the app crashed on an older version and a newer build fixes that exact problem, the next launch now says so and points you to the Updates tab.

---

## [1.7.5-p28] — 2026-11-25

### 🎨 Design

- **Settings list layout (experimental)** — Settings → Look & motion → Settings page → Settings layout (experimental): switch from the category bar to one plain list of categories. Off by default.
- **One drag handle on sheets** — app info, variants, description, actions and a few other sheets showed two grab bars at the top; now one.

---

## [1.7.5-p20] — 2026-11-25

### 🎨 Design

- **Pre-releases tucked away** — What's New hides them; tap the chip to show.
- **Screen reader support** — What's New announces expanded state and links.

### ✨ New

- **Check now button** — refresh an app's update from its page, top right.

### 🐛 Fixed

- **App picker crash** — the system app grid no longer crashes on some layouts.
- **Settings form crash** — a switch with a bad saved value no longer breaks the whole form.
- **Settings search** — "Corner style" no longer shows for unrelated searches.

---

## [1.7.5-p18] — 2026-11-25

### ✨ New

- **Crash reports are opt-in** — Off by default; switch in Troubleshooting.
- **Privacy page** — What's stored, what's sent, and where.

---

## [1.7.5-p14] — 2026-11-25

### ✨ New

- **You are here** — Marker shows which releases you haven't installed.
- **Filter counts** — Chips show how many changes per type.
- **Offline notes** — Saved copy stays visible when GitHub is unreachable.

### 🎨 Design

- **Loading skeletons** — What's New shows placeholders instead of a spinner.
- **Plus enhancements** — Clearer name and description for the master switch.

---

## [1.7.5-p12] — 2026-11-24

### 🎨 Design

- **Clearer setting names** — Expressive motion, two-column toggles, service banners.
- **Clearer motion switch** — No longer claims to include bouncy scrolling.

---

## [1.7.5-p10] — 2026-11-24

### ✨ New

- **Scannable What's New** — Bold headlines, short descriptions, Speed group.

### 🎨 Design

- **Cleaner Settings header** — Duplicate popup button removed, clearer icon.

---

## [1.7.5-p8] — 2026-11-24

### ✨ New
- **Certificate pinning** — Pin your own certificates per host.
- **Disable apps** — Keep an app, skip its updates.
- **Per-app installer** — Each app can use its own install method.
- **Category exclusions** — Skip whole categories during update checks.
- **Version history** — Latest 20 releases with notes per app.
- **Real README tab** — Loads from GitHub, GitLab, Codeberg, Gitea.

### ⚡ Faster
- **Quicker launch** — Library status ready about 4 seconds sooner.
- **Fewer GitHub requests** — Daily repo lookups, feed fallback, skipped unchanged feeds.
- **Smoother lists** — Icons load one by one, big lists don't stall.
- **Faster pages** — Settings search, checks and app details.

### 🎨 Design
- **Five Settings sections** — Look, Home, Updates, Install, Advanced.
- **Consistent diagnostics pages** — Full pages, headers fit narrow screens.
- **Calmer feedback** — One haptic per toggle; animations-off respected.
- **Translatable Settings** — More text translated, search matches descriptions.

### 🐛 Fixed
- **Theme toggle crash** — Switching Material style no longer crashes.
- **Stuck icons** — Placeholders and stale icons fixed.
- **Add to Obtainium links** — Store and shared links now open.
- **Release notes** — Links, line breaks, repeats and stray tags fixed.
- **Wrong versions** — Leading "v" ignored, stale Shizuku status cleared.
- **Missing apps** — Library repairs itself if the index drifts.

### 🔧 Other
- **Version detection** — Better handling of versionCode, ports, architectures.
- **Less startup work** — Fewer list redraws, lazy usage data.

---

## [1.7.3-p13] — 2026-11-03

### ✨ New
- **App description styles** — Switch between info, README, Play Store, web, text.
- **Install history** — Records first install and every update.
- **Usage access** — See app recency, grant with Shizuku.
- **Parallel app detection** — Finds clones in work profiles, Dual Messenger.
- **Store detection** — Galaxy Store and Google Play as install origins.
- **Dismissible sheets** — Swipe sheets and dialogs away.

### ⚡ Faster
- **Quicker startup** — Whole library loads from one cache.
- **Faster update checks** — More checks run in parallel.
- **Faster Update All** — Each app installs when its download finishes.
- **Less GitHub data** — Unchanged repos skip the full release list.
- **Smoother scrolling** — Rows fade in once, not repeatedly.

### 🎨 Design
- **Settings redesign** — One header, text and icon style throughout.
- **Settings hero overview** — Installer, update interval and optimization shortcuts.
- **Smoother navigation** — No layout jumps between settings tabs.
- **Swipe actions** — Haptic stages and clear threshold on app rows.
- **Progress polish** — Smoother waves, spinners and finishing animations.

### 🐛 Fixed
- **Dhizuku mix-up** — No longer mistaken for Shizuku+.
- **Shizuku+ updates** — No more "App not found" failures.
- **Downgrade alerts** — Fewer fake updates from extra version labels.
- **Release dates** — Settle ambiguous version comparisons.
- **Backup tokens** — Excluded unless credentials are included.
- **Crash hardening** — Safer parsing, fewer leaks and crashes.

### 🔧 Other
- **Diagnostics tools** — Play Store, network and multi-user checks.
- **Online database** — Optional quota-free app registry lookups.

---

## [1.7.3-p11] — 2026-10-30

### ⚡ Faster
- **Faster large checks** — Spread across sources, saved in batches.
- **Rate-limit fallback** — Remaining GitHub apps use the feed.
- **Failing app backoff** — Failed checks wait one interval.
- **Smoother progress** — Gliding bar, live "updates found" pill.

### 🎨 Design
- **App font everywhere** — Buttons, dialogs, chips, navigation bar.
- **Matching dialog shapes** — Pickers follow your corner radius.
- **Tablet changelog width** — Matches Settings on wide screens.
- **Theme labels** — No more cut-off names.
- **More translations** — Plus Features sheet, token check.

### 🐛 Fixed
- **Skipped apps** — Excluded categories and disabled apps skipped.

---

## [1.7.3-p1] — 2026-10-27

### ✨ New
- **Upstream 1.7.3 parity** — All upstream features and fixes included.
- **Version trimming regex** — Global fallback to clean version strings.
- **Tag editing** — From app menus and Add/Edit App.
- **Store source updates** — Samsung, Vivo, Huawei, Tencent improved.
- **Market links** — Handles market:// store URLs.
- **Greek translation** — Full Greek strings added.

### 🎨 Design
- **Settings transitions** — Smoother motion, expressive headers.
- **Home tile polish** — Badges and versions no longer overlap.

### 🐛 Fixed
- **Icon cache** — Resilient to corrupt or missing icons.
- **F-Droid ABI filter** — Single-architecture assets handled.
- **GitHub drafts** — Draft releases, RuStore downloads fixed.
- **Dialog crash** — Fixed when dismissing dialogs.

---

## [1.7.1-p4] — 2026-10-19

### 🔄 Upstream 1.7.0 & 1.7.1 Full Feature Parity
- **Complete Upstream Integration** — Merged and verified all upstream features and bugfixes across 148 commits between v1.6.17 and v1.7.1.
- **Update Health Dashboard** — Dedicated Update Health page tracking stale or broken sources, consecutive check failures, and per-app health alerts.
- **Disable Apps Without Removing** — Toggle to disable specific apps without deleting them, keeping their records and settings while skipping updates.
- **Category Exclusions** — Exclude chosen categories from manual and background update checks.
- **Offline Placeholder App Support** — Ability to save apps even when initial network checks fail, verifying and completing metadata later.
- **Tri-State Background Guards** — Fine-grained independent toggles for update checks and background installs on Wi-Fi and while charging.
- **Samsung Galaxy Store Complete Overhaul** — Official endpoints, regional ODS downloads, China CSC MCC/MNC network-code derivation, and rate limit bounds.
- **APKMirror Batched Checks & Scoped Scraping** — Batched API checks and scoped scraping to drastically reduce request volume.
- **F-Droid Nativecode Architecture Filtering** — Multi-architecture support using page nativecode metadata with device ABI preference ordering and universal fallbacks.
- **HTML Release Date Extraction** — Scoped HTML release-date extraction to the selected APK container block.
- **Shizuku / Dhizuku Backend Selection** — Added backend selection (`auto`, `shizuku`, `dhizuku`), transient binder retries, and bounded install timeouts to prevent batch update hangs.
- **MediaStore TV Storage & Exports** — Added MediaStore-backed `Downloads/Obtainium/` destination for TVs without document pickers, import conflict warnings, and primary-volume external cache selection.
- **Accessibility & Translations** — TalkBack accessibility semantics, added Bengali (bn) translation, and updated English strings across all 32 locales.

---

## [1.7.1-p2] — 2026-10-18

### 🛡️ Stability, Security & Robustness Pass
- **Zero App Deletion on Broken Source** — Apps whose sources cannot be matched or temporarily fail (e.g. Google Play Native without a token) are preserved along with their APKs rather than being accidentally deleted.
- **Export & Settings NaN Crash Guard** — Added complete validation guards against NaN and Infinity across all JSON serialization, export, and settings storage paths to eliminate startup and export crashes.
- **Hardened File Sharing & PMS Install Locks** — FileProvider authorities and installation commit locks now enforce timeouts and session abandonment to eliminate installation lockups and conflicts.
- **Authenticated Backup Encryption** — Credentials are fully excluded from standard backups, Forgejo tokens are secured, and backup encryption utilizes authenticated keystore hashing.
- **Faster Background Update Checks** — Shared F-Droid repository indexes across checks rather than re-downloading per app; eliminated synchronous APK disk reads; enforced a 90-second timeout per source so stalled sources never hang the background worker.
- **Method Channel & Sentry Reporting** — Android method-channel handlers guarantee a reply to avoid silent IPC hangs, and async background exceptions are properly captured and reported.

### 📱 Restored Expressive Features
- **Expressive App List with Swipe Gestures** — Restored the expressive app row layout with customizable swipe-left/right actions and drag-to-reorder for pinned apps.
- **Native Google Play Source (Opt-in)** — Download apps directly from Google Play when configured with an Aurora dispenser or personal token, with automatic mirror fallback.
- **System Updates Page** — Restored the dedicated System Updates scanner page to audit device packages against available source releases.
- **Material You Dynamic Palette Synchronization** — Surface and tonal color mappings now derive straight from Android's active system wallpaper palette.
- **App Long-Press Launch** — Quickly launch installed apps directly from the Obtainium+ context menu.
- **Undo App Removal** — Tapping remove displays a timed undo action in an M3 snackbar to instantly restore the app.
- **M3E Sort & Filter Sheet** — Restored full modal filter sheet with categories, tags, author, and multi-criteria sorting.
- **Guided Onboarding & Crash Recovery** — Re-enabled first-run guided onboarding and graceful startup crash recovery dialog with triage reporting options.
- **Notification Quiet Hours** — Configured quiet hours now properly silence notification sounds and vibrations.

---

## [1.7.1-p1] — 2026-10-18

### 🎨 Material 3 Expressive & Vivid Primary Theming
- **Vivid Primary Color System** — Navigation indicators, version badges, update pills, active tags, filter chips, and dialog accents now use vibrant primary and primaryContainer tones instead of muted secondary tones.
- **Material 3 Expressive Theme Engine** — Modernized sliders with thick tracks and squircle drag bubbles, squircle corner geometry across cards, bottom sheets, and dialogs.
- **Expanded Palette Presets** — Added Coral, Cosmic, Sakura, Aurora, and Solar curated vibrant color presets across Light, Dark, and AMOLED modes.
- **Shape-Morphing Loading Spinner** — Implemented the Material 3 Expressive morphing progress indicator across all loading states.

### 🌊 Spring Motion & Instant Contact Haptics
- **Physical Spring Motion** — All buttons, chips, and interactive cards bounce on press-release with authentic spring physics and overshoot (Cubic(0.34, 1.56, 0.64, 1.0)).
- **Instant Contact Haptics** — Every interactive tile and button fires a light haptic sensation on initial pointer-down contact rather than waiting for tap completion.
- **Asymmetric Grid Compression** — Grid tiles compress fast (80ms) and spring back smoothly (320ms), giving physical tactile feedback.
- **Double-Tap Bug Fix Sweep** — Eliminated double-action ghost triggers across all toolbar buttons, selection actions, chips, and list tiles.
- **System Accessibility Support** — Fully honors Android's "Remove animations" system setting while preserving tactile haptics.

### 🎛️ Settings Redesign & Usability
- **Settings Density Modes** — Added Comfortable (spacious cards with explanatory subtitles) and Compact (dense 3-column layout) settings density options.
- **Unified Installer Picker** — Replaced fragmented installer toggles with a single radio selector for System, Shizuku, and Root with live status and inline diagnostics.
- **Guided Tab Navigation** — Every settings tab opens with an informative banner and contextual section connectors linking related settings.
- **Permanent Setting Descriptions** — Replaced cryptic long-press tooltips with clear, permanent one-line explanations under all per-app and global settings.
- **Interactive Slider Controls & Morph Badges** — Animated sliders with live shape-morphing badges and notch ticks for intervals, corner radii, and concurrency settings.
- **Floating Island Navigation Dock** — Redesigned floating pill navigation dock with layered frosted glass, ambient depth shadows, and elastic tab switching.

---

## [1.6.17-p11] — 2026-10-08

### ⚡ Bulk Updates, Download Cache & Installer Safety
- **Bulk Update Summary with Cancel All** — Added an active operations summary for batch updates with a one-tap "Cancel All" option.
- **Versioned Download Cache** — APK downloads now use version-aware cache naming to prevent stale file conflicts and ensure split APK integrity.
- **Clearer Root & Installer Diagnostics** — Detailed error reporting for root installer failures with automatic fallback to standard installation prompts.
- **Installer Conflict Prevention** — Improved detection and reporting of package signature and architecture conflicts during installs.
- **State Preservation on Refresh** — Refreshing app lists preserves installed tags, pinned states, and scroll positions.

---

## [1.6.17-p10] — 2026-10-07

### 🐛 Animation Lifecycle Fix
- **Animation Controller Synchronization** — Fixed an issue where repeating AnimationController instances failed to resync correctly in didChangeDependencies, preventing visual glitches during theme switches.

---

## [1.6.17-p9] — 2026-10-06

### 🔧 State Management, Persistence & Light Mode Contrast
- **Provider Rebuild Reliability** — Fixed missed rebuilds across settings components, Discover, Statistics, and App detail views.
- **Provider Initialization** — Ensured AuthProvider, SourceConfigProvider, and PluginProvider are properly initialized with SharedPreferences before app launch so plugin configs persist across restarts.
- **Mounted Guards** — Added safety guards on async context operations and dialog result handlers to prevent framework crashes.
- **Light Mode Surface Contrast** — Standardized inline cards and settings containers on surfaceContainerLow in light mode so content clearly stands out from the page background.
- **Scroll State Preservation** — Added PageStorageKey to all unkeyed ExpansionTile widgets to eliminate scroll position loss and NaN measurement bugs.

---

## [1.6.17-p8] — 2026-10-06

### 🐛 Bug Fixes & Visual Polish
- **Settings Card Contrast** — Improved contrast of settings groups and cards in light mode so they stand out clearly against the page surface.
- **Neutral Update Shadows** — Replaced colored glow halos on pending-update app tiles with subtle, neutral depth shadows.
- **Startup Notification De-duplication** — Fixed startup race condition causing both the What's New sheet and a secondary dialog to appear simultaneously.
- **Changelog Loading Spinner** — Constrained the changelog loading indicator to a balanced size rather than expanding across the modal.
- **Background Check Responsiveness** — Update checks yield briefly between app queries so the UI remains fluid even with large app catalogs.

---

## [1.6.17-p7] — 2026-10-05

### 📄 Metadata & Badge Polish
- **Repository Documentation** — Added live release status, download counters, and star badges to repository documentation.

## [1.6.17-p6] — 2026-10-05

### 🔔 Active Operations Feedback

#### 📊 Progress While Checking for Updates
- The background update-check notification now shows a live counter and progress bar: **"12 / 48 apps checked"** instead of a static "Checking for updates".
- The in-app banner also shows the same counter while a check is running.

#### 📥 More Info While Downloading
- Download notifications now show **download speed** and **time remaining** alongside the progress percentage — e.g. `68% · 3.1 MB/s · 14s left`.
- Install notifications show the **file size** of what was just downloaded.

#### ⏳ Slow Source? You'll Know
- Added a **"Please wait…"** hint under the spinner when adding a new app and the source is slow to respond.

#### 🐛 Bug Fixes
- Fixed shadow effects on app cards bleeding slightly outside rounded corners.
- Corrected blur intensity mismatch making some cards look hazier than intended.
- Install action buttons now clearly distinguish a fresh install from an update.
- Fixed a rendering glitch where the progress counter could show a stale number briefly.

#### 🔧 Reliability
- **Deleted apps are now properly forgotten** from the background retry queue.
- **Rate-limited sources fail faster** — immediate notification instead of silent retries.
- **Background check errors are now logged** instead of silently dropped.
- **Version comparison cache** retains recent entries instead of clearing all at once when full.

---

## [1.6.17-p5] — 2026-10-05

### 🐛 Bug Fixes
- **Card shadow bleeding** — Fixed shadow effects on app cards that were slightly visible outside their rounded corners in certain themes.
- **Blur intensity** — Corrected a sigma mismatch that made some glassmorphic cards look hazier than intended.
- **Install / Update labels** — Action buttons now clearly distinguish a fresh install from an update.

### ⚡ Performance
- **Category & stats widgets** — Reduced unnecessary provider rebuilds when browsing categories or the statistics screen.

---

## [1.6.17-p4] — 2026-10-05

### ⚡ Performance
- **Provider rebuild reduction** — Category filter and statistics widgets no longer trigger full app-list rebuilds on unrelated state changes, improving scroll responsiveness.

---

## [1.6.17-p3] — 2026-10-05

### 🐛 Bug Fixes
- **Crash hardening** — Fixed a rare crash when settings contained NaN-typed values from certain backup-restore import scenarios.
- **Settings persistence** — Closed a gap in safe SharedPreferences reads that could produce a blank settings page after restoring a backup.
- **Icon loading race** — Fixed a rare race condition where icon loading could conflict with concurrent app-list state changes.

---

## [1.6.17-p2] — 2026-10-05

### 🐛 Bug Fixes
- **Settings navigation bar** — Fixed a missing background color on the Settings tab bar that caused transparency glitches in some themes.

---

## [1.6.17-p1] — 2026-10-05

### 🐛 Bug Fixes
- **Locale initialization crash** — Fixed a crash on startup when Material localizations weren't fully initialized on certain device configurations.

---

## [1.6.10-r1 — Major Release] — 2026-10-01

> **Major release.** This milestone brings a complete interface overhaul — Material 3 Expressive theming, one-handed reachability, a floating navigation dock, granular tile customization, and a new Shizuku Turbo installer engine.

### 📱 OneUI Reachability Header
- **Fluid Pull-Down Reachability** — Pull down on your app list to smoothly shift the title into the center and bring interactive content within easy thumb reach.
- **Contextual Status Subtitle** — Live `"18 apps · 3 updates"` status text that fades gracefully with header expansion.

### 🎨 Material 3 Expressive Theming
- **Dynamic Scheme Variants** — Android 16/M3 Expressive color schemes: Tonal Spot, Expressive, Fruit Salad, Rainbow, Vibrant, Fidelity, and Monochrome.
- **Curated Palette Presets & Scale Transitions** — Handcrafted themes designed for high-contrast OLED dark modes with fluid spring curves.

### 🏝️ Floating Navigation Dock & Action Capsule
- **Floating Island Dock** — Optional frosted pill-shaped navigation dock with rounded corners and ambient shadow.
- **Floating Action Capsule** — Frosted install and update capsule that stays accessible on App Detail pages.

### ✨ Granular Card & Tile Styling
- **Pinned App Highlight Borders** — Distinctive accented borders for pinned apps.
- **Category Accent Ribbons** — Vertical color ribbons indicating assigned categories.
- **Expressive Version Pills** — Tonal version pills (`↓ 2.4.0`) replacing classic download buttons.
- **Icon Rim Borders** — Outlines ensuring transparent or white icons remain crisp on all backgrounds.
- **Stadium Pill Filter Chips** — Fully rounded chips on tag and category filter bars.

### ⚡ Shizuku / ShizukuPlus Turbo Engine
- **Fast IPC & Auto Fallback** — High-throughput binder buffering for unattended installs with graceful fallback to the package installer.
- **Device Tuning Hub** — Built-in optimization shortcuts for Samsung, Xiaomi, OnePlus, Vivo, Huawei, Nothing OS, and Transsion.

### 🛡️ Bug Fixes & Stability
- Fixed PageStorage type collision crash in Settings Apps section.
- Fixed back-press null assertion crash in navigation handler.
- Fixed a latent infinite loop in tab switching.
- Restored repository moved warnings in modern tiles.
- Fixed GitHub source badge visibility on dark theme cards.
- Eliminated icon cache thrashing and controller memory leaks.
