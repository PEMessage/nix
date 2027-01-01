# shellcheck shell=bash
# Shared plumbing for the onboard-kexec.sh -> onboard-scan.sh -> onboard-install.sh pipeline.
# Source after setting HERE and REPO.

# -- helpers ---------------------------------------------------------------

die() { echo "error: $*" >&2; exit 1; }

need() { command -v "$1" >/dev/null 2>&1 || die "missing required command: $1"; }

runcmd() {
    echo "Running: $*"
    "$@"
}

runeval() {
    echo "Running: $*"
    eval "$*"
}

title() {
    echo "=========================="
    echo "${FUNCNAME[1]}"
    echo "=========================="
}

# -- validation ------------------------------------------------------------

normalize_target() {
    [ -n "$TARGET" ] || die "--target root@IP is required"
    case "$TARGET" in
        *@*) : ;;
        *)   TARGET="root@$TARGET" ;;
    esac
    [ -n "${TARGET##*@}" ] || die "could not parse a host out of --target '$TARGET'"
}

validate_hosts_dir() {
    case "$HOSTS_DIR" in
        *[!A-Za-z0-9._/-]*) die "--hosts-dir may only contain [A-Za-z0-9._/-]" ;;
    esac
    [[ "$HOSTS_DIR" != *..* ]] || die "--hosts-dir must not contain '..'"
}

validate_alias() {
    case "$ALIAS" in
        *[!A-Za-z0-9._-]*) die "--alias may only contain [A-Za-z0-9._-]" ;;
    esac
    [[ "$ALIAS" != *..* ]] || die "--alias must not contain '..'"
}

# The operator's key is uploaded during kexec and stays authorized in the
# in-RAM NixOS installer, so the later onboard-scan.sh/onboard-install.sh runs can connect
# without a password.
resolve_identity() {
    IDENTITY="${IDENTITY:-$HOME/.ssh/id_ed25519}"
    [ -f "$IDENTITY" ] || \
        die "SSH identity not found: $IDENTITY (pass -i/--identity or create one with ssh-keygen)"
    ssh-keygen -y -f "$IDENTITY" >/dev/null 2>&1 || \
        die "not a usable SSH private key: $IDENTITY"
}
