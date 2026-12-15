#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$PWD
work="$root/scripts/tests/.node-test-$$"
mkdir -m 700 "$work"
trap 'rm -rf "$work"' EXIT
export WORK="$work" ROOT="$root"

for script in scripts/bootstrap.sh scripts/common.sh scripts/01-system-prep.sh scripts/02-firewall-hardening.sh scripts/03-install-k3s-server.sh scripts/04-install-k3s-agent.sh scripts/node-lifecycle.sh scripts/node-wireguard.sh; do bash -n "$script"; done

# Non-secret deterministic fixture keys; no network or privileged changes are made.
key1=$(printf '%032d' 1 | base64 -w 0)
key2=$(printf '%032d' 2 | base64 -w 0)
key3=$(printf '%032d' 3 | base64 -w 0)
key4=$(printf '%032d' 4 | base64 -w 0)
cat > "$work/wg0.conf" <<CONFIG
[Interface]
Address = 10.77.0.1/32
ListenPort = 51820
PrivateKey = $key1
[Peer]
PublicKey = $key2
AllowedIPs = 10.77.0.2/32
[Peer]
PublicKey = $key3
AllowedIPs = 10.77.0.3/32
[Peer]
PublicKey = $key4
AllowedIPs = 10.77.0.10/32
CONFIG
export ROLE=server SERVER_MODE=init NODE_NAME=node1 NODE_IP=10.77.0.1 WG_CONFIG="$work/wg0.conf"
export WG_NODE_IPS=10.77.0.1,10.77.0.2,10.77.0.3 WG_ADMIN_IPS=10.77.0.10
export WG_PUBLIC_ALLOWLIST=198.51.100.1/32,203.0.113.1/32 SSH_ALLOWLIST=198.51.100.10/32 SSH_PORT=22 SSH_ACCESS_CONFIRMED=yes
export R2_ACCOUNT_ID=0123456789abcdef0123456789abcdef R2_BUCKET=cluster-backups R2_FOLDER=cluster1/etcd
export K3S_VERSION=v1.33.6+k3s1 K3S_TOKEN=0123456789abcdef0123456789abcdef SSH_CONNECTION=
source scripts/common.sh
source scripts/node-lifecycle.sh
# The K3s service must not race kubeconfig generation with a post-start rewrite.
if declare -f install_k3s | grep -Eq 'ExecStartPost|sed .*k3s\.yaml'; then
    echo 'Unexpected kubeconfig post-start rewrite' >&2
    exit 1
fi
# Fixture is under an unprivileged project tree, so only this trust check is mocked.
trusted_file() { [[ -f $1 || $1 == /etc/cluster-node/r2.env ]]; }
cat > "$work/r2.env" <<'CRED'
AWS_ACCESS_KEY_ID=ABCDEFGHIJKLMNOP
AWS_SECRET_ACCESS_KEY=abcdefghijklmnopqrstuvwxyzABCDEF
CRED
validate_r2_credentials "$work/r2.env"
cp "$work/r2.env" "$work/r2-bad.env"
printf 'EXTRA=bad\n' >> "$work/r2-bad.env"
if (validate_r2_credentials "$work/r2-bad.env") >/dev/null 2>&1; then echo 'Unexpected acceptance of unsafe R2 credentials' >&2; exit 1; fi
validate_r2_credentials() { :; }
validate_config
[[ $WG_PORT == 51820 ]]
render_k3s_config server > "$work/server.yaml"
grep -q '^secrets-encryption: true$' "$work/server.yaml"
grep -q '^etcd-s3: true$' "$work/server.yaml"
grep -q '^etcd-snapshot-schedule-cron: "0 \*/12 \* \* \*"$' "$work/server.yaml"
grep -q '^etcd-s3-retention: 42$' "$work/server.yaml"
grep -q '^etcd-s3-region: "auto"$' "$work/server.yaml"
grep -q '^cluster-init: true$' "$work/server.yaml"
grep -q '^bind-address: "10.77.0.1"$' "$work/server.yaml"
grep -q '^  - "nodeport-addresses=10.77.0.1/32"$' "$work/server.yaml"
if grep -q '^server:' "$work/server.yaml"; then echo 'Unexpected server on initial node' >&2; exit 1; fi
export SERVER_MODE=join K3S_SERVER_URL=https://10.77.0.2:6443
printf -v hash '%064d' 0
export K3S_TOKEN="K10${hash}::server:0123456789abcdef0123456789abcdef"
validate_config
render_k3s_config server > "$work/join.yaml"
grep -q '^server: "https://10.77.0.2:6443"$' "$work/join.yaml"
if grep -q cluster-init "$work/join.yaml"; then echo 'Unexpected cluster-init on joiner' >&2; exit 1; fi
export ROLE=agent
render_k3s_config agent > "$work/agent.yaml"
if grep -q 'bind-address\|cluster-init' "$work/agent.yaml"; then echo 'Unexpected server option on agent' >&2; exit 1; fi
grep -q '^server:' "$work/agent.yaml"
grep -q '^flannel-iface: "wg0"$' "$work/agent.yaml"
if grep -q '^etcd-s3' "$work/agent.yaml"; then echo 'Unexpected S3 option on agent' >&2; exit 1; fi

