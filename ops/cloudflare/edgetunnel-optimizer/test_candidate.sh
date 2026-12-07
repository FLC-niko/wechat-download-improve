#!/bin/sh
# Test one candidate CF front IP from the campus router.
# Input: "IP:PORT#CC"
# Output on success: "TIME IP:PORT#CC"

set -eu

LINE="$1"
TARGET_HOST="$2"
TIMEOUT="${3:-2}"
TEST_PATH="${TEST_PATH:-/cdn-cgi/trace}"
# Hard reject above this; the optimizer prefers <= MAX_ENTRY_LATENCY but fills
# remaining per-country slots with entries between the two thresholds.
MAX_ENTRY_LATENCY_HARD="${MAX_ENTRY_LATENCY_HARD:-1.5}"

ADDR="${LINE%%#*}"
CC="${LINE##*#}"
IP="${ADDR%%:*}"
PORT="${ADDR##*:}"

[ -n "$IP" ] || exit 0
[ -n "$PORT" ] || PORT=443
[ -n "$CC" ] || CC=Unknown

# Some entries may use bracketed IPv6; strip brackets for --resolve.
case "$IP" in
  \[*\]) IP="${IP#[}" ; IP="${IP%]}" ;;
esac

OUT="$(
  curl -k -sS \
    --resolve "$TARGET_HOST:$PORT:$IP" \
    --connect-timeout 2 \
    --max-time "$TIMEOUT" \
    -o /dev/null \
    -w '%{http_code} %{time_total}' \
    "https://$TARGET_HOST:$PORT$TEST_PATH" 2>/dev/null
)" || exit 0

CODE="${OUT%% *}"
TIME="${OUT##* }"

case "$CODE" in
  200|204|301|302|404)
    if awk -v t="$TIME" -v max="$MAX_ENTRY_LATENCY_HARD" 'BEGIN { exit (t <= max) ? 0 : 1 }'; then
      printf '%s %s\n' "$TIME" "$LINE"
    fi
    ;;
esac
