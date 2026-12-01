# Razer Blade 15 Setup (Windows 11 Pro)

Takes ~5 minutes once the Razer Blade 15 is booted.

## 1. Connect the cable

Plug a certified **Thunderbolt 3 or 4 cable** directly between a Thunderbolt port on the MacBook Pro and the Thunderbolt USB-C port on the Early 2021 Razer Blade 15.

> Plain USB-C charging/data cables will not create a Thunderbolt Bridge link.

## 2. Configure the Razer static IP (`10.0.0.2`)

Open **PowerShell as Administrator** on the Razer Blade 15 and run (also copyable from BladeDock → **Settings → Razer Setup → Copy PowerShell**):

```powershell
$ErrorActionPreference = 'Stop'
$adapters = @(Get-NetAdapter | Where-Object { $_.Status -eq 'Up' -and ($_.InterfaceDescription -match 'USB4|Thunderbolt' -or $_.Name -match 'Thunderbolt|USB4') })
if ($adapters.Count -ne 1) {
    throw "Expected 1 connected Thunderbolt/USB4 adapter, found $($adapters.Count). Plug in the cable directly and re-run."
}
$adapter = $adapters[0]
Set-NetIPInterface -InterfaceIndex $adapter.ifIndex -AddressFamily IPv4 -Dhcp Disabled
Get-NetIPAddress -InterfaceIndex $adapter.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue | Remove-NetIPAddress -Confirm:$false
New-NetIPAddress -InterfaceIndex $adapter.ifIndex -AddressFamily IPv4 -IPAddress 10.0.0.2 -PrefixLength 24 | Out-Null
Set-NetConnectionProfile -InterfaceIndex $adapter.ifIndex -NetworkCategory Private
Write-Host "Thunderbolt ready on '$($adapter.Name)' at 10.0.0.2/24 (Private profile)."
```

Leave the default gateway blank so Wi-Fi/Ethernet keeps internet access.

Quick check from the Mac (optional): `ping -c 3 10.0.0.2` should return <1 ms.

## 3. Install Apollo on Windows

1. Download the latest Windows installer from [ClassicOldSong/Apollo Releases](https://github.com/ClassicOldSong/Apollo/releases).
2. Install Apollo with its bundled **Virtual Display Driver** enabled.
3. Open Apollo's web UI (`https://localhost:47990`), create a local login, and confirm:
   - Under **Configuration → Audio/Video**: NVIDIA NVENC encoder selected.
   - Under **Applications → Desktop**: **Always use Virtual Display** enabled (turns off the Razer's built-in screen while docked and matches your Mac window's exact resolution and 120 Hz refresh rate).

## 4. Pair once

1. On the Mac, open **BladeDock → Settings → Razer Setup** and click **Start Pairing** (note the 4-digit PIN).
2. On the Razer, open Apollo (`https://localhost:47990/pin`), enter the PIN, and click **Send**.

After pairing once, plugging in the Thunderbolt cable auto-launches the floating Windows window on your Mac.

## 5. Optional: Share the 2 TB drive over Thunderbolt

1. On the Razer, share a folder (or drive root) named `Blade2TB` via **Properties → Sharing → Advanced Sharing**.
2. On the Mac, click **BladeDock → Mount 2 TB Drive** to mount `smb://10.0.0.2/Blade2TB` in Finder at multi-gigabit speeds.

## 6. Phase 2: Remote access while away

1. Install [Tailscale](https://tailscale.com/download/windows) on the Razer Blade 15 and sign in with the same account as your Mac.
2. Set Windows power settings on AC power so the Razer never sleeps when plugged in (`Lid close action → Do nothing` if keeping it closed, or leave open slightly for cooling).
3. Paste the Razer's Tailscale IP/hostname into **BladeDock → Settings → General → Remote / Tailscale Host**. BladeDock automatically uses Thunderbolt when plugged in and Tailscale when away.
