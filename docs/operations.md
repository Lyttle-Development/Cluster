# Operations and recovery

## Applications and GitHub

Use the existing `apps/whoami` example as a starting point: configure its host,
publish the change, and configure the corresponding Cloudflare tunnel route
and DNS record. Have application GitHub Actions build and publish versioned
container images to GHCR, then update the infrastructure repository via a
reviewed pull request. Argo only deploys paths configured as Applications;
check the platform runbook before relying on automatic application sync.
Pin images, review CI permissions and protect the branch. Avoid putting
secrets in app manifests, GitHub logs, image layers or action output.

Read [the application workflow](applications.md) and
[the node-add procedure](adding-nodes.md) before onboarding an app or VPS.
Cloudflared runs as a DaemonSet on every Linux node; its Cloudflare tunnel
routes, DNS, WAF and Access rules still require dashboard configuration.
The tunnel routes to an internal Traefik Service with three spread replicas;
Cloudflare connector redundancy does not replace ingress or application
availability checks.

Cloudflare's tunnel is not a replacement for Kubernetes readiness probes,
multiple application replicas, node placement, resource capacity, WAF rules
or application-level authentication. Confirm connector health and deliberately
test a node failure. Admin UIs should remain private; use VPN plus authenticated
`kubectl port-forward` as described in the platform runbook.

## Backups

Treat embedded-etcd snapshots and Longhorn backups as separate systems. Etcd
contains cluster configuration and potentially sensitive data; protect its
bucket and credentials. Longhorn replicas are not backups and its backups
are not necessarily application-consistent. Use database-native backups and
restore tests for databases. Protect recovery credentials and copies from
compromise of the live cluster and Cloudflare account.

Confirm scheduled backups actually arrive in R2; alert on failure and age,
and rehearse recovery into an isolated environment. Verify the Longhorn
volume encryption passphrase and original K3s server token are independently
recoverable. Never assume a cloud-provider VPS snapshot is an
application-consistent cluster backup.

## Updates and failures

Keep OS security updates enabled and monitor reboot requirements. Kured
serializes reboots, but cannot prove etcd quorum, Longhorn replica health or
application availability. Suspend automation during incidents and upgrades;
only drain one healthy node at a time and verify quorum, workloads, and volume
health before proceeding. PodDisruptionBudgets do not protect against
involuntary failures.

Pin and deliberately upgrade K3s and platform charts, verify version skew and
vendor upgrade order, and test upgrades on a non-production cluster. Monitor
all nodes, application readiness, certificates, disk capacity, Longhorn
replication and backup age; configure alerting externally. This repository
does not guarantee an RPO, RTO, zero downtime or automatic disaster recovery.

For etcd recovery, follow the version-matched [K3s snapshot restore
documentation](https://docs.k3s.io/cli/etcd-snapshot) and use the original
server token and a verified snapshot. Restoring resets etcd membership and is
disruptive; stop clients and follow the multiple-server procedure. For
Longhorn, restore to a fresh PVC using the matching encryption key, and verify
real application data. Follow the [platform runbook](../platform/runbook.md)
for the R2 and secret prerequisites.
