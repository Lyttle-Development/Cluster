# Node lifecycle contract

This is the node-layer interface, not a platform installation guide. These scripts
create a fresh three-server K3s embedded-etcd cluster; each server is also a worker.
They do not provision VPSs, network ACLs, WireGuard keys, R2 credentials, backups
of the token, or an admin workstation. They do not install SOPS/age, a private HA
load balancer, monitoring, or apps. Existing K3s state, an active/nonempty UFW, or
an existing wg0 cause a **refusal**, not an upgrade/reset. Prepare a provider
console before changing firewall or mesh access. Keep one connection open and test a
second; confirm the provider firewall permits the same SSH and WireGuard sources.
Ubuntu 26.04 LTS is the verified Longhorn 1.13 baseline; confirm it is also in
the selected K3s matrix. Debian 13 is absent from the Longhorn verified OS list; the
apt-based preparation script is not a claim that Debian 13 is vendor-verified.

## Files and example interface

On **every** VPS, securely install `/etc/cluster-node.env` and
`/etc/cluster-node/wg0.conf`; on **every server** also install
`/etc/cluster-node/r2.env`. These files contain private keys or credentials. They
must be root-owned, mode 0600, with root-owned parent directories that are not
group/world writable. `/etc/cluster-node.env` is sourced as trusted root shell
code: do not use untrusted input or commit it. Create a protected directory with
`sudo install -d -o root -g root -m 700 /etc/cluster-node`; distribute files
through an authenticated, encrypted channel. Verify ownership and permissions:

```sh
sudo chown root:root /etc/cluster-node.env /etc/cluster-node/wg0.conf /etc/cluster-node/r2.env
sudo chmod 600 /etc/cluster-node.env /etc/cluster-node/wg0.conf /etc/cluster-node/r2.env
sudo stat -c '%U %G %a %n' /etc/cluster-node.env /etc/cluster-node/wg0.conf /etc/cluster-node/r2.env
```

The following is a **template, not a runnable config**. Replace every angle-bracket
field and use actual reachable addresses. Do not copy example IPs into production.
No literal quote characters are needed around the substitutions. CIDR lists must be
single comma-separated values without spaces. The source allowlists cannot include
`0.0.0.0/0`; include the public IP of the current SSH client and each node/admin
WireGuard endpoint. `SSH_PORT` must be the actual sshd port. `NODE_NAME` must be
unique and lowercase; the three node and all administrator mesh IPs must be unique
RFC1918 addresses outside K3s defaults `10.42.0.0/16` and `10.43.0.0/16`.

```sh
ROLE=server
SERVER_MODE=init
NODE_NAME=<unique-node-name>
NODE_IP=<this-node-mesh-ip>
WG_CONFIG=/etc/cluster-node/wg0.conf
WG_NODE_IPS=<node1-mesh-ip>,<node2-mesh-ip>,<node3-mesh-ip>
WG_ADMIN_IPS=<admin-mesh-ip>
WG_PUBLIC_ALLOWLIST=<public-peer-source-cidr>,<public-admin-source-cidr>
SSH_ALLOWLIST=<current-ssh-client-source-cidr>
SSH_PORT=22
SSH_ACCESS_CONFIRMED=yes
K3S_VERSION=v1.36.7+k3s1
K3S_TOKEN=<strong-random-initial-token-or-secure-join-token>
R2_ACCOUNT_ID=<32-lowercase-hex-cloudflare-account-id>
R2_BUCKET=<r2-bucket-name>
R2_FOLDER=<dedicated-cluster-prefix>
```

Pin the same compatible release on all servers; the platform baseline selects
v1.36.7+k3s1 (Kubernetes 1.36.7), subject to verifying the applicable support
matrices and OS for your deployment. Initial token must contain 32–512 characters
from letters, digits, colon, dot, underscore and hyphen; generate a strong random
value on a trusted host and deliver it securely. Use `SERVER_MODE=init` **only** on
first cluster creation, with no `K3S_SERVER_URL`. After it is Ready, retrieve
`/var/lib/rancher/k3s/server/token` securely: on each joining server use the full
`K10...::server:...` value as `K3S_TOKEN`, `SERVER_MODE=join`, and add
`K3S_SERVER_URL=https://<reachable-existing-server-mesh-ip>:6443`. Join servers
one at a time. Avoid passing tokens on command lines, logs, or shell history.
`WG_NODE_IPS` must contain all node IPs on all hosts. Each node uses its own
`NODE_NAME`, `NODE_IP` and WireGuard private key; configure public endpoint
allowlists for that host. `ROLE=agent` is supported for additional nodes, using the
secure join token and URL, but does not replace any of the three servers; include
its IP in `WG_NODE_IPS` and all relevant peer configs.

