#!/bin/sh
# Edgetunnel campus-network optimizer
#
# 1. Pulls CM's daily CF transit IP pool.
# 2. Samples candidates per country.
# 3. Tests each candidate's entry latency from this router/campus network.
# 4. Re-checks download throughput of the latency-qualified candidates and
#    drops slow entries in favour of faster ones from the same country.
# 5. Writes the winners back to Edgetunnel KV ADD.txt.
#
# Schedule example:
#   0 */3 * * * /root/edgetunnel-optimizer.sh >> /tmp/edgetunnel-optimizer.log 2>&1

set -eu

ENV_FILE="${EDGETUNNEL_OPTIMIZER_ENV:-/root/.edgetunnel-optimizer.env}"
[ -f "$ENV_FILE" ] && . "$ENV_FILE"

: "${CF_API_TOKEN:?CF_API_TOKEN is required}"
: "${CF_ACCOUNT_ID:?CF_ACCOUNT_ID is required}"
: "${CF_NAMESPACE_ID:?CF_NAMESPACE_ID is required}"
: "${TARGET_HOST:?TARGET_HOST is required}"

POOL_URL="${POOL_URL:-https://zip.cm.edu.kg/all.txt}"
COUNTRIES="${COUNTRIES:-US SG JP HK TW KR DE NL GB IT}"
SAMPLE_PER_COUNTRY="${SAMPLE_PER_COUNTRY:-12}"
KEEP_PER_COUNTRY="${KEEP_PER_COUNTRY:-3}"
TEST_TIMEOUT="${TEST_TIMEOUT:-2}"
# Preferred entry latency (seconds). Entries faster than this are picked first.
MAX_ENTRY_LATENCY="${MAX_ENTRY_LATENCY:-0.5}"
# Absolute entry-latency cap (seconds). Candidates above this are dropped, even
# if that leaves a country with fewer nodes than KEEP_PER_COUNTRY.
MAX_ENTRY_LATENCY_HARD="${MAX_ENTRY_LATENCY_HARD:-1.5}"
export MAX_ENTRY_LATENCY_HARD
# Minimum entry-path download speed (bytes/sec) for a candidate to enter
# ADD.txt. Measured by the throughput re-check during selection.
MIN_ENTRY_THROUGHPUT="${MIN_ENTRY_THROUGHPUT:-800000}"
# Cap per-country throughput probes so one bad country cannot stall a cycle.
MAX_TP_TESTS_PER_COUNTRY="${MAX_TP_TESTS_PER_COUNTRY:-8}"
THROUGHPUT_SCRIPT="${THROUGHPUT_SCRIPT:-/root/edgetunnel-throughput-test.sh}"
PARALLEL="${PARALLEL:-8}"

BASE_DIR="/tmp/edgetunnel-optimizer"
LOCK_DIR="$BASE_DIR.lock"
POOL_FILE="$BASE_DIR/all.txt"
RESULT_FILE="$BASE_DIR/results.txt"
FINAL_FILE="$BASE_DIR/optimized-add.txt"
TEST_SCRIPT="${TEST_SCRIPT:-/root/edgetunnel-optimizer-test.sh}"

mkdir -p "$BASE_DIR"

# Simple lock; cron should not overlap.
if ! mkdir "$LOCK_DIR" 2>/dev/null; then
  echo "$(date '+%F %T') another optimizer run is active"
  exit 0
fi
trap 'rm -rf "$LOCK_DIR"' EXIT INT TERM HUP

echo "$(date '+%F %T') optimizer start"

# Fetch candidate pool. Keep the previous result if the pool is unavailable.
if ! curl -sS --max-time 30 -o "$POOL_FILE" "$POOL_URL"; then
  echo "$(date '+%F %T') failed to download pool; keep previous ADD.txt"
  exit 0
fi

if [ ! -s "$POOL_FILE" ]; then
  echo "$(date '+%F %T') empty pool; keep previous ADD.txt"
  exit 0
fi

: > "$RESULT_FILE"

for CC in $COUNTRIES; do
  CAND_FILE="$BASE_DIR/candidates-$CC.txt"
  awk -F'#' -v cc="$CC" '$2==cc {printf "%.9f %s\n", rand(), $0}' "$POOL_FILE" \
    | sort -n \
    | sed -n "1,${SAMPLE_PER_COUNTRY}p" \
    | cut -d' ' -f2- > "$CAND_FILE" || true

  [ -s "$CAND_FILE" ] || continue

  # BusyBox xargs does not support -P, so run one country's sample in parallel.
  while IFS= read -r LINE; do
    "$TEST_SCRIPT" "$LINE" "$TARGET_HOST" "$TEST_TIMEOUT" >> "$RESULT_FILE" &
  done < "$CAND_FILE"
  wait
done

: > "$FINAL_FILE"

