# Deploying an application

The `workloads` Argo CD Application follows `apps/kustomization.yaml`.
Create a per-application directory under `apps/` with a `kustomization.yaml`,
one resource per descriptive YAML file, an application namespace, Deployment,
ClusterIP Service and Traefik Ingress. Register the directory in the root
Kustomization. Use `apps/whoami/` as a small example; change its hostname and
container image. Review and merge your change, then inspect the Application
and rollout in Argo CD. Automatic sync is not the same as a successful
rollout: check pod events, readiness, DNS and tunnel routes.

The [self-contained app repository template](../examples/app-repository/)
contains a frontend image, GHCR publishing workflow and GitOps PR deploy
script. The Copilot [project-conversion agent](../.github/agents/cluster-app-converter.agent.md)
can analyze an existing app and prepare this structure.

For applications with data, choose a persistence strategy deliberately.
`longhorn-encrypted` is intended for Kubernetes PVCs. Object storage and
managed databases are alternatives when the app supports them. State and
backup consistency are application-specific; see the platform runbook.

## Publishing from an app repository

In the application repository, use GitHub Actions to test, build and push an
immutable image tag or digest to GHCR. Then open a pull request changing the
image in this infrastructure repository. Merge only after checks pass; Argo
pulls the reviewed change. Do not grant the image-building workflow cluster
administrator credentials. A cross-repository PR needs a suitably scoped
GitHub App or fine-grained token; the default `GITHUB_TOKEN` ordinarily does
not grant write access to another repository.

For private GHCR packages, configure registry access for the Kubernetes
namespace and protect the image-pull secret just like other credentials.
Grant only package read access, test a pull from every node, and plan
credential rotation. Avoid using `latest`: its contents can change without a
declarative change in Git.

Production deployment is GitOps-only: the template deploy script updates or
creates the app path in an infrastructure checkout and opens a pull request.
It never runs `kubectl apply`. The current SOPS Argo integration is limited to
platform secrets; app-specific secret reconciliation is not yet wired. Never
commit plaintext app secrets. If a conversion needs runtime secrets, stop and
configure a supported external secret source before merging its manifests.

## Exposure and resilience

For public apps, explicitly configure the hostname, DNS and tunnel route to
Traefik in Cloudflare. Configure suitable WAF, bot and rate-limiting rules
there and test both legitimate and hostile traffic. Cloudflare plan
capabilities and limits vary; don't assume all protections are included.

The Cloudflare Tunnel has one `cloudflared` connector on each Linux node.
Cloudflare routes through available connector connections; its origin is an
internal ClusterIP Traefik Service that balances to three replicas spread across hosts.
Its disruption budget keeps two replicas available during a voluntary node
drain. This is not a public load balancer for the Kubernetes API, nor a
guarantee against provider, cluster-network or application failures.

Use readiness and liveness probes, resource requests/limits, at least two
replicas for stateless services where possible, and node spread. Design safe
rollouts and disruption budgets for the app. A workload that cannot fit on
the two surviving nodes will not remain available after one fails.
Apply least-privilege RBAC and avoid mounting a service-account token when
the application doesn't need Kubernetes API access.

The Cloudflare connector is a DaemonSet on every Linux node. Public hostnames
still require an explicit tunnel origin route to
`http://traefik.kube-system.svc.cluster.local:80`, DNS and WAF/Access policy.
Connector availability is not the same as application replica, storage or
ingress-controller availability.