expect_fail() { if ( "$@" ) > /dev/null 2>&1; then echo "Expected failure: $*" >&2; exit 1; fi; }
export ROLE=server SERVER_MODE=init
export SSH_CONNECTION='203.0.113.4 3333 10.77.0.1 22'
expect_fail validate_config
export SSH_CONNECTION='' SSH_ALLOWLIST=0.0.0.0/0
expect_fail validate_config
export SSH_ALLOWLIST=198.51.100.10/32
export SERVER_MODE=join K3S_TOKEN=short
expect_fail validate_config
export K3S_TOKEN="K10${hash}::server:0123456789abcdef0123456789abcdef" K3S_SERVER_URL=https://8.8.8.8:6443
expect_fail validate_config
export SERVER_MODE=init K3S_SERVER_URL=
export K3S_VERSION=v1.32.5+k3s1
expect_fail validate_config
export K3S_VERSION=v1.33.6+k3s1 R2_ACCOUNT_ID=bad
expect_fail validate_config
export R2_ACCOUNT_ID=0123456789abcdef0123456789abcdef R2_FOLDER=../bad
expect_fail validate_config
export R2_FOLDER=cluster1/etcd
sed -i 's@10.77.0.3/32@0.0.0.0/0@' "$work/wg0.conf"
expect_fail validate_config

mkdir "$work/bin"
cat > "$work/bin/ufw" <<'MOCK'
#!/usr/bin/env bash
if [[ "$1" == status ]]; then echo "Status: ${MOCK_UFW_STATUS:-inactive}"; else printf '%s\n' "${MOCK_UFW_RULES:-Added user rules (see 'ufw status' for running firewall):}"; fi
MOCK
chmod +x "$work/bin/ufw"
export PATH="$work/bin:$PATH"
check_firewall_clean
export MOCK_UFW_STATUS=active
expect_fail check_firewall_clean
export MOCK_UFW_STATUS=inactive MOCK_UFW_RULES='ufw allow 6443/tcp'
expect_fail check_firewall_clean
# Exercise the real firewall rule construction against an isolated fake UFW.
mkdir "$work/firewall"
cp scripts/02-firewall-hardening.sh "$work/firewall/"
cat > "$work/firewall/common.sh" <<'MOCK'
check_root() { :; }
load_node_config() { :; }
MOCK
cat > "$work/firewall/node-lifecycle.sh" <<'MOCK'
validate_config() { WG_PORT=51820; }
check_firewall_clean() { :; }
MOCK
cat > "$work/bin/ufw" <<'MOCK'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$WORK/ufw.log"
MOCK
chmod +x "$work/bin/ufw"
export WG_NODE_IPS=10.77.0.1,10.77.0.2,10.77.0.3 WG_ADMIN_IPS=10.77.0.10
export WG_PUBLIC_ALLOWLIST=198.51.100.1/32,203.0.113.1/32 SSH_ALLOWLIST=198.51.100.10/32
bash "$work/firewall/02-firewall-hardening.sh" ignored
 grep -Fxq 'allow proto tcp from 198.51.100.10/32 to any port 22 comment cluster SSH' "$work/ufw.log"
grep -Fxq 'allow proto udp from 198.51.100.1/32 to any port 51820 comment cluster WireGuard' "$work/ufw.log"
grep -Fxq 'allow in on wg0 proto tcp from 10.77.0.10 to 10.77.0.1 port 6443 comment cluster admin API' "$work/ufw.log"
if grep -Eq '^allow (6443|51820)' "$work/ufw.log"; then echo 'Unexpected unrestricted rule' >&2; exit 1; fi
grep -Fxq 'allow in on wg0 from 10.77.0.2 comment cluster node mesh' "$work/ufw.log"
grep -Fxq 'route allow out on cni0 comment cluster pod forwarding' "$work/ufw.log"
cat > "$work/bin/ip" <<'MOCK'
#!/usr/bin/env bash
printf '%s dev %s src %s\n' "$4" "${MOCK_ROUTE_IFACE:-wg0}" "${MOCK_ROUTE_SRC:-10.77.0.1}"
MOCK
chmod +x "$work/bin/ip"
validate_mesh_routes
printf '%s\n' '{"resources":[{"resources":["secrets"],"providers":[{"aescbc":{}},{"identity":{}}]}]}' > "$work/encryption.json"
verify_encryption_config "$work/encryption.json"
printf '%s\n' '{"resources":[{"resources":["secrets"],"providers":[{"identity":{}},{"aescbc":{}}]}]}' > "$work/encryption.json"
expect_fail verify_encryption_config "$work/encryption.json"
export MOCK_ROUTE_IFACE=eth0
expect_fail validate_mesh_routes
export MOCK_ROUTE_IFACE=wg0 MOCK_ROUTE_SRC=10.77.0.7
expect_fail validate_mesh_routes
# A piped shell must not consume later script lines as input or need a terminal.
bash scripts/bootstrap.sh --help > "$work/help"
cat scripts/bootstrap.sh | bash -s -- --help > "$work/piped-help"
cmp "$work/help" "$work/piped-help"
echo 'node lifecycle tests passed'
