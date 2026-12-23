#!/usr/bin/env bash
set -euo pipefail

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
command -v kustomize >/dev/null || {
    echo 'kustomize is required; see docs/versions.md for the pinned version.' >&2
    exit 1
}
kustomize build "$script_dir/../deploy"
