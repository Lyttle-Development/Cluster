#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
for cmd in kubectl helm sops python3; do command -v "$cmd" >/dev/null || { echo "$cmd is required" >&2; exit 1; }; done
# Fail closed: backups must be intentionally configured before creating storage.
if ! grep -Eq "^[[:space:]]*backupTarget: *['\"]?s3://[^@/'\"[:space:]]+@auto/[^'\"[:space:]]*" platform/values/longhorn.yaml; then
  echo 'Set defaultBackupStore.backupTarget to s3://BUCKET@auto/PREFIX in platform/values/longhorn.yaml first.' >&2
  exit 1
fi
kubectl cluster-info >/dev/null
if ! kubectl version -o json | python3 -c 'import json,re,sys; v=json.load(sys.stdin)["serverVersion"]["gitVersion"]; m=re.match(r"^v(\d+)\.(\d+)\.", v); sys.exit(0 if m and (int(m[1]), int(m[2])) >= (1, 34) else 1)'; then
  echo 'Longhorn 1.13.1 requires Kubernetes >=1.34; verify the server version and see the runbook.' >&2
  exit 1
fi
: "${SOPS_AGE_KEY_FILE:?Set SOPS_AGE_KEY_FILE to the age identity file}"
[[ -s $SOPS_AGE_KEY_FILE ]] || { echo 'Missing age identity file.' >&2; exit 1; }
for file in platform/secrets/{cloudflared,longhorn-backup,longhorn-crypto}/secret.enc.yaml; do
  [[ -s $file ]] || { echo "Missing encrypted file $file" >&2; exit 1; }
  sops decrypt "$file" >/dev/null || { echo "Cannot decrypt $file" >&2; exit 1; }
done
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply --server-side -f -
kubectl create secret generic argocd-sops-age -n argocd --from-file="keys.txt=$SOPS_AGE_KEY_FILE" --dry-run=client -o yaml |
  kubectl apply --server-side --field-manager=platform-bootstrap -f -
if helm status argocd -n argocd >/dev/null 2>&1; then
  version=$(helm list -n argocd -o json | python3 -c 'import json,sys; x=json.load(sys.stdin); print(next((r["chart"] for r in x if r["name"]=="argocd"), ""))')
  [[ $version == argo-cd-10.20.13 ]] || { echo "Existing Argo release $version differs; perform a planned upgrade, not bootstrap." >&2; exit 1; }
else
  helm install argocd argo-cd --repo https://argoproj.github.io/argo-helm --version 10.20.13 -n argocd -f platform/values/argocd.yaml --wait --timeout 15m
fi
kubectl apply --server-side -f platform/root.yaml
printf '%s\n' 'Root application applied. Review and manually sync the longhorn and argocd Applications; see platform/runbook.md.'
