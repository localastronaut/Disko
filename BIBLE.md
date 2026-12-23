# THE DISKO BIBLE

**What it is.** A native macOS menu-bar utility for performance and system health: a quiet icon with small load bars, a compact dashboard of live metrics, and a storage-first view of where the disk actually went. Battery and power draw, CPU and GPU, memory pressure, network destinations, thermal state — without opening Activity Monitor.

**Where it lives.** Repo `localastronaut/Disko`. Swift Package Manager, macOS only. A personal project — free, open source, MIT, no accounts, no feed, no algorithm.

---

## I. THE LAWS

### I-a. The tool that watches the machine must not become the thing slowing it down

This is the whole reason Disko exists and the test every feature faces. A monitor that costs measurable CPU has defeated itself. Sampling intervals, live charts, and any new probe are judged against this before they are judged against usefulness.

### I-b. The menu bar shows shape, not numbers

The menu bar item is the Disko disk mark with **visual load bars** — deliberately not a changing number. A number in the menu bar demands to be read; a bar can be understood in peripheral vision. Detail belongs in the popover, which is opened on purpose.

### I-c. Storage is a first-class view, not a tab

"Where did my disk go" is the question people actually open this kind of tool to answer, so the dashboard treats storage as a primary view rather than an afterthought behind CPU and memory graphs.

### I-d. It is Disko again (2026-12)

The app shipped its early builds as **Disko**, was renamed to **Scope** in June 2026 along with the SDIT Tools naming pass, and went back to **Disko** in December 2026 once it became a personal project. The product name is Disko and the target is `Disko`. A few things still say Scope on purpose: the saved-settings keys (`scope.network.*`, `scope_battery_sessions_v1`), so existing data carries over, and the `ScopeNotary` keychain profile and `Scope Developer ID` certificate name used by the release scripts, which already exist under those names.

---

## II. HOW IT RUNS

Run from source in under a minute — there is no Xcode project, it is a Swift package:

```bash
swift run Disko
```

Build a local app bundle:

```bash
./scripts/build-app.sh
open Build/Disko.app
```

Regenerate the icon:

```bash
swift scripts/make-icon.swift
iconutil -c icns Support/Disko.iconset -o Support/Disko.icns
```

```
Package.swift    the manifest — this is a SwiftPM package, not an .xcodeproj
Sources/         the app
Support/         icon set and .icns
scripts/         build-app.sh, make-icon.swift, release tooling
Build/           local bundle output
```

---

## III. WHERE IT IS

**In testing, not distributed through the App Store.** Version 1.0.0, with Developer ID release tooling in place for signed distribution outside the store. Test builds go out by request to `brandon@sandiegotech.org`.

The Network tab gained data totals and an on-demand speed test; the most recent work was on the system monitor views, GitHub sync, and the app icon.

Open: distribution channel isn't settled — Developer ID tooling exists but no release has gone out, and there is no update mechanism.
