# BladeDock

Native macOS menu-bar companion app for docking an Early 2021 Razer Blade 15 (Windows 11 Pro) to a MacBook Pro over a single Thunderbolt cable.

## Architecture

- **Transport:** IP-over-Thunderbolt (`Thunderbolt Bridge` / `bridge0`, `10.0.0.1` Mac ↔ `10.0.0.2` Razer, MTU `1500`, 10–20 Gbps, <1 ms), with automatic fallback to Tailscale when away.
- **Display & Input Pipe:** [Apollo](https://github.com/ClassicOldSong/Apollo) (Windows virtual display + NVENC encoder) + [Moonlight](https://moonlight-stream.org/) (`6.2.0` CLI client, floating window or borderless Retina, up to 120 Hz + YUV 4:4:4).
- **macOS Glue Layer (`BladeDock.app`):**
  - Compact startup control/settings window (closes quietly into the menu bar) + `MenuBarExtra` quick controls.
  - Detects cable plug-in via `bridge0`-bound probing (`IP_BOUND_IF`) and auto-launches/focuses Moonlight.
  - Per-window `CGEventTap` keymap engine scoped strictly to Moonlight (`Razer Physical`, `Mac Shortcuts`, `Direct Passthrough`, `⌘Q` guard, macOS `⌘Tab` / `⌘Space` escape hatches, custom per-key overrides) + idempotent Snap-Out keybind (`⌃⌥Esc` default).
  - One-click Thunderbolt Bridge configuration (`10.0.0.1`, MTU `1500`) via macOS native admin prompt.
  - One-click Finder mount for the Razer's 2 TB SSD over SMB (`smb://10.0.0.2/Blade2TB`).

## Build & Install

```bash
# Run unit tests
swift test

# Build and install /Applications/BladeDock.app
./scripts/build-app.sh
```

## Razer Side Setup

See [`docs/WINDOWS-SETUP.md`](docs/WINDOWS-SETUP.md) for the 5-minute Windows setup checklist.
