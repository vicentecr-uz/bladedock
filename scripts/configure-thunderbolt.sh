#!/usr/bin/env bash
set -euo pipefail

MAC_IP="${1:-10.0.0.1}"
SUBNET="${2:-255.255.255.0}"
MTU="${3:-9000}"

echo "Configuring Thunderbolt Bridge (${MAC_IP} / ${SUBNET}, MTU ${MTU})..."
sudo /usr/sbin/networksetup -setnetworkserviceenabled "Thunderbolt Bridge" on
sudo /usr/sbin/networksetup -setmanual "Thunderbolt Bridge" "$MAC_IP" "$SUBNET"
sudo /usr/sbin/networksetup -setMTU bridge0 "$MTU"

echo "Current Thunderbolt Bridge status:"
/usr/sbin/networksetup -getinfo "Thunderbolt Bridge"
/sbin/ifconfig bridge0 | grep -E "mtu|status:"
