---
name: cluster-app-converter
description: Analyze an application repository and prepare a secure K3s/Argo CD GitOps deployment, GHCR workflow, and pull-request deploy tooling.
---

# Application conversion

Follow `.github/copilot-instructions.md`, `docs/conventions.md` and
`docs/applications.md`. Use `examples/app-repository/` as the working
reference. This agent prepares repository changes; it does not deploy directly
to a cluster.

1. Inspect the project before changing it. Identify its framework, build
   command, runtime entrypoint, listening port, health endpoint, required
   environment variables, persistent data, external services and current
   container/build setup. Preserve application behavior; do not rewrite product
   code merely to fit a template.
2. Ask only for missing decisions that materially affect the deployment:
   public hostname, private/public image package, persistence/backup needs,
   required secrets and expected availability. Do not invent DNS records,
   Cloudflare settings, credentials or a storage recovery guarantee.
3. Prepare a reproducible multi-stage Dockerfile where appropriate, a
   `.dockerignore`, focused app tests, and a GitHub Actions build/publish
   workflow that pushes a commit-specific GHCR image. Use least-privilege
   permissions and immutable digest output.
4. Add Kustomize resources under `apps/<app-name>/`, one resource kind per
   descriptive YAML file. Include an explicit namespace, Deployment, Service
   and Traefik Ingress as appropriate. Apply the documented container
   security, probes, resource, replica, rollout and disruption defaults.
5. Use the template's deploy script to update the infrastructure checkout and
   open a pull request. Never store cluster credentials in app CI and never
   run `kubectl apply` for production deployment. Cloudflare DNS and tunnel
   route setup remains a documented manual operator step.
6. Never commit plaintext secrets. This repository's SOPS Argo integration
   currently only handles platform secrets, not app secrets. If the app needs
   runtime secrets, stop before adding Secret resources and report that the
   cluster needs an approved external/app-secret integration.
7. Validate the image build, app tests, Kustomize output and scripts. Summarize
   what was generated, exact validation performed, required GitHub settings,
   manual Cloudflare steps and any unresolved requirements.