R2 credentials file syntax is exactly two **unquoted**, non-empty lines in this
order, using actual R2 S3 API credentials (not an API token string):

```text
AWS_ACCESS_KEY_ID=<actual-access-key-id>
AWS_SECRET_ACCESS_KEY=<actual-secret-access-key>
```

Those markers are instructions, not values. Access key characters must be
alphanumeric; secret key characters must be alphanumeric, `/`, `+`, or `=`. Use
bucket-scoped object read/write/list/delete permissions. Each server uses the same
R2 account, bucket, and dedicated prefix. TLS validation stays enabled. Credentials
are supplied to K3s through a root-only systemd EnvironmentFile, so root, systemd,
and privileged processes can read them. Never put them into Git or process arguments.

## WireGuard

Generate a distinct key pair for each VPS and each administrator on a trusted
machine using `umask 077; wg genkey | tee private.key | wg pubkey > public.key` in
a **new protected directory per peer**. Deliver each private key only to its owner;
verify public keys out of band. Do not reuse node private keys. Preconfigure each
node and administrator with all other peer public keys, actual public endpoints,
unique `/32` AllowedIPs, and persistent keepalive where NAT requires it. The node
file must have only `[Interface]` fields `Address`, `ListenPort`, `PrivateKey`,
and `[Peer]` fields `PublicKey`, `AllowedIPs`, optional `Endpoint`,
`PersistentKeepalive`, `PresharedKey`. No hooks, DNS, SaveConfig or broad routes.
Its peer AllowedIPs must cover **exactly** all other `WG_NODE_IPS` and
`WG_ADMIN_IPS`. An abbreviated template follows; add a peer block for **each**
other node and admin, with a different `/32` and actual values:

```ini
[Interface]
Address = <this-node-mesh-ip>/32
ListenPort = 51820
PrivateKey = <this-node-private-key>
[Peer]
PublicKey = <other-peer-public-key>
AllowedIPs = <other-peer-mesh-ip>/32
Endpoint = <other-peer-public-ip>:51820
PersistentKeepalive = 25
```

Administrators need separately configured WireGuard routing and firewall access;
the scripts cannot establish a tunnel without their real configurations and
reachable endpoints. Set MTU/provider networking appropriately if needed.

## Install and validate

Publish/review the actual commit first. The piped command pins **both** the fetched
bootstrap and the repository checkout to that full lowercase SHA; replace `COMMIT`
with that same SHA (the current working changes are not published automatically):

```sh
curl -fsSL https://raw.githubusercontent.com/Lyttle-Development/Cluster/COMMIT/scripts/bootstrap.sh | sudo bash -s -- --config /etc/cluster-node.env --revision COMMIT
```

On an already checked-out trusted local revision use
`sudo bash scripts/bootstrap.sh --config /etc/cluster-node.env`. Once all three
servers are joined, on each server run:

```sh
sudo bash /opt/cluster/scripts/bootstrap.sh --config /etc/cluster-node.env --validate --expect-servers 3
sudo k3s kubectl get nodes -o wide
sudo k3s kubectl get --raw=/readyz
sudo k3s secrets-encrypt status
```

