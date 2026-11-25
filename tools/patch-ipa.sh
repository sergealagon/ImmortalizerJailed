#!/usr/bin/env bash
#
# patch-ipa.sh — add the background modes Immortalizer needs to a signed IPA's
# Info.plist. Run this before signing with Feather / ESign / Sideloadly.
#
# Usage:
#   ./tools/patch-ipa.sh App.ipa
#   ./tools/patch-ipa.sh App.ipa -o App-patched.ipa
#   ./tools/patch-ipa.sh App.ipa --location --bluetooth
#   ./tools/patch-ipa.sh App.ipa --all
#
set -euo pipefail

INPUT=""
OUTPUT=""
ADD_LOCATION=0
ADD_BLUETOOTH=0

usage() {
    sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'
    exit 1
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        -o|--output)
            [[ $# -ge 2 ]] || usage
            OUTPUT="$2"
            shift 2
            ;;
        --location)
            ADD_LOCATION=1
            shift
            ;;
        --bluetooth)
            ADD_BLUETOOTH=1
            shift
            ;;
        --all)
            ADD_LOCATION=1
            ADD_BLUETOOTH=1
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

PLIST_BUDDY="/usr/libexec/PlistBuddy"
[[ -x "$PLIST_BUDDY" ]] || { echo "PlistBuddy not found (macOS required)." >&2; exit 1; }

WORK="$(mktemp -d "${TMPDIR:-/tmp}/immortalizer-patch.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

echo "==> Unpacking $INPUT"
unzip -q "$INPUT" -d "$WORK"

APP="$(find "$WORK/Payload" -maxdepth 1 -type d -name '*.app' | head -n 1)"
[[ -n "$APP" ]] || { echo "No Payload/*.app found in IPA." >&2; exit 1; }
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

if [[ "$ADD_BLUETOOTH" -eq 1 ]]; then
    add_mode bluetooth-central
    add_string_if_missing "NSBluetoothAlwaysUsageDescription" \
        "Immortalizer keeps this app alive in the background."
fi

echo "==> Repacking $OUTPUT"
rm -f "$OUTPUT"
(cd "$WORK" && zip -qr "$OUTPUT" Payload)

echo
echo "Done. Sign $OUTPUT with Feather, ESign, Sideloadly, or TrollFools."
echo "The dylib still needs to be injected by your signer; this script only"
echo "patches the target app's Info.plist."
