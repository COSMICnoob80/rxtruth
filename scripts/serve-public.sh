#!/bin/bash
# RxTruth -- serve locally + expose a public URL via Cloudflare quick tunnel.
# Usage: bash scripts/serve-public.sh
# Stop:  pkill -f "cloudflared tunnel"
set -euo pipefail
cd "$(dirname "$0")/.."

echo "==> Ensuring RxTruth container is running on :3001"
if docker ps --format '{{.Names}}' | grep -q '^rxtruth$'; then
  echo "    already running"
else
  docker rm -f rxtruth >/dev/null 2>&1 || true
  docker run -d --name rxtruth --restart unless-stopped \
    -p 3001:3001 \
    -v "$PWD/data:/app/data" \
    --env-file .env \
    rxtruth >/dev/null
  echo "    started"
fi

echo "==> Waiting for health"
for i in $(seq 1 20); do
  if curl -sf -m 3 http://localhost:3001/api/health >/dev/null 2>&1; then
    echo "    healthy"
    break
  fi
  sleep 1
done

echo "==> Starting Cloudflare quick tunnel"
pkill -f "cloudflared tunnel --url" 2>/dev/null || true
rm -f /tmp/cf-tunnel.log
# --edge-ip-version 4: DNS returns IPv6 first here, which times out.
nohup cloudflared tunnel --edge-ip-version 4 --url http://localhost:3001 > /tmp/cf-tunnel.log 2>&1 &

URL_RE='https://[a-z0-9]+-[a-z0-9-]+\.trycloudflare\.com'
for i in $(seq 1 45); do
  URL=$(grep -oE "$URL_RE" /tmp/cf-tunnel.log 2>/dev/null | head -1 || true)
  if [ -n "${URL:-}" ]; then
    echo ""
    echo "=============================================="
    echo "  PUBLIC URL: $URL"
    echo "  Health:     $URL/api/health"
    echo "  Dashboard:  $URL/"
    echo "=============================================="
    echo ""
    echo "NOTE: quick tunnels die when this machine powers off."
    echo "      For a permanent URL use Oracle Cloud -- see DEPLOY_ORACLE.md"
    exit 0
  fi
  sleep 1
done

echo "!! Tunnel did not produce a URL in 45s -- see /tmp/cf-tunnel.log" >&2
tail -5 /tmp/cf-tunnel.log >&2 || true
exit 1
