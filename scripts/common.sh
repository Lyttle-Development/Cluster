#!/usr/bin/env bash
# ==============================================================================
# Common Helper Utilities for Cluster Scripts
# ==============================================================================

set -euo pipefail

# Colors for terminal output
# shellcheck disable=SC2034
RED='\033[0;31m'
# shellcheck disable=SC2034
GREEN='\033[0;32m'
# shellcheck disable=SC2034
YELLOW='\033[1;33m'
# shellcheck disable=SC2034
BLUE='\033[0;34m'
# shellcheck disable=SC2034
CYAN='\033[0;36m'
# shellcheck disable=SC2034
NC='\033[0m' # No Color

info() {
    echo -e "${BLUE}[INFO]${NC} $*"
}

success() {
    echo -e "${GREEN}[SUCCESS]${NC} $*"
}

warn() {
    echo -e "${YELLOW}[WARN]${NC} $*"
}

error() {
    echo -e "${RED}[ERROR]${NC} $*" >&2
}

fatal() {
    echo -e "${RED}[FATAL]${NC} $*" >&2
    exit 1
}

# Ensure script is run as root
check_root() {
    if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
        fatal "This script must be run as root (use sudo)."
    fi
}

# Verify OS compatibility
check_os() {
    if [[ ! -f /etc/os-release ]]; then
        fatal "Cannot determine OS: /etc/os-release not found."
    fi

    # shellcheck source=/dev/null
    source /etc/os-release

    info "Detected Operating System: ${NAME:-Unknown} ${VERSION_ID:-Unknown} (${ID:-unknown})"

    if [[ "${ID:-}" != "debian" && "${ID:-}" != "ubuntu" ]]; then
        fatal 'Only Debian/Ubuntu-family hosts are supported by these apt-based scripts.'
    fi
    if [[ "${ID:-}" != "ubuntu" || "${VERSION_ID:-}" != "26.04" ]]; then
        warn 'Ubuntu 26.04 LTS is the verified Longhorn 1.13 OS baseline; validate other Debian/Ubuntu releases against the selected K3s and Longhorn support matrices.'
    fi
}

# Load environment configuration if available
load_env() {
    local env_file="${1:-/etc/cluster-node.env}"
    if [[ -f "${env_file}" ]]; then
        info "Loading configuration from ${env_file}..."
        set -a
        # shellcheck source=/dev/null
        source "${env_file}"
        set +a
    fi
}

# Lifecycle configuration is trusted shell code and must not be writable by others.
load_node_config() {
    local file="$1"
    trusted_file "$file"
    # shellcheck source=/dev/null
    source "$file"
}

trusted_file() {
    local file=$1 dir mode owner
    [[ "$file" == /* && -f "$file" && ! -L "$file" ]] || fatal "Expected an absolute regular file: $file"
    owner=$(stat -c %u "$file"); mode=$(stat -c %a "$file")
    [[ "$owner" == 0 && "$mode" == 600 ]] || fatal "$file must be root-owned and mode 0600"
    dir=$(dirname "$file")
    while :; do
        [[ ! -L "$dir" && $(stat -c %u "$dir") == 0 ]] || fatal "Untrusted directory: $dir"
        mode=$(stat -c %a "$dir")
        (( (8#$mode & 8#022) == 0 )) || fatal "Directory is writable by other users: $dir"
        [[ "$dir" == / ]] && break
        dir=$(dirname "$dir")
    done
}
