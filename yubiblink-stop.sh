#!/usr/bin/env bash
#
# yubiblink — stop the blinking WITHOUT requiring a touch.
#
# Designed to be launched by a Claude Code "UserPromptSubmit" hook, i.e. when
# you send a message — engaging the chat turns the LED off. Touching the key
# also stops it (that path is handled inside yubiblink-blink.sh).
#
# Two steps, in order:
#   1) kill the blink loop(s) so nothing re-issues a fresh challenge;
#   2) kill the in-flight `ykman otp calculate` so the current blink ends and
#      the LED goes dark (closing the USB session aborts the touch-wait).
#
# SIGKILL (-9) is required: ykman sits in a USB syscall and ignores SIGTERM.

set -uo pipefail

SLOT="${YUBIBLINK_SLOT:-2}"
CHALLENGE="${YUBIBLINK_CHALLENGE:-abcdef}"
RUNDIR="${YUBIBLINK_RUNDIR:-/tmp}"
LOCK="$RUNDIR/.yubiblink.lock"
PIDFILE="$RUNDIR/.yubiblink.pid"

# 1) Stop the loop(s) first so step 2 isn't immediately followed by a re-issue.
#    Matches the blink script by name; never matches this stop script.
pkill -9 -f 'yubiblink-blink' 2>/dev/null

# 2) Kill the blinking request(s) -> USB session drops -> LED off.
pkill -9 -f "ykman otp calculate $SLOT $CHALLENGE" 2>/dev/null

rm -f "$PIDFILE"
rmdir "$LOCK" 2>/dev/null
exit 0