# Selection with throughput re-check:
# 1. Rank each country's latency-qualified candidates (preferred tier first).
# 2. Walk the ranked list, measuring entry-path download speed per candidate.
# 3. Keep the first KEEP_PER_COUNTRY candidates that pass MIN_ENTRY_THROUGHPUT.
# 4. If too few pass, fall back to latency ranking so a country never goes empty.
TP_TESTS=0
TP_PASSED=0
for CC in $COUNTRIES; do
  grep "#$CC$" "$RESULT_FILE" 2>/dev/null \
    | sort -n \
    | awk -v pref="$MAX_ENTRY_LATENCY" -v hard="$MAX_ENTRY_LATENCY_HARD" '
      $1 <= hard {
        if ($1 <= pref) p[np++] = $2
        else b[nb++] = $2
      }
      END {
        for (i = 0; i < np; i++) print p[i]
        for (i = 0; i < nb; i++) print b[i]
      }
    ' > "$BASE_DIR/ranked-$CC.txt" || true

  KEPT=0
  TESTED=0
  : > "$BASE_DIR/kept-$CC.txt"
  while IFS= read -r LINE; do
    [ "$KEPT" -lt "$KEEP_PER_COUNTRY" ] || break
    [ "$TESTED" -lt "$MAX_TP_TESTS_PER_COUNTRY" ] || break
    TESTED=$((TESTED + 1))
    TP_TESTS=$((TP_TESTS + 1))
    BPS=$("$THROUGHPUT_SCRIPT" "$LINE" 2>/dev/null) || BPS=0
    BPS=${BPS:-0}
    if awk -v b="$BPS" -v min="$MIN_ENTRY_THROUGHPUT" 'BEGIN { exit (b >= min) ? 0 : 1 }'; then
      echo "$LINE" >> "$BASE_DIR/kept-$CC.txt"
      KEPT=$((KEPT + 1))
      TP_PASSED=$((TP_PASSED + 1))
    else
      echo "$(date '+%F %T') $CC: drop slow entry $LINE (${BPS} Bps)"
    fi
  done < "$BASE_DIR/ranked-$CC.txt"

  # Fallback: keep coverage even when few candidates pass the throughput bar.
  if [ "$KEPT" -lt "$KEEP_PER_COUNTRY" ]; then
    while IFS= read -r LINE; do
      [ "$KEPT" -lt "$KEEP_PER_COUNTRY" ] || break
      grep -qxF "$LINE" "$BASE_DIR/kept-$CC.txt" || {
        echo "$LINE" >> "$BASE_DIR/kept-$CC.txt"
        KEPT=$((KEPT + 1))
      }
    done < "$BASE_DIR/ranked-$CC.txt"
  fi
  cat "$BASE_DIR/kept-$CC.txt" >> "$FINAL_FILE"
done
rm -f "$BASE_DIR"/ranked-*.txt "$BASE_DIR"/kept-*.txt

echo "$(date '+%F %T') throughput re-check: tested $TP_TESTS, passed $TP_PASSED"

TOTAL_SELECTED=$(wc -l < "$FINAL_FILE" | tr -d ' ')
if [ "$TOTAL_SELECTED" -eq 0 ]; then
  echo "$(date '+%F %T') no usable candidate; keep previous ADD.txt"
  exit 0
fi

echo "$(date '+%F %T') selected $TOTAL_SELECTED candidates"
cat "$FINAL_FILE"

# Update Edgetunnel's ADD.txt in Cloudflare KV.
RESP="$(
  curl -sS --max-time 30 \
    -X PUT \
    -H "Authorization: Bearer $CF_API_TOKEN" \
    --data-binary "@$FINAL_FILE" \
    "https://api.cloudflare.com/client/v4/accounts/$CF_ACCOUNT_ID/storage/kv/namespaces/$CF_NAMESPACE_ID/values/ADD.txt"
)"

case "$RESP" in
  *'"success":true'*|*'"success": true'*)
    echo "$(date '+%F %T') ADD.txt updated"
    ;;
  *)
    echo "$(date '+%F %T') Cloudflare KV update failed: $RESP"
    exit 1
    ;;
esac

# Keep a small status file for quick inspection.
{
  echo "updated_at=$(date -u '+%FT%TZ')"
  echo "pool=$POOL_URL"
  echo "countries=$COUNTRIES"
  echo "sample_per_country=$SAMPLE_PER_COUNTRY"
  echo "keep_per_country=$KEEP_PER_COUNTRY"
  echo "max_entry_latency=$MAX_ENTRY_LATENCY"
  echo "max_entry_latency_hard=$MAX_ENTRY_LATENCY_HARD"
  echo "min_entry_throughput=$MIN_ENTRY_THROUGHPUT"
  echo "tp_tests=$TP_TESTS"
  echo "tp_passed=$TP_PASSED"
  echo "selected=$TOTAL_SELECTED"
  cat "$FINAL_FILE"
} > "$BASE_DIR/status.txt"

# Remove temporary per-country files. Keep only pool, result, and optimized list.
rm -f "$BASE_DIR"/candidates-*.txt

echo "$(date '+%F %T') optimizer done"
