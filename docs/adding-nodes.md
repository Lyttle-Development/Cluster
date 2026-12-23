# Add a node to an existing cluster

Adding a node requires updating the WireGuard mesh on **every** node and
administrator. Kubernetes does not add a VPS, public firewall rule or
WireGuard peer automatically. The Cloudflare connector is different: its
DaemonSet schedules a connector on each new Linux Kubernetes node after
the node joins.

## 1. Choose the role and check capacity

For workload capacity, add an **agent** by default. The existing three
embedded-etcd servers already provide quorum and also run workloads. Do not
add a fourth etcd server casually: an even-sized etcd cluster does not improve
failure tolerance. Keep server membership odd, and add a server only when
replacing a failed member or deliberately scaling control-plane capacity.

Before changing the mesh, confirm all current servers are Ready, etcd has
healthy quorum, Longhorn replicas/backups are healthy, recent etcd and volume
backups are independently restorable, and the surviving nodes have capacity
for a node maintenance/failure event. Keep an OVH console and a working admin
WireGuard peer available.

## 2. Allocate addresses and firewall access

Choose a unique lowercase DNS-compatible `NODE_NAME`, a new RFC1918
`NODE_IP/32` outside the K3s pod/service CIDRs, and a reachable public UDP
WireGuard endpoint. Record the new node's actual public IP and management SSH
source IP. Update the OVH firewall so existing peers and admins can reach the
new node's WireGuard UDP port; restrict SSH to trusted sources. Keep public
TCP 6443 and etcd ports closed.

## 3. Extend the full WireGuard mesh

Generate a unique key pair for the new VPS. Securely distribute only public
keys; never reuse a node's private key. Update **every existing node's**
`/etc/cluster-node.env` so `WG_NODE_IPS` contains the new mesh address as well
as all current node addresses.

For each existing node, add a WireGuard peer for the new VPS with its public
key, unique `AllowedIPs = <NEW_NODE_IP>/32`, public endpoint and
`PersistentKeepalive` only if required. Add peer blocks for every existing
node and admin to the new VPS's `wg0.conf`; every peer's AllowedIPs must be
unique and together cover exactly the other node and admin mesh IPs. Update
admin WireGuard configs/routes to reach the new mesh IP. Update each node's
public source allowlist and provider firewall rules as required.

Do not rerun `firewall-hardening.sh` on existing nodes: it deliberately refuses
an already active UFW firewall. Stage compatible UFW allow rules on existing
nodes before activating the new peer, and verify a second admin session before
removing old access. See [node configuration](node-config.md) for the exact
WireGuard file and allowlist contract.

## 4. Prepare root-only node configuration

On the new VPS, install a compatible OS, unique hostname, SSH keys and the
root-owned mode-0600 files `/etc/cluster-node.env` and
`/etc/cluster-node/wg0.conf`. The new node config must include:

* `ROLE=agent` for the recommended workload node; omit `SERVER_MODE`.
* The identical supported `K3S_VERSION` used by the cluster.
* The updated complete `WG_NODE_IPS`, correct local `NODE_IP`/`NODE_NAME`,
  current SSH/WireGuard public source allowlists and `SSH_ACCESS_CONFIRMED=yes`.
* `K3S_TOKEN` set to the complete secure `K10...::server:...` token copied
  securely from `/var/lib/rancher/k3s/server/token` on an existing server.
* `K3S_SERVER_URL=https://<existing-server-mesh-ip>:6443`.

An additional server uses `ROLE=server`, `SERVER_MODE=join`, the same secure
join token and private server URL, plus `/etc/cluster-node/r2.env` and the
same R2 account, bucket and folder as the cluster. Join only one server at a
time and re-check quorum/membership before proceeding.

Protect all configs and private keys out of band. Never put them in Git or on
the command line. Existing-node UFW/firewall and WireGuard config changes
must be deliberately applied; editing `/etc/cluster-node.env` alone does not
reconcile them.

## 5. Bootstrap the new VPS

Review the repository commit and use the same full lowercase SHA for the
bootstrap script and checkout:

```bash
curl -fsSL https://raw.githubusercontent.com/Lyttle-Development/Cluster/COMMIT/scripts/bootstrap.sh | \
  sudo bash -s -- --config /etc/cluster-node.env --revision COMMIT
```

The script installs prerequisites, hardens the new node firewall, starts
WireGuard and installs the pinned K3s agent. It refuses existing K3s state,
WireGuard configuration or active UFW; it is not an in-place reset or repair
command.

## 6. Verify cluster, tunnel and workload health

From an existing server, verify the mesh handshake/routes and cluster state:

```bash
sudo wg show
sudo k3s kubectl get nodes -o wide
sudo k3s kubectl describe node <NEW_NODE_NAME>
sudo k3s kubectl -n cloudflare get daemonset cloudflared
sudo k3s kubectl -n cloudflare get pods -o wide
sudo k3s kubectl -n longhorn-system get nodes
```

Confirm the new node is Ready, has the expected private InternalIP, and has a
Ready `cloudflared` pod. Confirm its connector appears healthy in Cloudflare
and test a real hostname through Traefik. Check Longhorn node/disk state if it
will store replicas. Test cross-node service/DNS traffic and verify public
ports remain closed. For a new etcd server, independently verify actual etcd
member health and a fresh R2 snapshot; the local bootstrap validator alone
does not prove either.

For node replacement/removal, follow the data-safe fencing and etcd membership
procedure in [node configuration](node-config.md); do not remove an etcd
member or erase a disk while quorum, volumes or backups are uncertain.
