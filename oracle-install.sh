#!/bin/bash
# RxTruth Oracle Cloud bootstrap -- run once after SSH into the VM
set -e
echo "==> RxTruth Oracle bootstrap"
echo "    Run this INSIDE the Oracle VM (ubuntu@<public-ip>)"
echo ""

# 1. System firewall
sudo ufw allow 22/tcp
sudo ufw allow 3001/tcp
sudo ufw --force enable

# 2. Install Node via fnm (fast, no nvm hangs)
echo "==> Installing fnm + Node 22"
curl -fsSL https://fnm.vercel.app/install | bash -s -- --skip-shell
export PATH="$HOME/.local/share/fnm:$PATH"
eval "$(fnm env --shell bash)"
fnm install 22
node -v && npm -v

# 3. Clone RxTruth
echo "==> Cloning rxtruth"
cd ~
if [ -d rxtruth ]; then echo "rxtruth exists, pulling..."; cd rxtruth && git pull; else git clone https://github.com/COSMICnoob80/rxtruth.git rxtruth && cd rxtruth; fi
npm ci && npm run build

# 4. Write .env (user fills SOLANA_PRIVATE_KEY after)
if [ ! -f .env ]; then
  cat > .env << 'ENVEOF'
PORT=3001
SOLANA_NETWORK=devnet
GROQ_MODEL=groq/compound-mini
TELEGRAPH_BASE_URL=http://13.237.89.59:7044
RUN_TOKEN=REPLACE_ME
SOLANA_PRIVATE_KEY=
CRON_SCHEDULE=0 */6 * * *
MAX_CLAIMS_PER_RUN=8
HARVEST_QUERIES=viral health claim,miracle cure warning,health misinformation trend,dangerous home remedy,viral medical advice
ENVEOF
  echo "=> Created .env — fill SOLANA_PRIVATE_KEY + RUN_TOKEN!"
fi

# 5. PM2 as daemon
echo "==> Installing PM2"
npm i -g pm2
pm2 start dist/server.js --name rxtruth
pm2 startup systemd -u ubuntu --hp $HOME | tail -1 | bash
pm2 save

# 6. Anti-reclamation health ping
(crontab -l 2>/dev/null; echo "*/5 * * * * curl -s http://localhost:3001/api/health >/dev/null") | crontab -

echo ""
echo "==> DONE. Test: curl http://localhost:3001/api/health"
echo "    Public URL: http://$(curl -s http://169.254.169.254/opc/v2/instance/canonicalRegionName 2>/dev/null || hostname -I | awk '{print $1}'):3001"
echo "    Next: fill .env (SOLANA_PRIVATE_KEY + RUN_TOKEN), then: pm2 restart rxtruth"
