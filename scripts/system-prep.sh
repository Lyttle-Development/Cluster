#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
source "$SCRIPT_DIR/common.sh"
check_root
check_os
export DEBIAN_FRONTEND=noninteractive
apt-get update </dev/null
apt-get install -y --no-install-recommends ca-certificates curl python3 wireguard-tools ufw iptables kmod unattended-upgrades open-iscsi cryptsetup nfs-common e2fsprogs xfsprogs </dev/null
swapoff -a
# Preserve unrelated fstab entries and comments.
sed -i -E '/^[[:space:]]*#/! { /^[[:space:]]*[^[:space:]]+[[:space:]]+[^[:space:]]+[[:space:]]+swap[[:space:]]/ s/^/# cluster-disabled: /; }' /etc/fstab
modprobe br_netfilter
modprobe overlay
modprobe wireguard
modprobe dm_crypt
systemctl enable --now iscsid
systemctl enable --now unattended-upgrades
systemctl enable --now apt-daily.timer apt-daily-upgrade.timer
cat > /etc/apt/apt.conf.d/20auto-upgrades <<'APT'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
APT
printf '%s\n' overlay br_netfilter wireguard dm_crypt > /etc/modules-load.d/cluster-k3s.conf
cat > /etc/sysctl.d/99-cluster-k3s.conf <<'SYSCTL'
net.ipv4.ip_forward = 1
net.bridge.bridge-nf-call-iptables = 1
net.bridge.bridge-nf-call-ip6tables = 1
SYSCTL
sysctl -p /etc/sysctl.d/99-cluster-k3s.conf
