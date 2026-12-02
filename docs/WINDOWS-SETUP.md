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
$smbRule = 'BladeDock SMB (Thunderbolt)'
Get-NetFirewallRule -DisplayName $smbRule -ErrorAction SilentlyContinue | Remove-NetFirewallRule
New-NetFirewallRule -DisplayName $smbRule -Direction Inbound -Action Allow -Protocol TCP -LocalPort 445 -RemoteAddress 10.0.0.1 -Profile Any | Out-Null
Write-Host "Thunderbolt ready on '$($adapter.Name)' at 10.0.0.2/24 (Private profile, SMB allowed from 10.0.0.1)."
```

Leave the default gateway blank so Wi-Fi/Ethernet keeps internet access. The firewall rule allows inbound SMB (TCP `445`) strictly from the Mac's cable IP (`10.0.0.1`) across all Windows firewall profiles, so drive mounting keeps working even if Windows resets the gatewayless `Unidentified network` back to Public — without opening SMB on Wi-Fi.

> Running `Set-NetConnectionProfile` resets the adapter's firewall state and will briefly drop an active Moonlight stream; reconnect afterward.

The script stops unless it finds exactly one connected adapter with "Thunderbolt" or "USB4" in its name or description. If it finds none, the PC's port may not support host-to-host networking. If yours is named differently or there are several, set it by hand: **Settings → Network & internet → Advanced network settings**, pick the adapter that appears when the cable is plugged in, and set IPv4 to manual with address `10.0.0.2`, mask `255.255.255.0` and no gateway. Then set that network's profile to **Private**.

Quick check from the Mac (optional): `ping -c 3 10.0.0.2` gets replies. Windows may block ping even when the link is fine.

## 3. Install Apollo on Windows

1. Download the latest Windows installer from [ClassicOldSong/Apollo Releases](https://github.com/ClassicOldSong/Apollo/releases).
2. Install Apollo with its bundled **Virtual Display Driver** enabled.
3. Open Apollo's web UI (`https://localhost:47990`), create a local login, and confirm:
   - Under **Applications → Desktop**: **Always create Virtual Display** enabled, so the stream matches the resolution and refresh rate BladeDock asks for. Which screens stay on while docked is up to Windows display settings.
   - Leave the encoder on automatic. If you need to override it, use **Configuration → Advanced → Force a Specific Encoder**; a hardware encoder must belong to the GPU the display is connected to.

## 4. Pair once

1. On the Mac, open **BladeDock → Settings → Razer Setup** and click **Start Pairing** (note the 4-digit PIN).
2. On the PC, open Apollo (`https://localhost:47990/pin`), enter the PIN, and click **Send**.

After pairing once, plugging in the cable opens the Windows desktop on your Mac if **Auto-launch on Cable Plug-in** is on; otherwise click **Connect**.

## 5. Optional: Clipboard sync (text, images, and files)

1. On the Mac, open **BladeDock → Settings → Razer Setup → 5. Clipboard Sync** and click **Copy PowerShell**.
2. Paste and run it in a normal PowerShell window on the PC (no Administrator required).

It compiles a small silent background helper using Windows' built-in `.NET` compiler, adds it to login startup, and connects over `10.0.0.1:47999` whenever the cable is plugged in.

## 6. Optional: Share a drive over the cable

Step 2 already opens Windows Firewall TCP `445` strictly to `10.0.0.1`. No files are exposed until you create a share.

1. On the PC, open **PowerShell as Administrator** and create a share for the drive or folder you want to mount (creating a share does **not** rename the drive in Windows; it only sets the network share name Finder sees):
   ```powershell
   # Check drive letters first if unsure:
   Get-Volume | Select-Object DriveLetter, FileSystemLabel, Size

   # Share C:\ as "Blade2TB" for your Windows user only:
   New-SmbShare -Name 'Blade2TB' -Path 'C:\' -FullAccess "$env:USERDOMAIN\$env:USERNAME"
   ```
   (Or use **Properties → Sharing → Advanced Sharing** in File Explorer.)
2. If you skipped the Step 2 script or configured the IP manually, also allow SMB from the Mac's cable IP:
   ```powershell
   New-NetFirewallRule -DisplayName 'BladeDock SMB (Thunderbolt)' -Direction Inbound -Action Allow -Protocol TCP -LocalPort 445 -RemoteAddress 10.0.0.1 -Profile Any
   ```
3. On the Mac, set the same share name in **BladeDock → General → Storage → SMB Share Name** (default: `Blade2TB`; names with spaces are supported).
4. Click **Mount 2 TB Drive** in the menu-bar panel to mount `smb://<PC cable IP>/<share name>` in Finder. Sign in as **Registered User** with your Windows account username and **password** (macOS SMB does not accept a Windows Hello PIN).

## 7. Optional: Remote access while away

1. Install [Tailscale](https://tailscale.com/download/windows) on both the PC and the Mac and sign both in to the same tailnet.
2. Set Windows power settings on AC power so the PC never sleeps when plugged in (`Lid close action → Do nothing` if keeping it closed, or leave open slightly for cooling).
3. Paste the PC's Tailscale IP/hostname into **BladeDock → General → Connection → Remote / Tailscale Host** and leave **Route** on **Auto (Cable → Remote)**. BladeDock then uses Thunderbolt when plugged in and Tailscale when away.
