# Node installation

This procedure installs a **new** cluster. It does not migrate or overwrite
an existing K3s installation, and it does not perform destructive resets.
Use three servers, not a server and two agents, for embedded-etcd quorum. A
three-member cluster can tolerate one member failing; it cannot safely lose
two. Nodes also run workloads.

## Before connecting

* Install Ubuntu 26.04 LTS (the verified Longhorn 1.13 baseline) on each node.
  Verify it against the selected K3s support matrix before production. Other
  Debian/Ubuntu-family OS releases are not an automatic compatibility claim.
  Set a unique hostname and configure SSH key authentication. The installer
  does not create SSH users or keys.
  Configure `sshd` to reject password and keyboard-interactive authentication,
  restrict administrative accounts and root login, and verify a second SSH
  session before closing the first. Keep the OVH console open as a recovery
  path.
* Reserve private IPv4 addresses for the nodes and administrator; for example
  `10.77.0.1`, `.2`, `.3` and `.10`. Do not overlap your LAN, VPN, the K3s
  pod CIDR `10.42.0.0/16`, or service CIDR `10.43.0.0/16`.
* Plan a full-mesh WireGuard configuration. Every node needs a distinct
  private key and peers for the other nodes and each administrator. Each
  peer's `AllowedIPs` must identify its unique mesh address as `/32`.
  Nodes need their own WireGuard UDP endpoint and firewall permission;
  admins behind NAT initiate a connection to each node and may need
  `PersistentKeepalive = 25`. Each admin peer must have routes to all node
  mesh addresses. Exchange and verify public keys out of band.
* Restrict public WireGuard UDP to the known node and admin source IPs, and
  SSH to the current trusted management IPs. Configure the OVH network
  firewall consistently with the host firewall. Public source IPs that
  change require an intentional allowlist update; keep out-of-band access.
  Do not expose TCP 6443, etcd, Traefik or NodePorts publicly. K3s
  ServiceLB is disabled and Traefik uses an internal ClusterIP Service;
  public web traffic enters through Cloudflare Tunnel.
* Create an R2 bucket and a scoped S3 credential for etcd snapshots. Back up
  the initial K3s server token independently: restoring an etcd snapshot to
  new nodes requires the original token. Volume backups have separate R2
  credentials and encryption keys; see the platform runbook.
* All three nodes require the same explicitly selected supported K3s version.
  Verify K3s, Kubernetes, Longhorn, Argo and operating-system compatibility
  before choosing it; pin it, and upgrade deliberately.

## Private configuration and bootstrap

The authoritative command options and current required variables are in
`scripts/bootstrap.sh --help`; [the node configuration guide](node-config.md)
provides a detailed template. Each server receives a root-owned mode-0600
`/etc/cluster-node.env`, a WireGuard config named `wg0.conf` in a trusted
root-owned directory, and its root-only R2 credentials. The files are trusted
configuration, not untrusted input. Distribute them securely over SSH or an
equivalent secret channel; never put tokens on the command line or in Git.
Each config must cover all node and administrator peer IPs. The first server
uses `SERVER_MODE=init` and a long random token; subsequent servers use
`SERVER_MODE=join`, the first server's **complete secure token** from
`/var/lib/rancher/k3s/server/token`, and its WireGuard address as
`K3S_SERVER_URL`.

Inspect the pinned commit before running it. On each node, over SSH:

```bash
# Substitute the SAME full reviewed commit SHA in both positions.
curl -fsSL https://raw.githubusercontent.com/Lyttle-Development/Cluster/COMMIT/scripts/bootstrap.sh | \
  sudo bash -s -- --config /etc/cluster-node.env --revision COMMIT
```

Install the initial server first and wait for it to be Ready. Join servers 2
and 3 sequentially. Once all are joined, on a server:

```bash
sudo /opt/cluster/scripts/bootstrap.sh --config /etc/cluster-node.env --validate --expect-servers 3
sudo k3s kubectl get nodes -o wide
```

The local validator checks specific services, node readiness and permissions;
it does **not** prove etcd quorum, R2 backup/restore, routing, application
readiness, capacity or failover. Validate those separately. A failure during
installation preserves state for diagnosis; do not blindly rerun, delete
datastores, or use `cluster-reset`. Re-image a failed fresh VPS only after
checking cluster and volume health.

Use the protected kubeconfig through the WireGuard network from an authorized
workstation. A kubeconfig for one server is tied to that server's address; it
does not provide an HA API endpoint. Maintain secure configs for multiple
servers or set up an authenticated, private API load balancer. Restrict
access to these configs: they contain cluster-admin credentials.

For a node added after the initial install, follow the step-by-step
[existing-cluster node procedure](adding-nodes.md).
