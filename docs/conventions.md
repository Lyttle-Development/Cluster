# Repository conventions and defaults

This is the source of truth for repository layout and new workload defaults.
The AI instructions in `.github/copilot-instructions.md` require contributors
and agents to follow these rules.

Ubuntu 26.04 LTS is the current verified Longhorn 1.13 host baseline; also
check the matching K3s matrix. The apt-based scripts do not imply that every
Debian or Ubuntu release is vendor-verified.

## Names and layout

Use lowercase kebab-case for directories, filenames and Kubernetes resource
names. Use `.yaml` for Kubernetes YAML and Markdown links with lowercase
filenames. A workload lives in `apps/<app-name>/`; each manifest file describes
one resource and uses its resource kind as the filename:

```text
apps/<app-name>/
  kustomization.yaml
  namespace.yaml
  deployment.yaml
  service.yaml
  ingress.yaml
  network-policy.yaml
  pdb.yaml
```

Only include resources the app needs. Set an explicit namespace for every
workload; prefer one namespace per app. Register each app directory once in
`apps/kustomization.yaml`. Keep source code and app-repository CI in
`examples/` or the app's own repository, not mixed into cluster bootstrap
scripts.

Scripts use descriptive names without numeric prefixes. `bootstrap.sh`
orchestrates node preparation, firewall, WireGuard and role-specific K3s
installation in an explicit order; `common.sh` and `node-lifecycle.sh` hold
shared functions. Platform entrypoints use the `platform-` prefix. Keep each
script focused and safe to run non-interactively; validate inputs, fail closed,
and do not hide errors. Tests go under `tests/` or `scripts/tests/` and use
descriptive names.

## Workload defaults

* Pin each application container to an explicit release tag **and immutable
  multi-architecture digest**. Never use `latest`, a branch tag or an
  unverified digest. Pin Helm chart versions exactly.
  A starter template may contain a clearly marked, non-deployable image
  placeholder only when its promotion script refuses to open a PR until it
  has replaced it with a verified tag and digest.
* Use a Kubernetes `Deployment` and `ClusterIP` Service for stateless web
  apps. Do not expose NodePorts or `LoadBalancer` Services. Public HTTP enters
  through Traefik and a hostname configured in Cloudflare.
* Start stateless production examples with two replicas, a rollout strategy,
  readiness/liveness probes, resource requests and limits, and a PDB that
  allows one replica to be disrupted. Add a topology spread constraint with
  `ScheduleAnyway`; it improves placement but is not a hard availability
  guarantee. Stateful apps need workload-specific replicas and recovery plans.
* Set `automountServiceAccountToken: false` unless the app calls the Kubernetes
  API. Run as non-root, drop all Linux capabilities, disallow privilege
  escalation, use `RuntimeDefault` seccomp, and use a read-only root filesystem
  with explicit writable `emptyDir` mounts when the image supports it.
* Add a `NetworkPolicy` when its traffic requirements are understood and
  tested with the installed CNI. Do not add a default-deny rule that silently
  blocks ingress, DNS, storage or health checks.
* For persistent data, explicitly choose `longhorn-encrypted` or a documented
  external database/object store. Define backup and restore behavior; PVC
  replication alone is not a backup.
* Never put plaintext credentials in Git, workflow logs, image layers or
  command-line arguments. The current SOPS Argo integration only reconciles
  platform secrets. Do not create app Secret manifests until a supported
  app-secret mechanism is configured; flag that gap instead.

## GitOps and Cloudflare

Production app changes are submitted to the infrastructure repository in a
reviewed pull request. Argo CD reconciles merged Git state; deployment tooling
must not call `kubectl apply`, hold cluster-admin credentials or bypass
review. Image publication may use GitHub Actions and GHCR, but the image
workflow gets only package-write permission and a narrowly scoped GitHub App
token for the infrastructure pull request.

`cloudflared` is a DaemonSet: a connector runs on every Linux cluster node,
including tainted nodes and nodes added later. The tunnel token is shared securely and
never stored in a manifest in plaintext. DNS, public hostnames, tunnel origin
routes, WAF, bot rules and Access policies remain explicit Cloudflare operator
configuration. The private node mesh is WireGuard; K3s Flannel uses `wg0` for
cross-node pod traffic. K3s ServiceLB is disabled; Traefik uses an internal
ClusterIP Service with three host-spread replicas and a two-replica disruption
budget.

## Validation

Before merging, run the repository CI checks: Bash syntax and ShellCheck,
node lifecycle tests, Kustomize builds, platform structure/SOPS tests, Helm
chart rendering and the example app validation script. Update the
[version baseline](versions.md) and relevant runbooks whenever a dependency
pin, supported OS, bootstrap input or operational procedure changes.
