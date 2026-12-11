#!/usr/bin/env bash
# Make Wine-drawn window captions and dialogs render CJK text in the
# Honkers Railway Launcher's Wine prefix.
#
# Why this is needed: under Wine Wayland there is no window manager, so Wine
# paints its own Win32 caption. The caption face comes from
# HKCU\Control Panel\Desktop\WindowMetrics\CaptionFont, which defaults to
# "Tahoma". Tahoma has no CJK glyphs, and Wine's built-in SystemLink fallbacks
# point at SimSun / MSYH / MSJH files that do not exist in this prefix, so
# every Chinese character in a window title becomes a tofu box. The game's own
# UI is unaffected: it renders with its embedded fonts.
#
# The fix is a FontSubstitutes entry mapping Tahoma (and the shell dialog
# faces) to an installed CJK family. Wine deliberately ignores SystemLink
# entries for names that are substituted, so FontSubstitutes is both the
# simpler and the intended mechanism.
#
# Idempotent. The registry change is picked up by newly started Wine
# processes, so restart the launcher/game afterwards.
#
# Usage:
#   honkai-star-rail-font-fix
#   honkai-star-rail-font-fix --prefix ~/.local/share/honkers-railway-launcher/prefix
#   honkai-star-rail-font-fix --wine /path/to/runner/bin/wine --family "Noto Sans CJK SC"
#
# Defaults come from the launcher's config.json (game.wine.prefix and
# game.wine.selected), so a plain run fixes the prefix the launcher uses.
set -euo pipefail

LAUNCHER_DIR="${LAUNCHER_DIR:-$HOME/.local/share/honkers-railway-launcher}"
CONFIG="${CONFIG:-$LAUNCHER_DIR/config.json}"

PREFIX="${PREFIX:-}"
WINE="${WINE:-}"
FAMILY="${FAMILY:-Noto Sans CJK SC}"
FONT_FILE="${FONT_FILE:-}"

# Faces Wine uses for window captions (CaptionFont) and common Win32 dialogs.
SUBSTITUTED_FACES=("Tahoma" "MS Shell Dlg" "MS Shell Dlg 2")

FONTS_KEY='HKLM\Software\Microsoft\Windows NT\CurrentVersion\Fonts'
SUBST_KEY='HKLM\Software\Microsoft\Windows NT\CurrentVersion\FontSubstitutes'

# -- helpers ---------------------------------------------------------------

need() { command -v "$1" >/dev/null 2>&1 || die "missing required command: $1"; }
die()  { echo "error: $*" >&2; exit 1; }

runcmd() {
    echo "Running: $*"
    "$@"
}

title() {
    echo "=========================="
    echo "${FUNCNAME[1]}"
    echo "=========================="
}

usage() {
    cat <<'EOF'
Make Wine-drawn window captions and dialogs render CJK text in the Honkers
Railway Launcher's Wine prefix.

Options:
  -p, --prefix DIR      Wine prefix to patch (default: from the launcher config)
  -w, --wine BIN        wine binary to use (default: the launcher's runner)
  -f, --family NAME     CJK family to substitute Tahoma with
                        (default: Noto Sans CJK SC)
  -F, --font-file PATH  font file backing that family (default: fc-match)
  -h, --help            show this help
EOF
}

# -- steps -----------------------------------------------------------------

parse_args() {
    while [ "$#" -gt 0 ]; do
        case "$1" in
            -p|--prefix)   PREFIX="$2"; shift 2 ;;
            -w|--wine)     WINE="$2"; shift 2 ;;
            -f|--family)   FAMILY="$2"; shift 2 ;;
            -F|--font-file) FONT_FILE="$2"; shift 2 ;;
            -h|--help)     usage; exit 0 ;;
            *) die "unknown argument: $1 (try --help)" ;;
        esac
    done
}

config_get() {
    python3 -c '
import json, sys
value = json.load(open(sys.argv[1]))
for key in sys.argv[2].split("."):
    value = value[key]
print(value)
' "$CONFIG" "$1"
}

resolve() {
    title
    need python3
    if [ -z "$PREFIX" ]; then
        [ -f "$CONFIG" ] || die "no --prefix given and $CONFIG is missing"
        PREFIX="$(config_get game.wine.prefix)"
    fi
    if [ -z "$WINE" ]; then
        [ -f "$CONFIG" ] || die "no --wine given and $CONFIG is missing"
        WINE="$(config_get game.wine.builds)/$(config_get game.wine.selected)/bin/wine"
    fi
    [ -d "$PREFIX/drive_c" ] || die "not a Wine prefix: $PREFIX"
    [ -x "$WINE" ] || die "wine binary not found: $WINE (pass --wine)"
    if [ -z "$FONT_FILE" ]; then
        need fc-match
        FONT_FILE="$(fc-match -f '%{file}' "$FAMILY")"
    fi
    [ -f "$FONT_FILE" ] || die "font file not found for '$FAMILY' (pass --font-file)"
    echo "prefix:   $PREFIX"
    echo "wine:     $WINE"
    echo "family:   $FAMILY"
    echo "file:     $FONT_FILE"
}

check_wine() {
    title
    # reg.exe needs the runner's own wine; a version mismatch would still work
    # but would connect to a different wineserver namespace, so fail early on
    # an unreadable prefix instead.
    runcmd env WINEPREFIX="$PREFIX" WINEDEBUG=-all "$WINE" reg query "$SUBST_KEY" >/dev/null 2>&1 ||
        die "wine cannot open $PREFIX (is the runner valid?)"
}

ensure_font() {
    title
    local registered file_name font_dir
    registered="$(env WINEPREFIX="$PREFIX" WINEDEBUG=-all "$WINE" reg query "$FONTS_KEY" 2>/dev/null || true)"
    if grep -qF "$FAMILY (TrueType)" <<<"$registered"; then
        echo "font family already registered: $FAMILY"
        return 0
    fi
    # Wine only knows about fonts it registered; with fontconfig present it
    # already lists the host's Noto, so this path is for prefixes without it.
    file_name="$(basename "$FONT_FILE")"
    font_dir="$PREFIX/drive_c/windows/Fonts"
    runcmd install -Dm644 "$FONT_FILE" "$font_dir/$file_name"
    runcmd env WINEPREFIX="$PREFIX" WINEDEBUG=-all "$WINE" reg add "$FONTS_KEY" \
        /v "$FAMILY (TrueType)" /t REG_SZ /d "C:\\windows\\Fonts\\$file_name" /f
}

set_substitutes() {
    title
    local face
    for face in "${SUBSTITUTED_FACES[@]}"; do
        runcmd env WINEPREFIX="$PREFIX" WINEDEBUG=-all "$WINE" reg add "$SUBST_KEY" \
            /v "$face" /t REG_SZ /d "$FAMILY" /f
    done
}

verify() {
    title
    local value
    value="$(env WINEPREFIX="$PREFIX" WINEDEBUG=-all "$WINE" reg query "$SUBST_KEY" /v Tahoma 2>/dev/null | tr -d '\r')"
    grep -qF "$FAMILY" <<<"$value" || die "substitution did not stick: $value"
    echo "$value"
}

handoff() {
    title
    echo "Done. Restart the launcher (or the game) so new Wine processes pick up"
    echo "the substitution -- a running game keeps the font it started with."
}

main() {
    parse_args "$@"
    resolve
    check_wine
    ensure_font
    set_substitutes
    verify
    handoff
}

main "$@"
