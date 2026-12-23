#!/usr/bin/env bash
set -euo pipefail

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
repo_dir=$(cd -- "$script_dir/.." && pwd)
command -v kustomize >/dev/null || {
    echo 'kustomize is required; see docs/versions.md for the pinned version.' >&2
    exit 1
}
command -v docker >/dev/null || {
    echo 'docker is required to validate the container build.' >&2
    exit 1
}
for script in "$script_dir"/*.sh; do
    bash -n "$script"
done
kustomize build "$repo_dir/deploy" >/dev/null
docker build --pull --tag example-web:validation "$repo_dir"
docker run --rm --read-only --tmpfs /tmp \
    --entrypoint nginx example-web:validation -t
printf '%s\n' 'Application manifests, scripts and container build validated.'
