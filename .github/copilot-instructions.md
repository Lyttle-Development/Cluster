# Repository instructions for AI contributors

Read `docs/conventions.md` and `docs/versions.md` before changing cluster
configuration. Follow those defaults and update the linked operational docs
when behavior, prerequisites, supported versions or commands change.

* Keep infrastructure declarative and GitOps-managed. Production deployment
  changes go through reviewed Git pull requests; do not use direct `kubectl
  apply` in app deployment scripts or workflows.
* Use lowercase kebab-case paths and descriptive filenames. Do not add numeric
  script prefixes; keep orchestration order explicit in the bootstrap caller.
* Pin release versions exactly. Pin standalone container images to a verified
  release tag and multi-architecture digest. Never introduce `latest`, an
  unverified version, or an unsupported Kubernetes minor. Check official
  release feeds and compatibility matrices; document why a newer release is
  held back. A clearly marked non-deployable template placeholder is allowed
  only when promotion tooling requires and installs a verified tag and digest.
* Never commit plaintext secrets or place credentials in shell arguments,
  workflow output, image layers or logs. The current SOPS integration handles
  platform secrets only; report app-secret requirements instead of creating
  misleading or plaintext manifests.
* Preserve least privilege and secure defaults: non-root containers, dropped
  capabilities, seccomp, no unnecessary service-account token, explicit
  resources and probes, ClusterIP services, and deliberate network policies.
* Keep scripts small, non-interactive, input-validated and fail-closed. Do not
  silently reset existing nodes, firewalls, cluster state, data or Git work.
* Add focused tests for changed behavior. Run the smallest relevant checks,
  then repository CI when changes span configuration, scripts or documentation.
  Do not claim live VPS, Cloudflare, backup or restore validation unless it was
  actually performed.
