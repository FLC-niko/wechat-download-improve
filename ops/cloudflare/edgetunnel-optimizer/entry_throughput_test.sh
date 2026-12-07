#!/bin/sh
# Measure entry-path download throughput for one candidate CF front IP.
# Input: "IP:PORT#CC"
# Output on success: bytes-per-second as reported by curl (%{speed_download}).
#
# Path measured: router -> entry IP -> CF edge (SNI speed.cloudflare.com),
# i.e. the same front leg real proxy traffic uses. The exit (proxyip) is NOT
# involved, which keeps this cheap and isolates the per-node differentiator.

LINE="$1"
TIMEOUT="${2:-7}"
BYTES="${THROUGHPUT_BYTES:-2097152}"
SPEED_HOST="speed.cloudflare.com"

ADDR="${LINE%%#*}"
IP="${ADDR%%:*}"
PORT="${ADDR##*:}"

[ -n "$IP" ] || exit 0
[ -n "$PORT" ] || PORT=443

# Some entries may use bracketed IPv6; strip brackets for --resolve.
case "$IP" in
  \[*\]) IP="${IP#[}" ; IP="${IP%]}" ;;
esac

probe() {
  P="$1"
  curl -k -sS \
    --resolve "$SPEED_HOST:$P:$IP" \
    --connect-timeout 4 \
    --max-time "$TIMEOUT" \
    -o /dev/null \
    -w '%{http_code} %{size_download} %{time_total} %{time_starttransfer}' \
    "https://$SPEED_HOST:$P/__down?bytes=$BYTES" 2>/dev/null
}

OUT="$(probe "$PORT")" || exit 0
CODE="${OUT%% *}"
REST="${OUT#* }"

# Some relays front CF only on 443; retry there before giving up.
if [ "$CODE" != "200" ] && [ "$PORT" != "443" ]; then
  OUT="$(probe 443)" || exit 0
  CODE="${OUT%% *}"
  REST="${OUT#* }"
fi

case "$CODE" in
  200)
    # Transfer-only speed: exclude the TCP/TLS handshake window so the
    # threshold measures real bandwidth, not connection setup time.
    awk -v rest="$REST" 'BEGIN {
      n = split(rest, a, " ")
      size = a[1] + 0; total = a[2] + 0; stt = a[3] + 0
      if (size <= 0 || total <= 0) exit
      span = total - stt
      if (span < 0.2) span = total
      printf "%.0f\n", size / span
    }'
    ;;
esac
