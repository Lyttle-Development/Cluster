# Version baseline

**Checked 23 December 2026.** These are exact pins verified for this
repository, not floating aliases and not a promise that every vendor supports
every provider/OS combination. Update this file, the manifests/bootstrap
checks and affected runbooks together whenever a pin changes.

The current verified Longhorn 1.13 operating-system baseline is Ubuntu 26.04
LTS. Confirm that OS in the selected K3s matrix before provisioning; apt
compatibility is not vendor verification.

## Kubernetes platform

| Component | Pin | Basis |
| --- | --- | --- |
| K3s | `v1.36.7+k3s1` | Latest 1.36 patch verified in the Longhorn 1.13 matrix; keep all servers/agents on the same pin. |
| Traefik chart bundled with K3s | `40.1.8+up40.1.0` (`rancher/mirrored-library-traefik:3.7.19`) | Coupled to the selected K3s release; configured as an internal service with three spread replicas and a two-pod disruption budget. |
| Argo CD Helm chart | `10.20.13` (`v3.6.7`) | Latest chart in the official Argo Helm repository at review. |
| Longhorn Helm chart | `1.13.1` | Latest chart release at review; requires Kubernetes 1.34 or newer. |
| Kured Helm chart | `6.1.0` (`1.23.0`) | Latest chart at review; upstream compatibility lists Kubernetes 1.35–1.37. |
| System Upgrade Controller | `v0.21.1` | Latest upstream release at review; image is digest-pinned. |
| K3s upgrade job image | `v1.36.7-k3s1` | Matches the selected K3s pin; image is digest-pinned. |
| Upgrade-job kubectl | `v1.36.7` | `registry.k8s.io/kubectl`, pinned by multi-architecture digest. |

The K3s `stable` channel currently points at `v1.37.4+k3s1`. This repository
does **not** promote to that newer minor automatically: the checked Longhorn
1.13 compatibility evidence covers Kubernetes 1.36, and K3s 1.36.7 is the
latest patch on that verified line. Re-check Longhorn and K3s support matrices,
OS support, chart compatibility, restore tests and upgrade sequencing before
changing the minor. A newer upstream release is not by itself a safe upgrade.

## Images and build tools

| Component | Pin |
| --- | --- |
| cloudflared | `2026.12.2@sha256:1984c699f48667554b8249e4f4953bf3d217ec20a9f6974a3770fb79712087e4` |
| Headlamp | `v0.47.0@sha256:184b32c5df4ee137cd250dc9a8a70749bc4849b772f2842a56f44480500c43da` |
| SOPS sidecar | `v3.13.3@sha256:857f5a151ac0b2bfc55c1e4e5581d66fb8e268e4d106b38e74191f3bac9d58ea` |
| `traefik/whoami` example | `v1.12.0@sha256:c4717a8d1f0134a7444e24f881160e033991f23027c6c5a9a3f8fd22e70d1d44` |
| App-repository Nginx base | `1.31.7-alpine3.24@sha256:b5047b9b76845eac124358373c6852377c52e4b05834a47647e955dd91cb8f1e` |
| Helm CLI in CI | `v4.3.3` |
| Kustomize in CI | `v5.8.3` |

GitHub workflow references use `actions/checkout@v7`,
`imranismail/setup-kustomize@v3`, `azure/setup-helm@v5`,
`actions/create-github-app-token@v3`, `docker/setup-qemu-action@v4`,
`docker/login-action@v4`,
`docker/setup-buildx-action@v4` and `docker/build-push-action@v7`.
Dependabot tracks workflow action updates weekly.

Argo CD, Longhorn and Kured chart versions pin the chart artifact; images
selected internally by a chart follow that chart's own versioned defaults.
Application images and standalone controller images are pinned directly by
tag and digest. Verify signatures/provenance separately if required by the
deployment threat model.

## Keeping this current

Renovate is configured to check Kubernetes/container images and platform Helm
chart pins weekly, wait three days after a release, and open reviewable update
pull requests. The Renovate GitHub App must be enabled for this repository.
Dependabot checks GitHub Actions weekly. Updates are not auto-merged: check
release notes, compatibility matrices, digests, CI rendering and upgrade
procedures, then update this table and the runbook in the same pull request.
The coupled K3s upgrade image and drain `kubectl` image are intentionally
excluded from automatic updates; update them together with the reviewed Plan
version and compatibility checks.

## Upstream references

* [K3s documentation](https://docs.k3s.io/) and
  [upstream releases](https://github.com/k3s-io/k3s/releases)
* [Longhorn 1.13 support matrix](https://www.suse.com/suse-longhorn/support-matrix/all-supported-versions/longhorn-v1-13-x/)
  and [releases](https://github.com/longhorn/longhorn/releases)
* [Argo CD Helm chart releases](https://github.com/argoproj/argo-helm/releases)
* [Kured Helm chart repository](https://kubereboot.github.io/charts/index.yaml)
* [System Upgrade Controller releases](https://github.com/rancher/system-upgrade-controller/releases)
