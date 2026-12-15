#!/usr/bin/env bash
# Shared lifecycle functions; sourced after common.sh and the trusted node config.

validate_config() {
    : "${ROLE:?ROLE required}" "${NODE_NAME:?NODE_NAME required}" "${NODE_IP:?NODE_IP required}" \
      "${WG_CONFIG:?WG_CONFIG required}" "${WG_NODE_IPS:?WG_NODE_IPS required}" \
      "${WG_ADMIN_IPS:?WG_ADMIN_IPS required}" "${WG_PUBLIC_ALLOWLIST:?WG_PUBLIC_ALLOWLIST required}" \
      "${SSH_ALLOWLIST:?SSH_ALLOWLIST required}" "${SSH_PORT:?SSH_PORT required}" \
      "${SSH_ACCESS_CONFIRMED:?SSH_ACCESS_CONFIRMED required}" "${K3S_VERSION:?K3S_VERSION required}" \
      "${K3S_TOKEN:?K3S_TOKEN required}"
    [[ "$ROLE" == server || "$ROLE" == agent ]] || fatal 'ROLE must be server or agent.'
    [[ "$NODE_NAME" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ && ${#NODE_NAME} -le 63 ]] || fatal 'Invalid node name.'
    [[ "$K3S_VERSION" =~ ^v[0-9]+\.[0-9]+\.[0-9]+\+k3s[0-9]+$ ]] || fatal 'K3S_VERSION must be a pinned K3s release, e.g. v1.36.7+k3s1.'
    [[ "$K3S_TOKEN" =~ ^[A-Za-z0-9:._-]{32,512}$ ]] || fatal 'K3S_TOKEN must be at least 32 safe characters.'
    [[ "$SSH_ACCESS_CONFIRMED" == yes ]] || fatal 'Confirm SSH allowlist and independent console with SSH_ACCESS_CONFIRMED=yes.'
    if [[ ! "$SSH_PORT" =~ ^[0-9]{1,5}$ ]] || (( 10#$SSH_PORT < 1 || 10#$SSH_PORT > 65535 )); then fatal 'Invalid SSH_PORT.'; fi
    trusted_file "$WG_CONFIG"
    [[ ${WG_CONFIG##*/} == wg0.conf ]] || fatal "WG_CONFIG must be named wg0.conf."
    if [[ "$ROLE" == server ]]; then
        [[ "${SERVER_MODE:-}" == init || "${SERVER_MODE:-}" == join ]] || fatal 'SERVER_MODE must be init or join.'
        : "${R2_ACCOUNT_ID:?R2_ACCOUNT_ID required}" "${R2_BUCKET:?R2_BUCKET required}" "${R2_FOLDER:?R2_FOLDER required}"
        [[ "$R2_ACCOUNT_ID" =~ ^[0-9a-f]{32}$ ]] || fatal 'R2_ACCOUNT_ID must be the 32-character Cloudflare account ID.'
        [[ "$R2_BUCKET" =~ ^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$ && "$R2_BUCKET" != *..* ]] || fatal 'Invalid R2 bucket name.'
        [[ "$R2_FOLDER" =~ ^[A-Za-z0-9_-]+(/[A-Za-z0-9_-]+)*$ ]] || fatal 'R2_FOLDER must be a non-empty path of safe components.'
        trusted_file /etc/cluster-node/r2.env
        validate_r2_credentials /etc/cluster-node/r2.env
        python3 - "$K3S_VERSION" <<'PYVERSION' || fatal 'K3s must be at least v1.33.6+k3s1 for configured S3 retention.'
import re, sys
m = re.fullmatch(r"v(\d+)\.(\d+)\.(\d+)\+k3s(\d+)", sys.argv[1])
sys.exit(0 if m and tuple(map(int, m.groups())) >= (1, 33, 6, 1) else 1)
PYVERSION
    fi
    if [[ "$ROLE" == agent || "${SERVER_MODE:-}" == join ]]; then
        [[ "$K3S_TOKEN" =~ ^K10[0-9a-f]{64}::[A-Za-z0-9:._-]+$ ]] || fatal 'Joining requires the secure K10 token from the initial server token file.'
        [[ "${K3S_SERVER_URL:-}" =~ ^https://[0-9.]+:6443$ ]] || fatal 'K3S_SERVER_URL must be https://<mesh-node-ip>:6443.'
    fi
    export NODE_IP WG_CONFIG WG_NODE_IPS WG_ADMIN_IPS WG_PUBLIC_ALLOWLIST SSH_ALLOWLIST SSH_PORT
    export K3S_SERVER_URL="${K3S_SERVER_URL:-}" SSH_CONNECTION="${SSH_CONNECTION:-}"
    WG_PORT=$(python3 - <<'PY'
import ipaddress, os, re, sys

def fail(s):
    print('Invalid node config: ' + s, file=sys.stderr); sys.exit(1)
def addresses(name):
    try:
        values = os.environ[name].split(',')
        if not values or any(not v or v.strip() != v for v in values): raise ValueError()
        result = [ipaddress.IPv4Address(v) for v in values]
        if len(set(result)) != len(result): raise ValueError()
        return result
    except ValueError: fail(name + ' must contain distinct comma-separated IPv4 addresses')
def networks(name):
    try:
        result = [ipaddress.IPv4Network(v, strict=False) for v in os.environ[name].split(',')]
        if any(n.prefixlen == 0 for n in result): raise ValueError()
        return result
    except ValueError: fail(name + ' must contain IPv4 CIDRs or addresses, not /0')
nodes, admins = addresses('WG_NODE_IPS'), addresses('WG_ADMIN_IPS')
try: local = ipaddress.IPv4Address(os.environ['NODE_IP'])
except ValueError: fail('invalid NODE_IP')
private = [ipaddress.IPv4Network(n) for n in ('10.0.0.0/8','172.16.0.0/12','192.168.0.0/16')]
if len(nodes) < 3 or local not in nodes or set(nodes) & set(admins) or not all(any(ip in n for n in private) for ip in nodes + admins):
    fail('at least three distinct RFC1918 node IPs and distinct RFC1918 admin IPs are required')
if any(ip in ipaddress.IPv4Network(cidr) for ip in nodes + admins for cidr in ('10.42.0.0/16', '10.43.0.0/16')):
    fail('mesh addresses must not overlap default K3s pod/service CIDRs')
ssh = networks('SSH_ALLOWLIST'); networks('WG_PUBLIC_ALLOWLIST')
if os.environ['SSH_CONNECTION']:
    try: client = ipaddress.IPv4Address(os.environ['SSH_CONNECTION'].split()[0])
    except ValueError: fail('SSH_CONNECTION is not IPv4')
    if not any(client in n for n in ssh) and client not in admins: fail('current SSH client is not allowed')
url = os.environ['K3S_SERVER_URL']
if url:
    try: server = ipaddress.IPv4Address(url[len('https://'):-len(':6443')])
    except ValueError: fail('invalid join server address')
    if server not in nodes or server == local: fail('join server must be another configured node')
sections = []; current = None
for raw in open(os.environ['WG_CONFIG'], encoding='utf-8'):
    line = raw.split('#', 1)[0].strip()
    if not line: continue
    if line in ('[Interface]', '[Peer]'):
        current = [line[1:-1], {}]; sections.append(current); continue
    if current is None or '=' not in line: fail('malformed WireGuard configuration')
    k,v = (p.strip() for p in line.split('=',1))
    if k in current[1] or not v: fail('duplicate or empty WireGuard field')
    current[1][k] = v
if not sections or sections[0][0] != 'Interface' or any(s[0] != 'Peer' for s in sections[1:]): fail('one Interface followed by Peers required')
i = sections[0][1]
if set(i) != {'Address','ListenPort','PrivateKey'}: fail('WireGuard Interface must have only Address, ListenPort, PrivateKey')
try:
    interface = ipaddress.IPv4Interface(i['Address']); port = int(i['ListenPort'])
    if interface.ip != local or interface.network.prefixlen != 32 or not 1 <= port <= 65535: raise ValueError()
except ValueError: fail('WireGuard Address must be NODE_IP/32 and ListenPort must be valid')
key = re.compile(r'^[A-Za-z0-9+/]{43}=$')
if not key.fullmatch(i['PrivateKey']): fail('invalid WireGuard private key')
seen = set(); keys = set()
for _, peer in sections[1:]:
    if not {'PublicKey','AllowedIPs'} <= peer.keys() or not set(peer) <= {'PublicKey','AllowedIPs','Endpoint','PersistentKeepalive','PresharedKey'}: fail('unsupported or missing peer field')
    if not key.fullmatch(peer['PublicKey']) or peer['PublicKey'] in keys: fail('invalid or duplicate peer public key')
    keys.add(peer['PublicKey'])
    if 'PresharedKey' in peer and not key.fullmatch(peer['PresharedKey']): fail('invalid preshared key')
    try:
        ips = [ipaddress.IPv4Network(s.strip()) for s in peer['AllowedIPs'].split(',')]
        if any(n.prefixlen != 32 for n in ips): raise ValueError()
    except ValueError: fail('peer AllowedIPs must contain only IPv4 /32 addresses')
    for n in ips:
        if n.network_address in seen: fail('duplicate peer AllowedIPs')
        seen.add(n.network_address)
if seen != (set(nodes + admins) - {local}): fail('WireGuard peers must cover exactly the other node and admin addresses')
print(port)
PY
) || exit 1
    export WG_PORT
}

validate_r2_credentials() {
    python3 - "$1" <<'PYCRED'
import re, sys
try:
    lines = open(sys.argv[1], encoding='ascii').read().splitlines()
    patterns = [r'AWS_ACCESS_KEY_ID=[A-Za-z0-9]{16,128}', r'AWS_SECRET_ACCESS_KEY=[A-Za-z0-9/+=]{32,128}']
    if len(lines) != 2 or any(not re.fullmatch(p, line) for p, line in zip(patterns, lines)):
        raise ValueError()
except (OSError, UnicodeError, ValueError):
    print('r2.env must contain exactly AWS_ACCESS_KEY_ID and AWS_SECRET_ACCESS_KEY assignments in that order.', file=sys.stderr)
    sys.exit(1)
PYCRED
}

check_firewall_clean() {
    command -v ufw >/dev/null || return 0
    local status rules
    status=$(ufw status)
    [[ "$status" == *'Status: inactive'* ]] || fatal 'Existing active UFW firewall: refusing to change it; arrange firewall migration separately.'
    rules=$(ufw show added)
    [[ -z $(printf '%s\n' "$rules" | grep -E '^ufw (allow|deny|reject|limit|route)' || true) ]] || fatal 'Existing UFW rules: refusing to alter them.'
}

preflight_install() {
    trusted_file "$1"
    [[ ! -e /etc/rancher/k3s && ! -e /var/lib/rancher/k3s && ! -e /usr/local/bin/k3s && ! -e /etc/systemd/system/k3s.service && ! -e /etc/systemd/system/k3s-agent.service ]] || fatal 'Existing K3s installation or state: refusing to overwrite or reset.'
    [[ ! -e /etc/systemd/system/k3s.service.d && ! -e /etc/systemd/system/k3s-agent.service.d ]] || fatal 'Existing K3s systemd drop-ins: inspect and remove them before a fresh installation.'
    [[ ! -e /etc/wireguard/wg0.conf ]] || fatal 'Existing wg0 configuration: refusing to overwrite.'
    if command -v ip >/dev/null && ip link show wg0 >/dev/null 2>&1; then fatal 'Existing wg0 interface: refusing to overwrite.'; fi
    check_firewall_clean
}

install_k3s() {
    local role=$1 installer=/var/lib/cluster-node/install-k3s.sh
    [[ ! -e /etc/rancher/k3s && ! -e /var/lib/rancher/k3s && ! -e /usr/local/bin/k3s && ! -e /etc/systemd/system/k3s.service && ! -e /etc/systemd/system/k3s-agent.service ]] || fatal 'Existing K3s installation or state: refusing to overwrite or reset.'
    [[ ! -e /etc/systemd/system/k3s.service.d && ! -e /etc/systemd/system/k3s-agent.service.d ]] || fatal 'Existing K3s systemd drop-ins: inspect and remove them before a fresh installation.'
    systemctl is-active --quiet wg-quick@wg0 || fatal 'WireGuard must be active before installing K3s.'
    umask 077
    install -d -m 700 /etc/rancher/k3s /var/lib/cluster-node
    local service=k3s
    [[ "$role" != agent ]] || service=k3s-agent
    install -d -m 755 "/etc/systemd/system/${service}.service.d"
    cat > "/etc/systemd/system/${service}.service.d/10-cluster-wireguard.conf" <<'UNIT'
[Unit]
Requires=wg-quick@wg0.service
After=wg-quick@wg0.service
UNIT
    if [[ "$role" == server ]]; then
        cat > "/etc/systemd/system/${service}.service.d/20-cluster-r2.conf" <<'UNIT'
[Service]
EnvironmentFile=/etc/cluster-node/r2.env
UNIT
    fi
    render_k3s_config "$role" > /etc/rancher/k3s/config.yaml
    chmod 600 /etc/rancher/k3s/config.yaml
    curl -fsSL "https://raw.githubusercontent.com/k3s-io/k3s/${K3S_VERSION}/install.sh" -o "$installer" </dev/null
    env -i HOME=/root PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin INSTALL_K3S_VERSION="$K3S_VERSION" INSTALL_K3S_EXEC="$role" sh "$installer" </dev/null
    rm -f "$installer"
    systemctl is-active --quiet "$service" || fatal "$service failed; inspect journalctl -u $service. State is retained; no automatic reset."
    if [[ "$role" == server ]]; then
        chmod 600 /etc/rancher/k3s/k3s.yaml /var/lib/rancher/k3s/server/token
    fi
}

render_k3s_config() {
    local role=$1
    {
        printf 'node-name: "%s"\nnode-ip: "%s"\ntoken: "%s"\n' "$NODE_NAME" "$NODE_IP" "$K3S_TOKEN"
        printf 'flannel-iface: "wg0"\nkube-proxy-arg:\n  - "nodeport-addresses=%s/32"\n' "$NODE_IP"
        if [[ "$role" == server ]]; then
            printf 'bind-address: "%s"\nadvertise-address: "%s"\ntls-san:\n  - "%s"\nsecrets-encryption: true\nwrite-kubeconfig-mode: "0600"\ndisable:\n  - servicelb\n' "$NODE_IP" "$NODE_IP" "$NODE_IP"
            printf 'etcd-snapshot-schedule-cron: "0 */12 * * *"\netcd-snapshot-retention: 14\netcd-snapshot-compress: true\netcd-s3: true\netcd-s3-endpoint: "%s.r2.cloudflarestorage.com"\netcd-s3-bucket: "%s"\netcd-s3-folder: "%s"\netcd-s3-region: "auto"\netcd-s3-retention: 42\n' "$R2_ACCOUNT_ID" "$R2_BUCKET" "$R2_FOLDER"
            if [[ "$SERVER_MODE" == init ]]; then printf 'cluster-init: true\n'; else printf 'server: "%s"\n' "$K3S_SERVER_URL"; fi
        else
            printf 'server: "%s"\n' "$K3S_SERVER_URL"
        fi
    }
}

verify_encryption_config() {
    python3 - "$1" <<'PYENCRYPT'
import json, sys
try:
    with open(sys.argv[1], encoding='utf-8') as f:
        data = json.load(f)
    rules = [r for r in data['resources'] if 'secrets' in r['resources']]
    if not rules or any(not r['providers'] or not any(k in r['providers'][0] for k in ('aescbc', 'secretbox', 'aesgcm', 'kms')) for r in rules):
        raise ValueError()
except (OSError, ValueError, KeyError, TypeError):
    print('K3s secrets encryption provider is missing or not first.', file=sys.stderr)
    sys.exit(1)
PYENCRYPT
}

validate_mesh_routes() {
    local peer route
    local -a nodes
    IFS=, read -r -a nodes <<< "$WG_NODE_IPS"
    for peer in "${nodes[@]}"; do
        [[ "$peer" == "$NODE_IP" ]] && continue
        route=$(ip -4 route get "$peer") || fatal "No route to mesh peer $peer."
        [[ " $route " == *" dev wg0 "* && " $route " == *" src $NODE_IP "* ]] || fatal "Mesh route to $peer does not use wg0 with node source IP."
    done
}

validate_installation() {
    local expected=$1 service=k3s n
    [[ "$ROLE" != agent ]] || service=k3s-agent
    [[ $(ufw status) == *'Status: active'* ]] || fatal 'UFW is not active.'
    systemctl is-active --quiet wg-quick@wg0 || fatal 'WireGuard service is not active.'
    ip -4 address show dev wg0 | grep -Fq "inet ${NODE_IP}/" || fatal 'WireGuard address is missing.'
    validate_mesh_routes
    systemctl is-active --quiet "$service" || fatal "$service is not active."
    systemctl is-active --quiet iscsid || fatal 'iscsid is not active.'
    systemctl is-enabled --quiet unattended-upgrades || fatal 'unattended-upgrades is not enabled.'
    [[ $(k3s --version | head -n 1) == "k3s version $K3S_VERSION "* ]] || fatal 'Installed K3s version differs from config.'
    if [[ "$ROLE" == server ]]; then
        [[ $(stat -c %a /etc/rancher/k3s/config.yaml) == 600 && $(stat -c %a /etc/rancher/k3s/k3s.yaml) == 600 && $(stat -c %a /var/lib/rancher/k3s/server/token) == 600 ]] || fatal 'K3s secrets/kubeconfig must be mode 0600.'
        grep -Fq "server: https://${NODE_IP}:6443" /etc/rancher/k3s/k3s.yaml || fatal 'Kubeconfig does not use the private API address.'
        verify_encryption_config /var/lib/rancher/k3s/server/cred/encryption-config.json || fatal 'Secrets encryption verification failed.'
        for ((n=0; n<60; n++)); do
            if k3s kubectl get --raw=/readyz >/dev/null 2>&1 && k3s kubectl get nodes -o json 2>/dev/null | python3 -c '
import json,sys
try:
 d=json.load(sys.stdin); name=sys.argv[1]; expected=int(sys.argv[2]); ip=sys.argv[3]; nodes=d["items"]
 ready=lambda n:any(c["type"]=="Ready" and c["status"]=="True" for c in n["status"]["conditions"])
 servers=[n for n in nodes if "node-role.kubernetes.io/control-plane" in n["metadata"].get("labels",{})]
 sys.exit(0 if any(n["metadata"]["name"]==name and ready(n) and any(a.get("type")=="InternalIP" and a.get("address")==ip for a in n["status"].get("addresses",[])) for n in nodes) and len(servers)>=expected and all(ready(n) for n in servers) else 1)
except (ValueError, KeyError): sys.exit(1)
' "$NODE_NAME" "$expected" "$NODE_IP"; then
                success "Local node Ready; at least $expected control-plane nodes Ready."
                return 0
            fi
            sleep 2
        done
        fatal 'Node/API readiness check failed; inspect K3s logs and mesh connectivity.'
    fi
    (( expected == 0 )) || fatal 'Server count validation must run on a server.'
    success 'Agent service active; verify its Ready status from a server.'
}
