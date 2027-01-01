#!/usr/bin/env bash
# Step 1/3: kexec a remote Linux host into the in-RAM NixOS installer.
#
# Needs no nixosConfiguration: it only fetches the kexec tarball locally (so
# the target never has to reach GitHub) and runs nixos-anywhere's `kexec`
# phase. The operator's SSH key (-i) is uploaded to the target and imported by
# the installer, so onboard-scan.sh and onboard-install.sh can log in afterwards.
#
# The target's disks are NOT touched here; they are wiped only by onboard-install.sh.
#
# Usage:
#   ROOT_PASS='...' script/onboard-kexec.sh -H root@1.2.3.4 -p 22 -P 22 -y
#   script/onboard-kexec.sh -H root@1.2.3.4
#
# ROOT_PASS is the original system's root password (the cloud image login).
# It is read from $ROOT_PASS or prompted for on a tty and never accepted as an
# argv flag.
#
# Flags:
#   -H, --target  root@IP       target host                  (required)
#   -p, --ssh-port PORT         port on the original system  (default 22)
#   -P, --post-kexec-port PORT  public port reaching guest:22 (default 22)
#   -i, --identity FILE         SSH private key to authorize (default ~/.ssh/id_ed25519)
#   -F, --force                 re-download the kexec tarball
#   -y, --yes                   skip the kexec confirmation
#   -h, --help
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
# shellcheck source=script/lib.sh
source "$HERE/lib.sh"

WORK="${WORK:-/tmp/nixos-onboard}"
TARGET="${TARGET:-}"
PORT="${PORT:-22}"
POST_KEXEC_PORT="${POST_KEXEC_PORT:-22}"
IDENTITY="${IDENTITY:-}"
ARCH="${ARCH:-x86_64-linux}"
ROOT_PASS="${ROOT_PASS:-}"
ASSUME_YES="${ASSUME_YES:-0}"
FORCE=0
RELEASE=""
KEXEC="${KEXEC:-}"
KEXEC_URL=""

trap 'unset ROOT_PASS SSHPASS 2>/dev/null || true' EXIT

usage() {
    cat <<'EOF'
Step 1/3: kexec a remote host into the NixOS installer (disks untouched).

Usage:
  ROOT_PASS='...' script/onboard-kexec.sh -H root@1.2.3.4 -p 22 -P 22 -y
  script/onboard-kexec.sh -H root@1.2.3.4

Flags:
  -H, --target  root@IP       target host                  (required)
  -p, --ssh-port PORT         port on the original system  (default 22)
  -P, --post-kexec-port PORT  public port reaching guest:22 (default 22)
  -i, --identity FILE         SSH private key to authorize (default ~/.ssh/id_ed25519)
  -F, --force                 re-download the kexec tarball
  -y, --yes                   skip the kexec confirmation
  -h, --help

The installer always listens on 22 inside the guest; -P is the public port that
reaches guest:22 (22 on a 1:1 NAT endpoint). Only needed when the provider maps
ports.

Next steps after this succeeds:
  script/onboard-scan.sh -H root@IP -p <post-kexec-port> -d <output-dir>
  script/onboard-install.sh  -H root@IP -p <post-kexec-port> -c <config>
EOF
}

parse_args() {
    while [ "$#" -gt 0 ]; do
        case "$1" in
            -H|--target)        TARGET="${2:?--target needs a value}"; shift 2 ;;
            -p|--ssh-port)      PORT="${2:?--ssh-port needs a value}"; shift 2 ;;
            -P|--post-kexec-port)
                                POST_KEXEC_PORT="${2:?--post-kexec-port needs a value}"; shift 2 ;;
            -i|--identity)      IDENTITY="${2:?--identity needs a value}"; shift 2 ;;
            -F|--force)         FORCE=1; shift ;;
            -y|--yes)           ASSUME_YES=1; shift ;;
            -h|--help)          usage; exit 0 ;;
            *)                  die "unknown argument: $1 (try --help)" ;;
        esac
    done
}

