#!/usr/bin/env bash
# Decrypt one or more sops-encrypted files or directory trees and run a command
# with the decrypted paths substituted for placeholders.
#
# Usage:
#   script/sops-decrypt.sh DIR_OR_FILE [DIR_OR_FILE...] -- COMMAND [ARGS...]
#
# Each input can be:
#   - a directory: every file under it is decrypted to a temporary tree with
#     the same relative layout
#   - a file: it is decrypted to a temporary file
#
# Placeholders in every argument after `--`:
#   {1}, {2}, ...  path for the Nth input
#   {}             alias for {1}
#   <SECRET>       alias for {1}
#
# Decrypted files live only for the duration of the command and are removed
# when it exits. SOPS_AGE_KEY / SOPS_AGE_KEY_FILE are passed through to sops.
#
# Example (install a host's root-key secrets as extra files):
#   SOPS_AGE_KEY=... script/sops-decrypt.sh secrets/hosts/vm-citrine/root -- \
#       script/onboard-install.sh -H root@1.2.3.4 -c vm-citrine -y --extra-file '{}'
#
# Multiple inputs:
#   script/sops-decrypt.sh secrets/root hosts/vm-citrine/secret.yaml -- \
#       bash -c 'echo "$1"; cat "$2"' _ '{1}' '{2}'
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=script/lib.sh
source "$HERE/lib.sh"

INPUTS=()
RESULTS=()
CMD=()
TMP=""

usage() {
    cat <<'EOF'
Decrypt one or more sops-encrypted files or directory trees and run a command
with decrypted paths substituted for placeholders.

Usage:
  script/sops-decrypt.sh DIR_OR_FILE [DIR_OR_FILE...] -- COMMAND [ARGS...]

Placeholders in arguments after --:
  {1}, {2}, ...  path for the Nth input
  {}             alias for {1}
  <SECRET>       alias for {1}

Examples:
  SOPS_AGE_KEY=... script/sops-decrypt.sh secrets/hosts/vm-citrine/root -- \
      script/onboard-install.sh -H root@1.2.3.4 -c vm-citrine -y --extra-file '{}'

  script/sops-decrypt.sh secrets/root hosts/vm-citrine/secret.yaml -- \
      bash -c 'echo "$1"; cat "$2"' _ '{1}' '{2}'

  SOPS_AGE_KEY_FILE=host.key script/sops-decrypt.sh hosts/vm-citrine/secret.yaml -- \
      cat '{1}'
EOF
}

parse_args() {
    while [ "$#" -gt 0 ]; do
        case "$1" in
            -h|--help) usage; exit 0 ;;
            --)        shift; break ;;
            -*)        die "unknown option before --: $1 (try --help)" ;;
            *)         INPUTS+=("$1"); shift ;;
        esac
    done
    [ "${#INPUTS[@]}" -gt 0 ] || die "at least one DIR_OR_FILE is required"
    [ "$#" -gt 0 ] || die "COMMAND is required after --"
    CMD=("$@")
}

decrypt_tree() {
    local src="$1" dest="$2"
    local count=0 enc rel dst cmd
    while IFS= read -r -d '' enc; do
        rel="${enc#"$src"/}"
        dst="$dest/$rel"
        runcmd mkdir -p "$(dirname "$dst")"
        printf -v cmd 'sops --decrypt %q > %q' "$enc" "$dst"
        runeval "$cmd"
        runcmd chmod 600 "$dst"
        count=$((count + 1))
    done < <(find "$src" -type f -print0)
    [ "$count" -gt 0 ] || die "no files under $src"
    echo "decrypted   : $src ($count file(s)) -> $dest"
}

decrypt_file() {
    local src="$1" dest="$2" cmd
    runcmd mkdir -p "$(dirname "$dest")"
    printf -v cmd 'sops --decrypt %q > %q' "$src" "$dest"
    runeval "$cmd"
    runcmd chmod 600 "$dest"
    echo "decrypted   : $src -> $dest"
}

decrypt_inputs() {
    title
    need sops
    umask 077
    TMP="$(mktemp -d)"
    trap 'rm -rf "$TMP"' EXIT

    local i src dest n
    for i in "${!INPUTS[@]}"; do
        src="${INPUTS[$i]}"
        n=$((i + 1))
        [ -e "$src" ] || die "input does not exist: $src"
        if [ -d "$src" ]; then
            dest="$TMP/input-$n"
            runcmd mkdir -p "$dest"
            decrypt_tree "$src" "$dest"
        elif [ -f "$src" ]; then
            dest="$TMP/input-$n-$(basename "$src")"
            decrypt_file "$src" "$dest"
        else
            die "input must be a regular file or directory: $src"
        fi
        RESULTS[$i]="$dest"
    done
}

run_command() {
    local arg i token value first="${RESULTS[0]}"
    local -a argv=()
    for arg in "$@"; do
        for i in "${!RESULTS[@]}"; do
            token="{$((i + 1))}"
            value="${RESULTS[$i]}"
            arg="${arg//"$token"/$value}"
        done
        arg="${arg//"{}"/$first}"
        arg="${arg//"<SECRET>"/$first}"
        argv+=("$arg")
    done
    runcmd "${argv[@]}"
}

main() {
    parse_args "$@"
    decrypt_inputs
    run_command "${CMD[@]}"
}

main "$@"