Use the actual checkout path if not `/opt/cluster`. K3s writes its 0600 kubeconfig
with the private bind address; copy it to a trusted WireGuard administrator through
a secure channel and maintain 0600 permissions. Its credentials are cluster-admin.
No stable HA API endpoint is configured: if that server is down, use another
server's securely obtained kubeconfig. Never expose the API publicly.
For K3s v1.36.7+k3s1, the [upstream kubeconfig writer](https://github.com/k3s-io/k3s/blob/v1.36.7%2Bk3s1/pkg/server/server.go)
uses the configured bind address. No post-start rewrite is installed. Other pinned
releases must preserve that behavior; validation fails if their generated server URL
does not match the mesh IP. The installer refuses pre-existing K3s systemd drop-in
directories, which may contain a stale post-start hook: inspect them and remove them
only as part of a deliberate fresh-install cleanup, never on a running cluster.

Validation checks the private API with its generated kubeconfig, local Ready/IP,
Ready control-plane count, encryption provider, local services and mesh routes. It
does **not** prove packet delivery, etcd member health, application/pod traffic,
backup success, or restore. From each peer, test cross-node pod/service/DNS traffic,
`kubectl logs`/`exec`, Longhorn replica connectivity, and from outside the mesh verify
that public API and NodePorts are unreachable. Check WireGuard handshakes and
provider firewall rules. Prepare monitoring and run independent R2 upload and
isolated restore drills before treating the cluster as recoverable.

## Backups and recovery

Every server uses K3s secrets encryption-at-rest and schedules compressed embedded
etcd snapshots at 00:00 and 12:00 **server local time**. It keeps 14 local copies
per node and 42 R2 objects in the shared cluster prefix. R2 pruning requires delete
permission and counts objects across servers, not cycles per node. Confirm actual
uploads and restore success separately; alert on failures, missing/failing snapshots,
R2 connectivity and disk pressure. Kubernetes Secret encryption is not encryption
of all etcd data, PVs or backups. R2 bucket security and independent, tested PV
backups are still required. Store an off-node copy of the exact server token used at
snapshot time separately and securely; it is required for restoration. Follow the
[K3s snapshot restore procedure](https://docs.k3s.io/cli/etcd-snapshot#restoring-snapshots)
in an isolated environment first; restoring is disruptive and is not automated here.

## Change or replace a node safely

These scripts are **install/validate, not reconcile**. Editing
`/etc/cluster-node.env` alone changes neither `/etc/rancher/k3s/config.yaml` nor
running K3s. Do not run install again expecting an update. Do not change node IP,
name, server mode, cluster token, cluster CIDRs, K3s release, or datastore settings
in place using this procedure. Those require a planned node replacement, token
rotation, or vendor-supported upgrade. Do not use legacy reset scripts.

For WireGuard peer/key changes, work **one server at a time**, while the other two
etcd servers are healthy and a current restore-tested offsite snapshot is available.
Stage and verify compatible peer changes and firewall/provider rules on every peer
first. Ensure the new allowlists/keys overlap old connectivity during rollout and
avoid locking out the only admin. Put the intended complete new WireGuard file at
`/etc/cluster-node/wg0.conf` with the permissions above and update the matching
trusted node config. Existing `/etc/wireguard/wg0.conf` is a separate installed
copy. With an out-of-band console on the target, run:

```sh
sudo wg-quick strip /etc/cluster-node/wg0.conf >/dev/null
sudo systemctl stop k3s
sudo systemctl stop wg-quick@wg0
sudo install -o root -g root -m 600 /etc/cluster-node/wg0.conf /etc/wireguard/wg0.conf
sudo systemctl start wg-quick@wg0
sudo systemctl start k3s
sudo bash /opt/cluster/scripts/bootstrap.sh --config /etc/cluster-node.env --validate --expect-servers 3
```

Use `k3s-agent` in place of `k3s` on an additional agent and omit
`--expect-servers`. This temporarily interrupts the target node and may interrupt
SSH. Retain the old secured config and provider console for rollback. Update UFW
rules explicitly and safely before changing endpoint/SSH allowlists; editing node
config does **not** reconcile UFW, and the installer refuses active UFW. Validate
traffic from the new endpoints before removing old firewall rules. Changing the
node's own mesh IP requires replacement, not this procedure. R2 key rotation is
separate: atomically replace `/etc/cluster-node/r2.env` with a root-owned 0600 file,
then restart K3s **one server at a time** and verify a new offsite snapshot. Never
revoke the old credential until every server has been verified.

For replacement/reimage, first ensure healthy quorum and a recent verified backup,
server token, and healthy replicated workloads. Drain the target under your
workload's disruption policy (`kubectl drain <node-name> --ignore-daemonsets`),
resolve any blocked volumes/evictions, then stop K3s and fence the old host so it
cannot return. From a healthy server, delete that Node (`sudo k3s kubectl delete
node <node-name>`); K3s removes the node-password secret and its etcd member via
the node controller. Confirm the deletion and **verify actual etcd membership and
health** using your K3s-version-compatible etcd tooling before continuing. If
removal or quorum is uncertain, stop and follow K3s recovery guidance; do not
initialize another cluster or force-remove members blindly. Deleting a Node and
reimaging destroys its local state and may lose local PV data.

Prepare a freshly reimaged host with a unique/replaced WireGuard identity and a
fresh root-only config using `SERVER_MODE=join`, the secure original server token,
and a healthy existing server's mesh URL. Update peer/public allowlists safely on
all nodes and admins. Bootstrap as above and verify all three Ready, actual etcd
membership, workloads and fresh R2 snapshot before replacing any other server. A
partial failed install is deliberately not auto-cleaned: inspect logs and recover
or reimage only after preserving quorum and data. For existing production clusters,
use the vendor's migration/recovery procedures rather than these fresh-install scripts.
