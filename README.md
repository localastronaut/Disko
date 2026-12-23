# Disko

**Performance & System Health for macOS**

Disko is a lightweight, native menu-bar utility: a quiet icon with small load bars, a
compact dashboard of live system metrics, and a storage-first view of where your disk
actually went. Battery and power draw, CPU and GPU, memory pressure, network
destinations, and thermal state — without opening Activity Monitor, and without the
tool that watches your machine becoming the thing that slows it down.

> A personal project by [Brandon Nelson](https://github.com/localastronaut).
> **Free · Open Source · MIT Licensed · No accounts, no feed, no algorithm.**

Platforms: **macOS**

## Status

Disko is **currently in testing and not yet distributed through the App Store**. It
builds and runs today, and test builds go out to early testers as we polish it toward
release. If you would like to test it, write to
[brandon@sandiegotech.org](mailto:brandon@sandiegotech.org?subject=Disko%20Testing) and
we'll get you set up. Blunt feedback and bug reports are the most useful contribution
at this stage. You can also build and run it from source in under a minute — see below.

## Run it

```sh
swift run Disko
```

The app appears in the macOS menu bar as a quiet Disko icon with small load bars and
opens a compact dashboard for live system metrics.

## Use it as a base

MIT licensed, so you can build your own app on top of it.

1. Fork this repo, or download it as a ZIP from the green Code button.
2. Rename the app to your own.
3. Open the folder with an AI coding tool and tell it what you want to change.

## Build a Local App Bundle

```sh
./scripts/build-app.sh
open Build/Disko.app
```

## Icon

```sh
swift scripts/make-icon.swift
iconutil -c icns Support/Disko.iconset -o Support/Disko.icns
```

## What it shows

- Menu bar item uses the Disko disk mark with visual load bars, not changing numbers.
- Popover dashboard highlights battery/power state, top estimated app pull, CPU/GPU
  separation, memory, network, and storage.
- Detail window includes power, storage cleanup candidates, power-impact apps,
  high-memory apps, network links, active TCP destinations, battery health, thermal
  state, power mode, GPU, and system status.
- GitHub Sync tab can read optional `.repo-sync` manifests in a local GitHub folder,
  show clean/changed/ahead/behind status, and fetch or sync tracked work repos.
- Privacy tab runs an on-demand, read-only scan: which apps hold sensitive macOS
  permissions, what is set to run in the background, and how much the AI coding tools
  (Claude Code, Codex) are allowed to do without asking. Reading app permissions needs
  Full Disk Access; nothing the scan finds leaves the Mac. `Disko --privacy-scan` prints
  the same report in a terminal.
- Deep scans are throttled so storage and network discovery do not run every second.
- Public macOS APIs only, so GPU usage is shown as GPU identity/status rather than
  private per-GPU utilization.
- No background services, accounts, onboarding, or heavy setup.

## License

[MIT](LICENSE). © 2026 Brandon Nelson.
