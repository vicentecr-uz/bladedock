# Windows PC Setup

Takes about 5 minutes. Written for Windows 11; "the PC" below is the Windows machine you want to use from your Mac.

## 1. Connect the cable

Plug a certified **Thunderbolt 3 or 4 cable** directly between a Thunderbolt port on the Mac and a Thunderbolt or USB4 port on the PC.

> Plain USB-C charging/data cables will not create a Thunderbolt Bridge link.

## 2. Give the PC a static IP (`10.0.0.2`)

Open **PowerShell as Administrator** on the PC with the cable plugged in and run (also copyable from BladeDock → **Settings → Razer Setup → Copy PowerShell**):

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
   - Under **Configuration → Audio/Video**: a hardware encoder is selected (NVENC on NVIDIA, AMF on AMD, Quick Sync on Intel).
   - Under **Applications → Desktop**: **Always use Virtual Display** enabled (turns off the PC's built-in screen while docked and matches the resolution and refresh rate BladeDock asks for).

## 4. Pair once

1. On the Mac, open **BladeDock → Settings → Razer Setup** and click **Start Pairing** (note the 4-digit PIN).
2. On the PC, open Apollo (`https://localhost:47990/pin`), enter the PIN, and click **Send**.

After pairing once, plugging in the cable opens the Windows desktop on your Mac if **Auto-launch on Cable Plug-in** is on; otherwise click **Connect**.

## 5. Optional: Share a drive over the cable

1. On the PC, share a folder or drive root via **Properties → Sharing → Advanced Sharing** and note the share name.
2. On the Mac, enter that name in **BladeDock → General → Storage → SMB Share Name** (the default is `Blade2TB`).
3. Click **Mount 2 TB Drive** in the menu-bar panel to mount `smb://10.0.0.2/<share name>` in Finder.

## 6. Optional: Remote access while away

1. Install [Tailscale](https://tailscale.com/download/windows) on the PC and sign in with the same account as your Mac.
2. Set Windows power settings on AC power so the PC never sleeps when plugged in (`Lid close action → Do nothing` if keeping it closed, or leave open slightly for cooling).
3. Paste the PC's Tailscale IP/hostname into **BladeDock → Settings → General → Remote / Tailscale Host**. BladeDock automatically uses Thunderbolt when plugged in and Tailscale when away.
