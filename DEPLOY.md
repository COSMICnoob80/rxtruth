# Deploying RxTruth

One Dockerfile drives every target. Pick a platform:

| Platform | Cost | Persistence | Command | Status |
|---|---|---|---|---|
| **Oracle Cloud Always Free** | **$0 forever** | Volume (200 GB) | see [`DEPLOY_ORACLE.md`](./DEPLOY_ORACLE.md) | Recommended — capacity-gated (see playbook) |
| **Fly.io** | ~$5/mo | Volume | `fly launch && fly deploy` | Works immediately |
| **Render** | $7/mo (free tier sleeps) | Disk | connect repo, uses `render.yaml` | Works immediately |
| **Railway** | $5/mo | Volume | `railway up` | **Trial expired** on this account |

> **Requirement:** a URL that stays up when your laptop is off. Only a cloud host
> does that — a local Docker + tunnel (see `scripts/serve-public.sh`) dies on shutdown.

---

## Shared: environment variables

| Variable | Value |
|---|---|
| `PORT` | `3001` |
| `RUN_TOKEN` | *random secret — protects `POST /api/run`* |
| `TELEGRAPH_BASE_URL` | `http://13.237.89.59:7044` |
| `GROQ_MODEL` | `groq/compound-mini` |
| `SOLANA_PRIVATE_KEY` | *devnet wallet Base58 key* |
| `SOLANA_NETWORK` | `devnet` |
| `CRON_SCHEDULE` | `0 */6 * * *` |
| `MAX_CLAIMS_PER_RUN` | `8` |
| `HARVEST_QUERIES` | `viral health claim,miracle cure warning,health misinformation trend,dangerous home remedy,viral medical advice` |

Optional (X/Twitter auto-posting): `X_APP_KEY`, `X_APP_SECRET`, `X_ACCESS_TOKEN`, `X_ACCESS_SECRET`.

## Shared: persistence

SQLite lives at `data/rxtruth.db` (`src/store.ts`). Every platform config here mounts a
volume at `/app/data`; without it, each deploy wipes verified claims.

---

## Fly.io

```bash
fly auth login
fly launch --copy-config --no-deploy    # uses fly.toml
fly volumes create rxtruth_data --size 1
fly secrets set RUN_TOKEN=<secret> SOLANA_PRIVATE_KEY=<key>
fly deploy
```
Health: `https://rxtruth.fly.dev/api/health`

## Render

Push to GitHub, then Render → New → **Blueprint** → pick this repo (`render.yaml`).
Set the `sync: false` secrets (`RUN_TOKEN`, `SOLANA_PRIVATE_KEY`) in the dashboard.

## Oracle Cloud (free, permanent)

Full playbook in [`DEPLOY_ORACLE.md`](./DEPLOY_ORACLE.md) — covers the A1.Flex
capacity wall and three ways around it.

```bash
# after the VM exists and port 3001 is open:
bash scripts/oracle-deploy-remote.sh <PUBLIC_IP>
```

---

## Verify any deploy

```bash
curl https://<your-host>/api/health
# -> {"ok":true,"uptime_s":42,"telegraph":"http://13.237.89.59:7044","network":"devnet"}
```

## Troubleshooting

- **Build fails** → run `npm run build` locally first; TypeScript errors surface there.
- **402 from Miners** → `SOLANA_PRIVATE_KEY` missing, or the wallet has no devnet USDC.
- **Cron not firing** → `node-cron` runs in-process; if the container restarts, the 6h window resets.
- **SQLite lost after deploy** → the `/app/data` volume isn't mounted.
