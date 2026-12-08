# BladeDock

Use a Windows laptop from your Mac over a single Thunderbolt cable. Windows runs on the PC's own hardware and shows up as a floating window (or full screen) on the Mac, driven by the Mac's keyboard and trackpad.

BladeDock is a small macOS menu-bar app that glues together two existing tools:

- [Apollo](https://github.com/ClassicOldSong/Apollo) on Windows captures a virtual display and encodes it.
- [Moonlight](https://moonlight-stream.org/) on the Mac decodes and shows it.

BladeDock adds what is missing between them:

- Detects the cable and can launch the stream as soon as it is plugged in.
- Configures the Mac's Thunderbolt Bridge with one click.
- Remaps the Mac keyboard to a Windows layout, only while the Moonlight window is focused.
- Syncs clipboard (text, images, and files) bidirectionally over the Thunderbolt cable.
- Falls back to a remote host (for example over Tailscale) when the cable is not connected.
- Mounts a Windows share in Finder over the cable.

It was built for a Razer Blade 15, so the interface says "Razer" in a few places. Nothing in it is Razer-specific: it should work with any Windows PC whose Thunderbolt or USB4 port supports host-to-host networking, but only the Blade 15 has been tested.

## What you need

| | |
|---|---|
| Mac | Thunderbolt port, macOS 14 or later, Xcode command line tools with Swift 6 |
| Windows PC | Thunderbolt 3/4 or USB4 port that supports host-to-host networking (a network adapter appears in Windows when the Mac is connected), Windows 10 or 11, a GPU with a hardware video encoder |
| Cable | A certified Thunderbolt 3 or 4 cable. A plain USB-C cable will not create the network link |
| Mac software | [Moonlight](https://moonlight-stream.org/) installed at `/Applications/Moonlight.app` (tested with 6.2.0) |
| Windows software | [Apollo](https://github.com/ClassicOldSong/Apollo/releases) |

## Setup

### 1. Build and install BladeDock

```bash
git clone https://github.com/vicentecr-uz/bladedock.git
cd bladedock
./scripts/build-app.sh
```

This builds a release binary, packages it as `/Applications/BladeDock.app` and signs it. It uses your Apple Development certificate if you have one and ad-hoc signing otherwise. With ad-hoc signing macOS forgets the Accessibility permission after every rebuild, so you grant it again each time.

Pass `--restart` to quit and relaunch BladeDock after rebuilding, or pass a directory to install somewhere else: `./scripts/build-app.sh ~/Applications`.

### 2. Configure the Mac

Open BladeDock and go to **General → System Status**:

1. **Thunderbolt Bridge → Configure.** Sets the Mac's Thunderbolt Bridge to `10.0.0.1/24` after an admin prompt. If you prefer the terminal, run `./scripts/configure-thunderbolt.sh`.
2. **Accessibility (Keymap) → Grant.** Needed for the keyboard remapping. Skip it if you do not want remapping.

### 3. Configure the Windows PC

Follow [`docs/WINDOWS-SETUP.md`](docs/WINDOWS-SETUP.md): give the PC's Thunderbolt adapter the address `10.0.0.2`, install Apollo and pair it with the Mac once.

### 4. Connect

Plug in the cable. The status changes from **Waiting for Cable** to **Connected via Thunderbolt** and, because **Auto-launch on Cable Plug-in** is on by default, the Windows desktop opens. If you turned that off, click **Connect**.

Press `⌃⌥Esc` to hand the keyboard back to macOS without closing the stream.

## Using different addresses

`10.0.0.1` (Mac) and `10.0.0.2` (PC) are defaults. If they clash with your network, change **Mac Cable IP** and **Razer Cable IP** under **General → Connection** before step 2, then use **Razer Setup → Copy PowerShell** to get the Windows script with your addresses filled in.

## Automatic resolution

The default **Automatic** resolution sizes the stream to the shape of the Mac's main screen when it connects (2560 wide, for example 2560×1600 on a MacBook or 2560×1440 on a 16:9 monitor).

Stock Moonlight cannot change resolution during a stream, so moving it full screen onto a screen with a different shape leaves black bars. To have the stream re-fit itself, install the patched Moonlight:

```bash
brew install qt
scripts/build-moonlight.sh
```

This builds Moonlight 6.2.0 with [`patches/moonlight-auto-fullscreen-resolution.patch`](patches/moonlight-auto-fullscreen-resolution.patch) and replaces `/Applications/Moonlight.app`. When the stream goes full screen on a differently shaped screen, it restarts inside the same window at the matching resolution; expect a few seconds of black. The host quits and relaunches the app to resize its display, so Windows may rearrange open windows. The patch is a change to Moonlight and is covered by Moonlight's GPLv3 licence.

## Keyboard layouts

Under **Keymap → Profile**:

| Profile | Mac `⌃` | Mac `⌥` | Mac `⌘` |
|---|---|---|---|
| Razer Physical | Ctrl | Win | Alt |
| Mac Shortcuts | Win | Alt | Ctrl |
| Direct Passthrough | Ctrl | Alt | Win |

**Razer Physical** matches the bottom row of a typical Windows laptop key for key. **Mac Shortcuts** keeps muscle memory: `⌘C` sends `Ctrl+C`. You can add single-key remaps on the same tab.

## Troubleshooting

- **Stuck on "Waiting for Cable".** BladeDock needs a TCP connection to Apollo (port `47989` or `47984`) over the Thunderbolt Bridge. Check in order, using your PC's cable IP if you changed it:
  1. `ifconfig bridge0` shows `status: active` and your Mac cable IP. If not, the cable or the Mac bridge is the problem.
  2. `route -n get 10.0.0.2` shows `interface: bridge0`. If it shows Wi-Fi or a VPN, that route is winning: the bridge has no address in the subnet, or another network or VPN overlaps `10.0.0.x`. Pick different cable addresses if so.
  3. `nc -z -G 2 10.0.0.2 47989` or `nc -z -G 2 10.0.0.2 47984` succeeds (either is enough). If neither does, the Windows static IP is wrong, Apollo is not running, or the Windows firewall is blocking Apollo on that network.
  4. If you just rebuilt `/Applications/BladeDock.app` while BladeDock was already running, quit and reopen BladeDock (or run `./scripts/build-app.sh --restart`) — macOS Local Network privacy blocks outgoing probes from a running process whose on-disk bundle was replaced.
- **"Thunderbolt Bridge Off".** The network service is disabled. Use **Configure**, or enable *Thunderbolt Bridge* in System Settings → Network.
- **Moonlight shows as missing.** BladeDock only looks in `/Applications/Moonlight.app`.
- **Keys are not remapped.** Check that Accessibility is granted and that **Keymap → Active While Moonlight Is Focused** is on.

## Development

```bash
scripts/check
```

Builds with warnings as errors and runs the tests. The pre-push hook runs it too.

## License

[MIT](LICENSE)
