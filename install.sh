#!/usr/bin/env bash
#
# yubiblink installer.
#
# What it does:
#   1) configures a YubiKey OTP slot as a touch-required HMAC-SHA1
#      challenge-response credential (this is what makes the LED blink);
#   2) installs the blink/stop scripts to a per-user directory;
#   3) wires Claude Code hooks into ~/.claude/settings.json:
#        Notification     -> blink   (assistant is waiting on you)
#        UserPromptSubmit -> stop    (you sent a message)
#
# Re-running is safe (idempotent): existing yubiblink hook entries are replaced,
# any OTHER hooks you have are preserved.
#
# Usage:
#   ./install.sh [--slot N] [--force] [--dir PATH] [--settings PATH]
#
#   --slot N        OTP slot to use (default: 2). Slot 1 is often the factory
#                   Yubico OTP — prefer slot 2.
#   --force         overwrite the slot even if it is already programmed.
#   --dir PATH      where to install the scripts
#                   (default: ~/.local/share/yubiblink).
#   --settings PATH Claude Code settings.json
#                   (default: ~/.claude/settings.json).

set -euo pipefail

SLOT="${YUBIBLINK_SLOT:-2}"
INSTALL_DIR="${YUBIBLINK_DIR:-$HOME/.local/share/yubiblink}"
SETTINGS="${CLAUDE_SETTINGS:-$HOME/.claude/settings.json}"
CHALLENGE="${YUBIBLINK_CHALLENGE:-abcdef}"
FORCE=0
SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

while [ $# -gt 0 ]; do
  case "$1" in
    --slot)     SLOT="$2"; shift 2;;
    --force)    FORCE=1; shift;;
    --dir)      INSTALL_DIR="$2"; shift 2;;
    --settings) SETTINGS="$2"; shift 2;;
    -h|--help)  sed -n '2,40p' "$0"; exit 0;;
    *) echo "unknown option: $1" >&2; exit 2;;
  esac
done

# --- dependencies ----------------------------------------------------------
command -v ykman >/dev/null || { echo "error: 'ykman' not found. Install it (e.g. 'brew install ykman' or 'pipx install yubikey-manager')." >&2; exit 1; }
command -v jq    >/dev/null || { echo "error: 'jq' not found. Install it (e.g. 'brew install jq')." >&2; exit 1; }

# --- a key must be present -------------------------------------------------
if ! ykman list >/dev/null 2>&1 || [ -z "$(ykman list 2>/dev/null)" ]; then
  echo "error: no YubiKey detected. Plug it in and retry." >&2
  exit 1
fi

# --- check / configure the OTP slot ---------------------------------------
slot_state="$(ykman otp info 2>/dev/null | awk -v s="Slot ${SLOT}:" '$0 ~ s {print $3}')"
if [ "$slot_state" = "programmed" ] && [ "$FORCE" -ne 1 ]; then
  echo "error: OTP slot ${SLOT} is already programmed." >&2
  echo "       Pass --force to overwrite it, or --slot N to use another slot." >&2
  exit 1
fi

echo ">> Configuring OTP slot ${SLOT} as touch-required challenge-response..."
if [ "$FORCE" -eq 1 ]; then
  ykman otp chalresp --touch --generate --force "$SLOT" >/dev/null
else
  ykman otp chalresp --touch --generate "$SLOT" >/dev/null
fi

# --- install the scripts ---------------------------------------------------
echo ">> Installing scripts to ${INSTALL_DIR}"
mkdir -p "$INSTALL_DIR"
install -m 0755 "$SRC_DIR/yubiblink-blink.sh" "$INSTALL_DIR/yubiblink-blink.sh"
install -m 0755 "$SRC_DIR/yubiblink-stop.sh"  "$INSTALL_DIR/yubiblink-stop.sh"

BLINK="$INSTALL_DIR/yubiblink-blink.sh"
STOP="$INSTALL_DIR/yubiblink-stop.sh"

# --- wire Claude Code hooks ------------------------------------------------
echo ">> Wiring Claude Code hooks in ${SETTINGS}"
mkdir -p "$(dirname "$SETTINGS")"
[ -f "$SETTINGS" ] || echo '{}' > "$SETTINGS"

tmp="$(mktemp)"
jq --arg blink "$BLINK" --arg stop "$STOP" '
  .hooks //= {}
  | .hooks.Notification     //= []
  | .hooks.UserPromptSubmit //= []
  # drop any previous yubiblink entries, then append fresh ones (idempotent)
  | .hooks.Notification =
      ([ .hooks.Notification[]     | select((tostring | test("yubiblink")) | not) ])
      + [ { matcher: "", hooks: [ { type: "command", command: $blink, timeout: 5, async: true } ] } ]
  | .hooks.UserPromptSubmit =
      ([ .hooks.UserPromptSubmit[] | select((tostring | test("yubiblink")) | not) ])
      + [ { matcher: "", hooks: [ { type: "command", command: $stop,  timeout: 5, async: true } ] } ]
' "$SETTINGS" > "$tmp" && mv "$tmp" "$SETTINGS"

echo
echo "Done. yubiblink is installed."
echo "  slot:     ${SLOT}"
echo "  scripts:  ${INSTALL_DIR}"
echo "  settings: ${SETTINGS}"
echo
echo "Test it now:  ykman otp calculate ${SLOT} ${CHALLENGE}   (key should blink; touch to stop)"
echo "In Claude Code, open /hooks once (or restart) so the new hooks load."
