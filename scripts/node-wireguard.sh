#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
source "$SCRIPT_DIR/common.sh"
check_root
load_node_config "${1:-/etc/cluster-node.env}"
source "$SCRIPT_DIR/node-lifecycle.sh"
validate_config
[[ ! -e /etc/wireguard/wg0.conf ]] || fatal 'Existing wg0 configuration: refusing to overwrite.'
install -d -m 700 /etc/wireguard
install -m 600 "$WG_CONFIG" /etc/wireguard/wg0.conf
wg-quick strip wg0 >/dev/null
systemctl enable --now wg-quick@wg0
ip -4 address show dev wg0 | grep -Fq "inet ${NODE_IP}/" || fatal 'WireGuard address is not present.'
