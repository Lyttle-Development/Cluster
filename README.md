# Cluster

A K3s cluster for three Ubuntu 26.04 LTS VPSes, managed from GitHub with Argo
CD. The design combines three embedded-etcd servers, a private WireGuard mesh,
Cloudflare Tunnel, encrypted Longhorn volumes, SOPS/age and Cloudflare R2
backups.

**Status: deployment blueprint, not a production-readiness guarantee.**
Validate on disposable VPSes, including failure, backup and restore tests,
before running important workloads. No software makes a server unhackable.
Provider accounts, DNS, access policies, WireGuard peers and recovery keys must
be configured by the operator. A one-line command can run the installer, but
cannot securely discover or exchange your private keys and credentials.
Ubuntu 26.04 LTS is the verified Longhorn 1.13 OS baseline at the current
version review. Verify the selected K3s support matrix as well. The scripts
support apt-based Debian/Ubuntu hosts, but Debian 13 is not in Longhorn's
verified OS list.

## Start here

1. Read [installation and networking](docs/installation.md). Prepare three
   nodes, a management WireGuard peer and individually secured node configs.
2. Run the pinned one-line installer on the first server over SSH. Join the
   other two one at a time; validate all three.
3. Configure GitHub, Cloudflare Tunnel and R2, age keys, and platform secrets,
   then follow the [platform runbook](platform/runbook.md) to install Argo CD,
   Longhorn and the remaining services.
4. Follow [operations and recovery](docs/operations.md), test recovery and
   set alerts before putting data in the cluster.

See [application deployment](docs/applications.md) for GHCR and GitOps.

Repository [conventions and defaults](docs/conventions.md) and the
[reviewed version baseline](docs/versions.md) define the supported layout and
dependency policy. [Add nodes](docs/adding-nodes.md) documents mesh and cluster
expansion.

The original repository's Debian/K3s tooling, Traefik ingress, Cloudflare
Tunnel, local administration shell, NAS deployer and example app are retained
where compatible. Legacy scripts which deployed a publicly routed cluster-admin
dashboard, reset firewalls or ran a root Git pull loop were removed. This setup
targets a **new cluster**, not an in-place migration from the old design.

## Sizing

For the plans shown, **three VPS-2 nodes** (each 4 vCPU, 8 GB RAM and 75 GB
disk) are the practical starting point. VPS-1 (2 vCPU/4 GB/40 GB) is useful
for learning, but leaves limited headroom for K3s, Argo CD, Longhorn, the OS
and apps. VPS-3 gives more margin. These are planning estimates, not measured
capacity guarantees: benchmark your workloads, monitor memory and disk, and
reserve enough capacity for one node to fail and for maintenance.

Longhorn's three replicas consume roughly three times the logical volume size,
plus snapshots, filesystem and rebuild overhead. A three-node cluster cannot
place three separate healthy replicas while one node is unavailable; writes
may continue in degraded mode depending on volume health. R2 backups are
separate from replication and need regular restore tests.

## Security boundaries

The public website path is Cloudflare → one outbound tunnel connector on each
Linux node → internal Traefik ClusterIP (three spread replicas) → Kubernetes
Service → ready app pods;
SSH and the WireGuard UDP listener still need explicitly restricted public
access. The Kubernetes API, etcd and node traffic use the mesh. Keep an
independent OVH console available before applying firewall rules. Secure and
review the Git branch: the GitOps controller can change the cluster.

Kubernetes secrets are not protected from cluster administrators or a
compromised node merely because SOPS encrypts them in Git. Protect and back up
the age identity, K3s server token, WireGuard keys, Longhorn encryption key,
R2 credentials and datastore snapshots separately. Check Cloudflare Access,
WAF and bot settings in the Cloudflare dashboard; this repo cannot prove they
are enabled. Backups and replication do not eliminate shared provider, region,
account or operator failure modes.
