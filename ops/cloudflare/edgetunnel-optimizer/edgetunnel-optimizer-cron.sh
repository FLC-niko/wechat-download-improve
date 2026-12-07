#!/bin/sh
# Cron wrapper: run optimizer and keep the log bounded.

LOG=/tmp/edgetunnel-optimizer.log
TMP=/tmp/edgetunnel-optimizer.log.tmp

/root/edgetunnel-optimizer.sh >> "$LOG" 2>&1

# Keep only the latest 300 lines to avoid long-term log growth.
tail -n 300 "$LOG" > "$TMP"
mv "$TMP" "$LOG"
