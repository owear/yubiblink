#!/usr/bin/env bash
#
# yubiblink uninstaller.
#
# Removes the yubiblink hooks from Claude Code settings and deletes the
# installed scripts. By default it leaves the OTP slot alone; pass --purge-slot
# to also wipe the slot it configured.
#
# Usage:
#   ./uninstall.sh [--slot N] [--purge-slot] [--dir PATH] [--settings PATH]

set -euo pipefail

SLOT="${YUBIBLINK_SLOT:-2}"
INSTALL_DIR="${YUBIBLINK_DIR:-$HOME/.local/share/yubiblink}"
SETTINGS="${CLAUDE_SETTINGS:-$HOME/.claude/settings.json}"
PURGE_SLOT=0

while [ $# -gt 0 ]; do
  case "$1" in
    --slot)       SLOT="$2"; shift 2;;
    --purge-slot) PURGE_SLOT=1; shift;;
    --dir)        INSTALL_DIR="$2"; shift 2;;
    --settings)   SETTINGS="$2"; shift 2;;
    -h|--help)    sed -n '2,14p' "$0"; exit 0;;
    *) echo "unknown option: $1" >&2; exit 2;;
  esac
done

# Best-effort: stop any blink in progress.
[ -x "$INSTALL_DIR/yubiblink-stop.sh" ] && "$INSTALL_DIR/yubiblink-stop.sh" 2>/dev/null || true

# Remove yubiblink hook entries (keep any others), if jq + settings exist.
if command -v jq >/dev/null && [ -f "$SETTINGS" ]; then
  echo ">> Removing yubiblink hooks from ${SETTINGS}"
  tmp="$(mktemp)"
  jq '
    if .hooks then
      .hooks.Notification     = [ (.hooks.Notification     // [])[] | select((tostring | test("yubiblink")) | not) ]
      | .hooks.UserPromptSubmit = [ (.hooks.UserPromptSubmit // [])[] | select((tostring | test("yubiblink")) | not) ]
    else . end
  ' "$SETTINGS" > "$tmp" && mv "$tmp" "$SETTINGS"
fi

# Remove installed scripts.
if [ -d "$INSTALL_DIR" ]; then
  echo ">> Removing ${INSTALL_DIR}"
  rm -f "$INSTALL_DIR/yubiblink-blink.sh" "$INSTALL_DIR/yubiblink-stop.sh"
  rmdir "$INSTALL_DIR" 2>/dev/null || true
fi

# Optionally wipe the OTP slot.
if [ "$PURGE_SLOT" -eq 1 ]; then
  echo ">> Deleting OTP slot ${SLOT}"
  ykman otp delete "$SLOT" --force || true
fi

echo "Done. yubiblink uninstalled. Open /hooks in Claude Code once (or restart) to reload."
