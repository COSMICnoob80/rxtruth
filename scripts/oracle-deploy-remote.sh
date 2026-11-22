#!/bin/bash
# oracle-deploy-remote.sh -- push RxTruth onto a fresh Oracle Cloud Ubuntu VM.
#
# Run from your machine once the instance is RUNNING and port 3001 is open:
#   bash scripts/oracle-deploy-remote.sh <PUBLIC_IP> [ssh-user] [key-path]
#
# Defaults: user=ubuntu, key=~/.ssh/id_ed25519
set -euo pipefail
cd "$(dirname "$0")/.."

IP="${1:-}"
USER="${2:-ubuntu}"
KEY="${3:-$HOME/.ssh/id_ed25519}"

if [ -z "$IP" ]; then
  echo "Usage: bash scripts/oracle-deploy-remote.sh <PUBLIC_IP> [user] [ssh-key]" >&2
  exit 2
fi
if [ ! -f "$KEY" ]; then
  echo "ERROR: SSH key not found: $KEY" >&2
  exit 2
fi
if [ ! -f .env ]; then
  echo "ERROR: .env not found in repo root — copy .env.example and fill it." >&2
  exit 2
fi

SSH="ssh -o StrictHostKeyChecking=accept-new -o ConnectTimeout=15 -i $KEY $USER@$IP"
SCP="scp -o StrictHostKeyChecking=accept-new -i $KEY"

echo "==> Testing SSH to $USER@$IP"
$SSH 'echo connected' || { echo "!! SSH failed — is the instance RUNNING and port 22 open?" >&2; exit 1; }

echo "==> Opening firewall on the VM (ufw)"
$SSH 'sudo ufw allow 22/tcp >/dev/null 2>&1; sudo ufw allow 3001/tcp >/dev/null 2>&1; sudo ufw --force enable >/dev/null 2>&1; echo ufw-ok'

echo "==> Installing Node 22 + PM2 (may take a few minutes)"
$SSH 'curl -fsSL https://deb.nodesource.com/setup_22.x | sudo -E bash - >/dev/null 2>&1 && sudo apt-get install -y nodejs >/dev/null 2>&1 && sudo npm install -g pm2 >/dev/null 2>&1 && echo installed && node -v'

echo "==> Copying project (excluding node_modules/.git/dist/data)"
tar --exclude=node_modules --exclude=.git --exclude=dist --exclude=data \
    -czf /tmp/rxtruth-src.tgz .
$SCP /tmp/rxtruth-src.tgz "$USER@$IP:/tmp/rxtruth-src.tgz"
$SSH 'rm -rf ~/rxtruth && mkdir -p ~/rxtruth && tar -xzf /tmp/rxtruth-src.tgz -C ~/rxtruth && mkdir -p ~/rxtruth/data && echo copied'

echo "==> Installing deps + building"
$SSH 'cd ~/rxtruth && npm ci --silent && npm run build && echo built'

echo "==> Starting under PM2"
$SSH 'cd ~/rxtruth && pm2 delete rxtruth >/dev/null 2>&1 || true; pm2 start dist/server.js --name rxtruth && pm2 save >/dev/null && echo started'

echo "==> Enabling PM2 on boot"
$SSH 'sudo env PATH=$PATH:/usr/bin pm2 startup systemd -u '"$USER"' --hp /home/'"$USER"' >/dev/null 2>&1; pm2 save >/dev/null 2>&1; echo boot-ok'

echo "==> Keeping Oracle from reclaiming the host (health ping + memory keepalive)"
# Oracle reclaims idle Always Free instances when CPU AND network AND memory are
# all under 20% for 7 days. The health ping covers CPU/network; the keepalive
# script holds a tmpfs buffer so memory stays above the line too.
$SSH '(crontab -l 2>/dev/null | grep -v "localhost:3001/api/health" | grep -v "rxtruth/scripts/keepalive.sh";
       echo "*/5 * * * * curl -s http://localhost:3001/api/health >/dev/null";
       echo "*/5 * * * * bash ~/rxtruth/scripts/keepalive.sh >/dev/null 2>&1") | crontab - && echo cron-ok'

echo "==> Verifying"
$SSH 'sleep 3; curl -s http://localhost:3001/api/health'

echo ""
echo "======================================================"
echo "  RxTruth is live:"
echo "    Dashboard: http://$IP:3001/"
echo "    Health:    http://$IP:3001/api/health"
echo "======================================================"
echo ""
echo "First run may take ~1 min to answer. If unreachable from outside,"
echo "confirm BOTH firewalls: Oracle VCN security list AND ufw."
