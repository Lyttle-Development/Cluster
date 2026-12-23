# Example web application repository

This directory is a self-contained template for a small static frontend
repository. Copy its contents into a **separate GitHub application
repository**; workflows in this nested folder do not run while it remains
inside the cluster-infrastructure repository.

The template builds an unprivileged Nginx image, publishes a commit-tagged
image to GHCR, and proposes deployment by opening a pull request against the
infrastructure repository. It never runs `kubectl apply`.

## First setup

1. Copy this directory's contents to the root of a new application repository.
   Keep `deploy/` and `scripts/` in the app repo. Set the actual public
   hostname in `deploy/ingress.yaml` before the first merge.
2. In the app repository, set Actions variables `INFRA_REPOSITORY` (the
   infrastructure repository name, e.g. `Cluster`), `INFRA_OWNER` if it is
   owned by a different GitHub user/org, and optionally `INFRA_BRANCH`
   (defaults to `main`) and `APP_NAME` (defaults to `example-web`).
3. Create a GitHub App with access to the infrastructure repository and only
   **Contents: read/write** and **Pull requests: read/write** permissions.
   Store its ID as `INFRA_APP_ID` and private key as `INFRA_APP_PRIVATE_KEY`
   in the app repository's Actions secrets. The app workflow exchanges these
   for a short-lived, repository-scoped token.
4. Run `./scripts/validate.sh` locally. Push a reviewed change to `main`.
   Actions tests and publishes a commit-specific GHCR image, then the deploy
   script copies `deploy/` into `apps/<APP_NAME>/` on first use, registers
   that directory in `apps/kustomization.yaml`, updates its image to the
   published tag and digest, and opens an infrastructure pull request.
5. Review and merge the infrastructure pull request. Argo CD syncs it from
   Git. Check the `workloads` Application and rollout before considering the
   deployment complete.
6. Configure the matching public hostname and DNS route in Cloudflare,
   targeting the cluster's Traefik ingress service. Configure WAF, bot
   protections and any Access policy there. This repository cannot create or
   verify Cloudflare account settings.

The GHCR package must be public for this example to pull without a registry
credential; set package visibility in GitHub after its first publication.
For private packages, configure a namespace-scoped image-pull Secret through
an approved secret mechanism. Do not put a token in the app repository or
deployment manifests.

## Local commands

```bash
./scripts/validate.sh
./scripts/render.sh
./scripts/deploy.sh \
  --infra-checkout /path/to/Cluster \
  --repository OWNER/Cluster \
  --app example-web \
  --image ghcr.io/owner/app:COMMIT_SHA@sha256:IMAGE_DIGEST
```

The `deploy/deployment.yaml` image is a deliberately invalid template
placeholder. Never merge it as-is. The deploy script requires a release tag
and SHA-256 digest, replaces the placeholder with that immutable reference,
then opens the pull request.

`validate.sh` requires Kustomize and Docker; `deploy.sh` requires Git, GitHub
CLI (`gh`) authentication, Kustomize and write access to the infrastructure
repository. The deploy script refuses a dirty checkout, validates the image
tag/digest, updates only the app deployment image, validates the rendered
infrastructure Kustomization and opens a PR. It never changes a live cluster.

The sample has no runtime secrets or persistent data. If the real application
needs secrets, stop and configure an approved external/app-secret integration:
the cluster's current SOPS Argo path only manages platform secrets. If the app
stores durable state, choose a database/object store or a Longhorn PVC and
document its backup and restore procedure before deployment.
