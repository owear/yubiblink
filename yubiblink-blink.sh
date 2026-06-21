#!/usr/bin/env bash
#
# yubiblink — make a YubiKey's LED blink until you touch it.
#
# Designed to be launched by a Claude Code "Notification" hook so the physical
# key blinks when the assistant is waiting on you. It can also be run by hand.
#
# Mechanism (see README): an OTP slot configured as a touch-required HMAC-SHA1
# challenge-response credential blinks the LED while it waits for a touch. We
# issue a challenge, never touch, and re-issue when the ~15s firmware timeout
# expires — so the LED blinks continuously until you touch the key (which makes
# the calculate succeed and the loop exit) or the safety cap is reached.
#
# Nothing real happens: the HMAC result is discarded. Pure indicator.
#
# Configuration via environment variables (all optional):
#   YUBIBLINK_SLOT         OTP slot to use            (default: 2)
#   YUBIBLINK_CHALLENGE    challenge sent to the slot (default: abcdef)
#   YUBIBLINK_MAX_SECONDS  safety cap on blink time   (default: 1800 = 30 min)
#   YKMAN                  path to the ykman binary   (default: found in PATH)
#   YUBIBLINK_RUNDIR       dir for lock/pid files     (default: /tmp)

set -uo pipefail

YKMAN="${YKMAN:-$(command -v ykman || true)}"
SLOT="${YUBIBLINK_SLOT:-2}"
CHALLENGE="${YUBIBLINK_CHALLENGE:-abcdef}"
MAX_SECONDS="${YUBIBLINK_MAX_SECONDS:-1800}"
RUNDIR="${YUBIBLINK_RUNDIR:-/tmp}"
LOCK="$RUNDIR/.yubiblink.lock"
PIDFILE="$RUNDIR/.yubiblink.pid"

[ -n "$YKMAN" ] || { echo "yubiblink: ykman not found in PATH" >&2; exit 0; }

# Atomic lock: if a blink loop is already running, do nothing (don't stack them).
mkdir "$LOCK" 2>/dev/null || exit 0

# Detach so the hook returns instantly; the blink loop runs in the background.
{
  end=$(( $(date +%s) + MAX_SECONDS ))
  while [ "$(date +%s)" -lt "$end" ]; do
    # Blocks ~15s blinking while waiting for a touch.
    # exit 0  == touched      -> stop blinking.
    # nonzero == firmware T/O  -> re-issue, keep blinking.
    "$YKMAN" otp calculate "$SLOT" "$CHALLENGE" >/dev/null 2>&1 && break
    sleep 0.5   # guard against a busy-spin if the key is unplugged / errors fast
  done
  rm -f "$PIDFILE"
  rmdir "$LOCK" 2>/dev/null
} >/dev/null 2>&1 &

echo $! > "$PIDFILE"   # PID of the background blink loop (for reference)
disown
exit 0
