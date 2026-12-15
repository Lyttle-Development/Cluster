#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
source "$SCRIPT_DIR/common.sh"
check_root
load_node_config "${1:-/etc/cluster-node.env}"
source "$SCRIPT_DIR/node-lifecycle.sh"
validate_config
[[ "$ROLE" == server ]] || fatal 'Server role required.'
install_k3s server
