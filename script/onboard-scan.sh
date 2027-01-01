#!/usr/bin/env bash
# Step 2/3: generate hardware-configuration.nix from a kexec'd NixOS installer.
#
# Read-only on the target: it only runs `nixos-generate-config
# --show-hardware-config --no-filesystems` over SSH and writes the result to
# <DIR>/hardware-configuration.nix, creating <DIR> with `mkdir -p` if needed.
# This script is independent of any repo layout: -d is simply the output
# directory. --no-filesystems leaves disk layouts to disko or hand-written
# fileSystems entries.
#
# Optional step: if the file already exists it is left alone unless -F/--force
# is given.
#
# Usage:
#   script/onboard-scan.sh -H root@1.2.3.4 -p 22 -d hosts/vm-citrine/_nixos
#   script/onboard-scan.sh -H root@1.2.3.4 -d ./hardware -F
#
# Flags:
#   -H, --target  root@IP      target host (the kexec installer)  (required)
#   -p, --ssh-port PORT        SSH port on the kexec host        (default 22)
#   -d, --dir DIR              output directory                  (required)
#   -i, --identity FILE        SSH private key                   (default ~/.ssh/id_ed25519)
#   -F, --force                overwrite an existing file
#   -h, --help
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=script/lib.sh
source "$HERE/lib.sh"

TARGET="${TARGET:-}"
PORT="${PORT:-22}"
OUT_DIR="${OUT_DIR:-}"
IDENTITY="${IDENTITY:-}"
FORCE=0
OUT=""
SSH_OPTS=()

usage() {
    cat <<'EOF'
Step 2/3: generate hardware-configuration.nix from the kexec NixOS installer.

Read-only on the target; writes <DIR>/hardware-configuration.nix locally,
creating <DIR> with mkdir -p if needed. Existing files are skipped unless
-F/--force is given.

Usage:
  script/onboard-scan.sh -H root@1.2.3.4 -p 22 -d hosts/vm-citrine/_nixos
  script/onboard-scan.sh -H root@1.2.3.4 -d ./hardware -F

Flags:
  -H, --target  root@IP      target host (the kexec installer)  (required)
  -p, --ssh-port PORT        SSH port on the kexec host        (default 22)
  -d, --dir DIR              output directory                  (required)
  -i, --identity FILE        SSH private key                   (default ~/.ssh/id_ed25519)
  -F, --force                overwrite an existing file
  -h, --help
EOF
}

parse_args() {
    while [ "$#" -gt 0 ]; do
        case "$1" in
            -H|--target)    TARGET="${2:?--target needs a value}"; shift 2 ;;
            -p|--ssh-port)  PORT="${2:?--ssh-port needs a value}"; shift 2 ;;
            -d|--dir)       OUT_DIR="${2:?--dir needs a value}"; shift 2 ;;
            -i|--identity)  IDENTITY="${2:?--identity needs a value}"; shift 2 ;;
            -F|--force)     FORCE=1; shift ;;
            -h|--help)      usage; exit 0 ;;
            *)              die "unknown argument: $1 (try --help)" ;;
        esac
    done
}

resolve() {
    title
    normalize_target
    resolve_identity
    [ -n "$OUT_DIR" ] || die "--dir is required (e.g. -d hosts/vm-citrine/_nixos)"
    OUT="${OUT_DIR%/}/hardware-configuration.nix"
    SSH_OPTS=(
        -i "$IDENTITY"
        -p "$PORT"
        -o IdentitiesOnly=yes
        -o UserKnownHostsFile=/dev/null
        -o StrictHostKeyChecking=no
    )
    echo "target      : $TARGET:$PORT"
    echo "identity    : $IDENTITY"
    echo "write       : $OUT"
}

check_env() {
    title
    local c
    for c in ssh ssh-keygen; do need "$c"; done
}

generate_hardware_config() {
    title
    if [ -s "$OUT" ] && [ "$FORCE" != 1 ]; then
        echo "hardware config already present, skipping: $OUT"
        echo "(pass -F/--force to regenerate)"
        return 0
    fi

    runcmd mkdir -p "$OUT_DIR"

    # nixos-anywhere does the same on its own: strip filesystems, keep the
    # machine facts (kernel modules, CPU, platform). The kexec host is read
    # only; all side effects happen here locally.
    local cmd arg
    printf -v cmd 'ssh'
    for arg in "${SSH_OPTS[@]}"; do
        printf -v cmd '%s %q' "$cmd" "$arg"
    done
    printf -v cmd '%s %q nixos-generate-config --show-hardware-config --no-filesystems > %q' \
        "$cmd" "$TARGET" "$OUT.part"
    runeval "$cmd"

    [ -s "$OUT.part" ] || die "nixos-generate-config on $TARGET produced no hardware config"
    runcmd mv "$OUT.part" "$OUT"

    echo "wrote       : $OUT"
}

main() {
    parse_args "$@"
    resolve
    check_env
    generate_hardware_config
}

main "$@"
