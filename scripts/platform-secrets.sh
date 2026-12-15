#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
umask 077
usage() {
  echo "Usage: $0 create AGE_RECIPIENT TOKEN_FILE R2_ACCESS_ID_FILE R2_SECRET_KEY_FILE CRYPTO_KEY_FILE R2_ENDPOINT_FILE | apply" >&2
  exit 2
}
if ! command -v sops >/dev/null || ! command -v kubectl >/dev/null; then
  echo 'sops and kubectl are required' >&2
  exit 1
fi
case "${1:-}" in
  create)
    [[ $# -eq 7 ]] || usage
    recipient=$2
    for path in "${@:3}"; do
      [[ -f $path && -s $path ]] || { echo "Missing or empty input: $path" >&2; exit 1; }
    done
    grep -Eq '^https://[a-zA-Z0-9-]+(\.(eu|us|fedramp))?\.r2\.cloudflarestorage\.com/?$' "$7" || {
      echo 'R2 endpoint must be the HTTPS account endpoint (optionally with a jurisdiction).' >&2
      exit 1
    }
    # Do not overwrite an existing encrypted recovery key by accident.
    for out in platform/secrets/{cloudflared,longhorn-backup,longhorn-crypto}/secret.enc.yaml; do
      [[ ! -e $out ]] || { echo "Already exists: $out" >&2; exit 1; }
    done
    mkdir -p platform/secrets/{cloudflared,longhorn-backup,longhorn-crypto}
    encrypt() {
      local out=$1
      shift
      if ! kubectl create secret generic "$@" --dry-run=client -o yaml |
        sops encrypt --input-type yaml --output-type yaml --encrypted-regex '^(data|stringData)$' --age "$recipient" /dev/stdin > "$out"; then
        rm -f "$out"
        return 1
      fi
    }
    encrypt platform/secrets/cloudflared/secret.enc.yaml cloudflared-token -n cloudflare --from-file="token=$3"
    backup_args=(longhorn-backup -n longhorn-system --from-file="AWS_ACCESS_KEY_ID=$4" --from-file="AWS_SECRET_ACCESS_KEY=$5" --from-file="AWS_ENDPOINTS=$7")
    encrypt platform/secrets/longhorn-backup/secret.enc.yaml "${backup_args[@]}"
    # The CSI driver defaults to the secret key provider when CRYPTO_KEY_PROVIDER is absent.
    encrypt platform/secrets/longhorn-crypto/secret.enc.yaml longhorn-crypto -n longhorn-system --from-file="CRYPTO_KEY_VALUE=$6" --from-literal=CRYPTO_KEY_PROVIDER=secret
    echo 'Encrypted files created; review ciphertext before committing.'
    ;;
  apply)
    [[ $# -eq 1 ]] || usage
    for file in platform/secrets/{cloudflared,longhorn-backup,longhorn-crypto}/secret.enc.yaml; do
      [[ -f $file ]] || { echo "Missing $file" >&2; exit 1; }
    done
    kubectl create namespace cloudflare --dry-run=client -o yaml | kubectl apply --server-side -f -
    kubectl create namespace longhorn-system --dry-run=client -o yaml | kubectl apply --server-side -f -
    for file in platform/secrets/{cloudflared,longhorn-backup,longhorn-crypto}/secret.enc.yaml; do
      sops decrypt "$file" | kubectl apply --server-side --field-manager=platform-secrets -f -
    done
    echo 'Emergency manual apply complete; Argo will restore Git state when available.'
    ;;
  *) usage ;;
esac
