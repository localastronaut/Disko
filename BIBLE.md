# THE SCOPE BIBLE

**What it is.** A native macOS menu-bar utility for performance and system health: a quiet icon with small load bars, a compact dashboard of live metrics, and a storage-first view of where the disk actually went. Battery and power draw, CPU and GPU, memory pressure, network destinations, thermal state — without opening Activity Monitor.

**Where it lives.** Repo `sandiegotech/Scope`. Swift Package Manager, macOS only. Part of **SDIT Tools** — free, open source, MIT, no accounts, no feed, no algorithm.

---

## I. THE LAWS

### I-a. The tool that watches the machine must not become the thing slowing it down

This is the whole reason Scope exists and the test every feature faces. A monitor that costs measurable CPU has defeated itself. Sampling intervals, live charts, and any new probe are judged against this before they are judged against usefulness.

### I-b. The menu bar shows shape, not numbers

The menu bar item is the Scope disk mark with **visual load bars** — deliberately not a changing number. A number in the menu bar demands to be read; a bar can be understood in peripheral vision. Detail belongs in the popover, which is opened on purpose.

### I-c. Storage is a first-class view, not a tab

"Where did my disk go" is the question people actually open this kind of tool to answer, so the dashboard treats storage as a primary view rather than an afterthought behind CPU and memory graphs.

### I-d. It was Disko until it wasn't (2026-06)

The app shipped its early builds as **Disko** and was renamed to **Scope** along with the SDIT Tools naming pass. Old references in issues, screenshots, and build scripts may still say Disko; the product name is Scope and the target is `Scope`.

---

## II. HOW IT RUNS

Run from source in under a minute — there is no Xcode project, it is a Swift package:

```bash
swift run Scope
```

Build a local app bundle:

```bash
./scripts/build-app.sh
open Build/Scope.app
```

Regenerate the icon:

```bash
swift scripts/make-icon.swift
iconutil -c icns Support/Scope.iconset -o Support/Scope.icns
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
