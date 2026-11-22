#!/bin/bash
# keepalive.sh -- hold Always Free A1 memory above Oracle's idle-reclaim line.
#
# Oracle reclaims idle Always Free compute when, across a 7-day window, CPU AND
# network AND memory are all under 20%. Memory is the trap: a small Node service
# idles around 1-3% RAM, so an /api/health ping alone will NOT save the instance.
#
# This parks a resident buffer in tmpfs (/dev/shm), which is RAM-backed, so
# "memory in use" stays above the threshold. It costs almost no CPU: the pages
# stay resident on their own and only need re-touching if the kernel trims them.
#
# Idempotent: safe to run from cron every 5 minutes.
# Crontab line installed by scripts/oracle-deploy-remote.sh:
#   */5 * * * * bash ~/rxtruth/scripts/keepalive.sh >/dev/null 2>&1
set -uo pipefail

SHM_DIR="${KEEPALIVE_DIR:-/dev/shm}"
BUFFER="$SHM_DIR/rxtruth-keepalive.buf"
SIZE_FILE="$SHM_DIR/rxtruth-keepalive.mb"

# ~40% of total RAM: comfortably past the 20% line, never enough to starve Node.
# Floor 256MB (small instances still need the margin), ceiling 1536MB.
TOTAL_KB=$(awk '/^MemTotal:/ {print $2}' /proc/meminfo 2>/dev/null || echo "")
WANT_MB="${KEEPALIVE_MB:-}"
if [ -z "$WANT_MB" ]; then
  if [ -n "$TOTAL_KB" ] && [ "$TOTAL_KB" -gt 0 ] 2>/dev/null; then
    WANT_MB=$(( TOTAL_KB / 1024 * 40 / 100 ))
    [ "$WANT_MB" -lt 256 ] && WANT_MB=256
    [ "$WANT_MB" -gt 1536 ] && WANT_MB=1536
  else
    WANT_MB=512
  fi
fi

# No tmpfs (unexpected on some minimal images) -> nothing to do. The health ping
# still covers CPU and network; only the memory leg is left unaddressed.
if [ ! -d "$SHM_DIR" ] || ! mountpoint -q "$SHM_DIR" 2>/dev/null; then
  exit 0
fi

CUR_MB=0
[ -f "$SIZE_FILE" ] && CUR_MB=$(cat "$SIZE_FILE" 2>/dev/null || echo 0)

if [ "$CUR_MB" = "$WANT_MB" ] && [ -f "$BUFFER" ]; then
  # Buffer already the right size. Re-read it so trimmed pages fault back in.
  cat "$BUFFER" > /dev/null 2>&1 || true
  exit 0
fi

# (Re)create at the wanted size.
rm -f "$BUFFER" 2>/dev/null || true
if dd if=/dev/zero of="$BUFFER" bs=1M count="$WANT_MB" >/dev/null 2>&1; then
  echo "$WANT_MB" > "$SIZE_FILE" 2>/dev/null || true
  exit 0
fi

rm -f "$BUFFER" "$SIZE_FILE" 2>/dev/null || true
exit 0