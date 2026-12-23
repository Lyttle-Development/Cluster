#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat <<'HELP'
Usage: deploy.sh --infra-checkout PATH --repository OWNER/REPO --app NAME --image GHCR_IMAGE:TAG@sha256:DIGEST [--base BRANCH]

Creates or updates apps/NAME in the infrastructure checkout and opens a PR.
Requires git, gh, kustomize, an authenticated GitHub CLI session, and a clean
infrastructure checkout. Never applies resources to a live cluster.
HELP
}

infra_checkout=''
repository=''
app=''
image=''
base=${CLUSTER_BASE_BRANCH:-main}
while (($#)); do
    case "$1" in
        --infra-checkout|--repository|--app|--image|--base)
            (($# >= 2)) || { usage >&2; exit 2; }
            option=$1 value=$2
            shift 2
            case "$option" in
                --infra-checkout) infra_checkout=$value ;;
                --repository) repository=$value ;;
                --app) app=$value ;;
                --image) image=$value ;;
                --base) base=$value ;;
            esac
            ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
    esac
done

[[ $infra_checkout == /* && -d $infra_checkout ]] || {
    echo '--infra-checkout must be an existing absolute path.' >&2
    exit 2
}
[[ $repository =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || {
    echo '--repository must be OWNER/REPO.' >&2
    exit 2
}
[[ $app =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ && ${#app} -le 63 ]] || {
    echo '--app must be a lowercase DNS-compatible name.' >&2
    exit 2
}
[[ $base =~ ^[A-Za-z0-9._/-]+$ ]] || {
    echo '--base must be a simple Git branch name.' >&2
    exit 2
}
[[ $image =~ ^ghcr\.io/[a-z0-9][a-z0-9._-]*/[a-z0-9][a-z0-9._-]*:[A-Za-z0-9_.-]+@sha256:[a-f0-9]{64}$ ]] || {
    echo '--image must be a lowercase GHCR image with a release tag and sha256 digest.' >&2
    exit 2
}
for command in git gh kustomize python3; do
    command -v "$command" >/dev/null || {
        echo "$command is required." >&2
        exit 1
    }
done
git -C "$infra_checkout" rev-parse --show-toplevel >/dev/null
[[ -z $(git -C "$infra_checkout" status --porcelain --untracked-files=all) ]] || {
    echo 'Infrastructure checkout must be clean; commit or move existing changes first.' >&2
    exit 1
}
gh auth status >/dev/null

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
template_dir=$(cd -- "$script_dir/../deploy" && pwd)
infra_root=$(git -C "$infra_checkout" rev-parse --show-toplevel)
repository=$(printf '%s' "$repository" | tr '[:upper:]' '[:lower:]')
remote=$(git -C "$infra_root" remote get-url origin | tr '[:upper:]' '[:lower:]')
case "$remote" in
    "https://github.com/$repository"|"https://github.com/$repository.git" \
    |"git@github.com:$repository"|"git@github.com:$repository.git" \
    |"ssh://git@github.com/$repository"|"ssh://git@github.com/$repository.git") ;;
    *) echo "Infrastructure checkout origin does not match $repository." >&2; exit 1 ;;
esac
git -C "$infra_root" fetch origin "$base"
if git -C "$infra_root" show-ref --verify --quiet "refs/heads/$base"; then
    git -C "$infra_root" switch "$base"
else
    git -C "$infra_root" switch --track -c "$base" "origin/$base"
fi
git -C "$infra_root" pull --ff-only origin "$base"
[[ -z $(git -C "$infra_root" status --porcelain --untracked-files=all) ]] || {
    echo 'Infrastructure checkout changed while updating the base branch; inspect it before continuing.' >&2
    exit 1
}

target="$infra_root/apps/$app"
[[ ! -L $target ]] || { echo "Refusing to follow a symlink at apps/$app." >&2; exit 1; }
if [[ ! -e $target ]]; then
    mkdir -p "$target"
    cp -R "$template_dir/." "$target/"
    python3 - "$target" "$app" <<'PY'
from pathlib import Path
import sys

directory = Path(sys.argv[1])
name = sys.argv[2]
for path in directory.glob("*.yaml"):
    text = path.read_text(encoding="utf-8")
    path.write_text(text.replace("example-web", name), encoding="utf-8")
PY
fi
[[ -f $target/kustomization.yaml && -f $target/deployment.yaml ]] || {
    echo "Expected a Kustomize app with deployment.yaml at apps/$app." >&2
    exit 1
}
[[ ! -L $target/deployment.yaml && ! -L "$infra_root/apps/kustomization.yaml" ]] || {
    echo 'Refusing to follow a symlink in the deployment path.' >&2
    exit 1
}

python3 - "$target/deployment.yaml" "$image" <<'PY'
from pathlib import Path
import re
import sys

path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")
updated, count = re.subn(r"(?m)^(\s*image:\s*).+$", lambda match: match.group(1) + sys.argv[2], text)
if count != 1:
    raise SystemExit(f"{path} must contain exactly one container image; found {count}")
path.write_text(updated, encoding="utf-8")
PY

python3 - "$infra_root/apps/kustomization.yaml" "$app" <<'PY'
from pathlib import Path
import re
import sys

path = Path(sys.argv[1])
name = sys.argv[2]
lines = path.read_text(encoding="utf-8").splitlines()
try:
    start = lines.index("resources:")
except ValueError as error:
    raise SystemExit(f"{path} must have a top-level resources list") from error
end = start + 1
while end < len(lines) and (not lines[end].strip() or re.fullmatch(r"  - [^\s#]+", lines[end])):
    end += 1
items = [line[4:] for line in lines[start + 1:end] if re.fullmatch(r"  - [^\s#]+", line)]
if len(items) != sum(1 for line in lines[start + 1:end] if line.startswith("  - ")):
    raise SystemExit(f"{path} resources must use one two-space relative path per line")
if name not in items:
    items.append(name)
lines[start + 1:end] = [f"  - {item}" for item in sorted(set(items))]
path.write_text("\n".join(lines) + "\n", encoding="utf-8")
PY

kustomize build "$infra_root/apps" >/dev/null
git -C "$infra_root" switch -c "deploy/$app-$(date -u +%Y%m%d%H%M%S)"
git -C "$infra_root" add -- "apps/$app" apps/kustomization.yaml
if git -C "$infra_root" diff --cached --quiet; then
    echo 'No deployment changes to submit.' >&2
    exit 1
fi
short_image=${image##*:}
git -C "$infra_root" -c user.name='github-actions[bot]' \
    -c user.email='41898282+github-actions[bot]@users.noreply.github.com' \
    commit -m "chore(deploy): update $app image to ${short_image:0:12}"
branch=$(git -C "$infra_root" branch --show-current)
git -C "$infra_root" push --set-upstream origin "$branch"
gh pr create --repo "$repository" --base "$base" --head "$branch" \
    --title "Deploy $app image" \
    --body "Update \`$app\` to the reviewed GHCR image \`$image\`. Argo CD will reconcile this change after merge."
