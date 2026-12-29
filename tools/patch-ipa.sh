#!/usr/bin/env bash
#
# patch-ipa.sh — add the background modes Immortalizer needs to a signed IPA's
# Info.plist. Run this before signing with Feather / ESign / Sideloadly.
#
# Usage:
#   ./tools/patch-ipa.sh App.ipa
#   ./tools/patch-ipa.sh App.ipa -o App-patched.ipa
#   ./tools/patch-ipa.sh App.ipa --location
#
set -euo pipefail

INPUT=""
OUTPUT=""
ADD_LOCATION=0

usage() {
    sed -n '3,9p' "$0" | sed 's/^# \{0,1\}//'
    exit 1
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        -o|--output)
            [[ $# -ge 2 ]] || usage
            OUTPUT="$2"
            shift 2
            ;;
        --location|--all)
            ADD_LOCATION=1
            shift
            ;;
        -h|--help)
            usage
            ;;
        -*)
            echo "Unknown option: $1" >&2
            usage
            ;;
        *)
            INPUT="$1"
            shift
            ;;
    esac
done

[[ -n "$INPUT" ]] || usage
[[ -f "$INPUT" ]] || { echo "IPA not found: $INPUT" >&2; exit 1; }
[[ -n "$OUTPUT" ]] || OUTPUT="${INPUT%.ipa}-patched.ipa"

# Make the output path absolute before we cd into the temporary directory.
OUTPUT_DIR="$(cd "$(dirname "$OUTPUT")" && pwd)"
OUTPUT="$OUTPUT_DIR/$(basename "$OUTPUT")"
[[ ! -e "$OUTPUT" && ! -L "$OUTPUT" ]] || { echo "Output already exists: $OUTPUT" >&2; exit 1; }

PLIST_BUDDY="/usr/libexec/PlistBuddy"
[[ -x "$PLIST_BUDDY" ]] || { echo "PlistBuddy not found (macOS required)." >&2; exit 1; }

WORK="$(mktemp -d "${TMPDIR:-/tmp}/immortalizer-patch.XXXXXX")"
REPACK="$(mktemp -d "$OUTPUT_DIR/.immortalizer-patch.XXXXXX")"
trap 'rm -rf "$WORK" "$REPACK"' EXIT

echo "==> Unpacking $INPUT"
unzip -q "$INPUT" -d "$WORK"

shopt -s nullglob
APPS=("$WORK"/Payload/*.app)
[[ "${#APPS[@]}" -eq 1 && -d "${APPS[0]}" ]] || { echo "Expected exactly one Payload/*.app in IPA." >&2; exit 1; }
APP="${APPS[0]}"
PLIST="$APP/Info.plist"
[[ -f "$PLIST" ]] || { echo "Info.plist not found in $APP." >&2; exit 1; }

echo "==> Patching $(basename "$PLIST")"

if ! "$PLIST_BUDDY" -c "Print :UIBackgroundModes" "$PLIST" >/dev/null 2>&1; then
    "$PLIST_BUDDY" -c "Add :UIBackgroundModes array" "$PLIST"
else
    existing="$("$PLIST_BUDDY" -c "Print :UIBackgroundModes" "$PLIST" 2>/dev/null || true)"
    if [[ "$existing" != Array\ {* ]]; then
        # A malformed IPA can declare a single string. Normalize it to an array
        # so the per-mode additions below work.
        "$PLIST_BUDDY" -c "Delete :UIBackgroundModes" "$PLIST" 2>/dev/null || true
        "$PLIST_BUDDY" -c "Add :UIBackgroundModes array" "$PLIST"
        if [[ -n "$existing" ]]; then
            "$PLIST_BUDDY" -c "Add :UIBackgroundModes: string $existing" "$PLIST"
        fi
    fi
fi

add_mode() {
    local mode="$1"
    local existing
    existing="$("$PLIST_BUDDY" -c "Print :UIBackgroundModes" "$PLIST" 2>/dev/null || true)"
    if grep -qx "    $mode" <<<"$existing"; then
        echo "    $mode already present"
        return
    fi
    "$PLIST_BUDDY" -c "Add :UIBackgroundModes: string $mode" "$PLIST"
    echo "    added $mode"
}

add_string_if_missing() {
    local key="$1"
    local value="$2"
    if "$PLIST_BUDDY" -c "Print :$key" "$PLIST" >/dev/null 2>&1; then
        return
    fi
    "$PLIST_BUDDY" -c "Add :$key string \"$value\"" "$PLIST"
    echo "    added $key"
}

add_mode audio

if [[ "$ADD_LOCATION" -eq 1 ]]; then
    add_mode location
    add_string_if_missing "NSLocationAlwaysAndWhenInUseUsageDescription" \
        "Immortalizer keeps this app alive in the background."
    add_string_if_missing "NSLocationWhenInUseUsageDescription" \
        "Immortalizer keeps this app alive in the background."
fi

echo "==> Repacking $OUTPUT"
# Preserve all archive entries and symlinks. Publish without overwriting an
# existing file, including one created after the initial existence check.
(cd "$WORK" && zip -qry "$REPACK/patched.ipa" .)
ln "$REPACK/patched.ipa" "$OUTPUT"

echo
echo "Done. Sign $OUTPUT with Feather, ESign, Sideloadly, or TrollFools."
echo "The dylib still needs to be injected by your signer; this script only"
echo "patches the target app's Info.plist."
