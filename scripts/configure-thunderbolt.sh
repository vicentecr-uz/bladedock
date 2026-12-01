#!/usr/bin/env bash
set -euo pipefail

MAC_IP="${1:-10.0.0.1}"
SUBNET="${2:-255.255.255.0}"
MTU="${3:-1500}"

echo "Configuring Thunderbolt Bridge (${MAC_IP} / ${SUBNET}, MTU ${MTU})..."
sudo /usr/sbin/networksetup -setnetworkserviceenabled "Thunderbolt Bridge" on
sudo /usr/sbin/networksetup -setmanual "Thunderbolt Bridge" "$MAC_IP" "$SUBNET"

# macOS networksetup -setMTU rejects bridge0; apply MTU to bridge members and bridge0 via ifconfig.
for member in $(/sbin/ifconfig bridge0 | /usr/bin/awk '/member:/ {print $2}'); do
  sudo /sbin/ifconfig "$member" mtu "$MTU"
done
sudo /sbin/ifconfig bridge0 mtu "$MTU"

if ! /sbin/ifconfig bridge0 | /usr/bin/grep -q "mtu ${MTU}"; then
  echo "Error: bridge0 MTU did not update to ${MTU}." >&2
  exit 1
fi

echo "Current Thunderbolt Bridge status:"
/usr/sbin/networksetup -getinfo "Thunderbolt Bridge"
/sbin/ifconfig bridge0 | grep -E "mtu|status:"
