#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
source "$SCRIPT_DIR/common.sh"
check_root
load_node_config "${1:-/etc/cluster-node.env}"
source "$SCRIPT_DIR/node-lifecycle.sh"
validate_config
check_firewall_clean
ufw default deny incoming
ufw default deny routed
ufw default allow outgoing
IFS=, read -r -a sources <<< "$SSH_ALLOWLIST"
for source in "${sources[@]}"; do ufw allow proto tcp from "$source" to any port "$SSH_PORT" comment 'cluster SSH'; done
IFS=, read -r -a sources <<< "$WG_PUBLIC_ALLOWLIST"
for source in "${sources[@]}"; do ufw allow proto udp from "$source" to any port "$WG_PORT" comment 'cluster WireGuard'; done
IFS=, read -r -a nodes <<< "$WG_NODE_IPS"
for node in "${nodes[@]}"; do
    [[ "$node" == "$NODE_IP" ]] && continue
    ufw allow in on wg0 from "$node" comment 'cluster node mesh'
done
IFS=, read -r -a admins <<< "$WG_ADMIN_IPS"
for admin in "${admins[@]}"; do
    ufw allow in on wg0 proto tcp from "$admin" to "$NODE_IP" port "$SSH_PORT" comment 'cluster admin SSH'
    ufw allow in on wg0 proto tcp from "$admin" to "$NODE_IP" port 6443 comment 'cluster admin API'
done
ufw allow in on cni0 comment 'cluster local pods'
ufw allow in on flannel.1 comment 'cluster pod overlay'
ufw route allow in on cni0 comment 'cluster pod forwarding'
ufw route allow in on flannel.1 comment 'cluster overlay forwarding'
ufw route allow out on cni0 comment 'cluster pod forwarding'
ufw route allow out on flannel.1 comment 'cluster overlay forwarding'
# UFW was verified inactive; if activation fails, restore accessibility.
trap 'ufw --force disable >/dev/null || true' ERR
ufw --force enable
trap - ERR