resolve_kexec() {
    # Follow the nixpkgs branch pinned in flake.nix so the bootstrap image and
    # the installed system stay in step.
    RELEASE="$(sed -n 's/.*nixpkgs?ref=\([A-Za-z0-9._-]*\).*/\1/p' "$REPO/flake.nix" | sed -n '1p')"
    RELEASE="${RELEASE:-nixos-26.11}"

    KEXEC="${KEXEC:-$WORK/nixos-kexec-installer-$ARCH.tar.gz}"
    KEXEC_URL="https://github.com/nix-community/nixos-images/releases/download/$RELEASE/nixos-kexec-installer-noninteractive-$ARCH.tar.gz"
}

resolve() {
    title
    normalize_target
    resolve_identity
    resolve_kexec
    echo "target      : $TARGET:$PORT (post-kexec via $POST_KEXEC_PORT)"
    echo "identity    : $IDENTITY"
    echo "kexec       : $RELEASE ($ARCH)"
    echo "work dir    : $WORK"
}

check_env() {
    title
    local c
    for c in nix git curl tar ssh ssh-keygen sshpass; do need "$c"; done
    [ -f "$REPO/flake.nix" ] || die "no flake.nix under $REPO"
}

ensure_password() {
    title
    if [ -n "$ROOT_PASS" ]; then
        return 0
    fi
    [ -t 0 ] || die "ROOT_PASS is unset and stdin is not a tty"
    local confirm
    read -r -s -p "root password for $TARGET: " ROOT_PASS || true
    echo
    read -r -s -p "confirm password: " confirm || true
    echo
    [ -n "$ROOT_PASS" ] || die "password must not be empty"
    [ "$ROOT_PASS" = "$confirm" ] || die "passwords do not match"
}

fetch_kexec() {
    title
    runcmd mkdir -p "$WORK"
    if [ -s "$KEXEC" ] && [ "$FORCE" != 1 ]; then
        echo "kexec tarball already present, not re-downloading"
    else
        runcmd curl -fL --retry 3 --retry-delay 2 -o "$KEXEC.part" "$KEXEC_URL"
        runcmd mv "$KEXEC.part" "$KEXEC"
    fi
    runcmd ls -lh "$KEXEC"

    # Magic-byte check: a captive portal / error page otherwise sails through.
    local magic
    magic="$(head -c 2 "$KEXEC" | od -An -tx1 | tr -d ' \n')"
    [ "$magic" = "1f8b" ] || die "$KEXEC is not a gzip tarball (bad magic '$magic')"
}

confirm() {
    title
    [ "$ASSUME_YES" = 1 ] && return 0
    [ -t 0 ] || die "refusing to kexec $TARGET without confirmation; pass -y"
    echo "This will kexec $TARGET:$PORT into the NixOS installer."
    echo "The running system is replaced; target disks are not touched."
    local reply
    read -r -p "Continue? [y/N] " reply || true
    case "$reply" in
        [Yy]|[Yy][Ee][Ss]) : ;;
        *) die "aborted" ;;
    esac
}

kexec_target() {
    title
    export SSHPASS="$ROOT_PASS"
    # nixos-anywhere still requires --flake even for --phases kexec, but with
    # --build-on local and --no-substitute-on-destination this path never
    # evaluates the flake, so the attribute name is just a placeholder.
    #
    # -i uploads our persistent operator key; the kexec installer imports it
    # from the old /root/.ssh/authorized_keys, letting steps 2 and 3 log in.
    runcmd nix run github:nix-community/nixos-anywhere -- \
        --flake "$REPO#kexec-only" \
        --target-host "$TARGET" \
        --ssh-port "$PORT" \
        --post-kexec-ssh-port "$POST_KEXEC_PORT" \
        --phases kexec \
        --build-on local \
        --no-substitute-on-destination \
        --env-password \
        -i "$IDENTITY" \
        --kexec "$KEXEC"

    echo
    echo "kexec complete. Next:"
    echo "  script/onboard-scan.sh -H $TARGET -p $POST_KEXEC_PORT -d <output-dir>"
    echo "  script/onboard-install.sh  -H $TARGET -p $POST_KEXEC_PORT -c <config>"
}

main() {
    parse_args "$@"
    resolve
    check_env
    ensure_password
    fetch_kexec
    confirm
    kexec_target
}

main "$@"
