# RxTruth on Oracle Cloud Always Free — Tactical Playbook

**Goal:** a permanent, $0/month VM that survives your laptop being off.
**Blocker being solved:** `Out of capacity for shape VM.Standard.A1.Flex`.

Oracle's Always Free A1 (ARM) capacity is globally scarce and opens/closes
unpredictably. Singapore (`ap-singapore-1`) is single-AD and one of the tightest.
Below are the tactics in order of how fast they unblock you.

---

## TACTIC 1 — Upgrade to Pay-As-You-Go (fastest, still $0)

This is the real fix. It does **not** charge you and does **not** change region.

1. Console → top-right **Profile** → **Billing & Cost Management** → **Upgrade to Pay As You Go**
2. Add the card (already on file) → confirm
3. Go to Compute → Instances → Create Instance → **VM.Standard.A1.Flex** → Create

**Why it works:** Always Free resources stay free, but your tenancy moves from the
free-only starvation pool into the paid capacity pool — which has headroom.
Set a **budget alert at $1** (Billing → Budgets) so you can never be surprised.
Most people who "can't get capacity" fix it exactly this way.

If you stay pure-free, use TACTIC 2 or 3 instead.

---

## TACTIC 2 — Fresh account in ap-mumbai-1 (pure free)

Home region is permanent per tenancy, so Singapore can't be changed — but a **new
account can pick a better region**. Mumbai has the best reported Always-Free A1
capacity in Asia.

1. Sign up again at https://cloud.oracle.com/ with a **different email**
2. Home region: **ap-mumbai-1** (or `us-ashburn-1`)
3. Card for identity verification ($0 charged on free resources)
4. Create the instance there (see "Create the VM" below)

---

## TACTIC 3 — Auto-retry poller (pure free, Singapore)

Capacity does free up sporadically. Instead of clicking Create all day, let the
API grab it the instant it appears.

Prereqs (one-time):
1. Console → Profile → **My profile** → **API keys** → **Add API key** → Generate
   key pair → download the private key. Note the **fingerprint**, **tenancy OCID**, **user OCID**.
2. Configure the CLI (already installed locally as `~/.local/bin/oci`):
   ```bash
   oci setup config
   ```
3. Grab your **compartment OCID** (Identity → Compartments) and **subnet OCID**
   (Networking → VCN → Subnets).

Then run:
```bash
cd rxtruth
OCI_COMPARTMENT_ID=ocid1.compartment.oc1..xxxx \
OCI_SUBNET_ID=ocid1.subnet.oc1..xxxx \
OCI_SSH_KEY_FILE=$HOME/.ssh/id_ed25519.pub \
OCI_OCPUS=1 OCI_MEM_GB=6 \
bash scripts/oracle-capacity-poll.sh
```
It polls every 60s, prints the public IP on success, and exits. Ctrl-C to stop.
Run it in a `tmux`/`screen` session so it survives closing your terminal.

---

## TACTIC 4 — Ask small, then grow

> **Changed June 2026:** the Always Free A1 allowance is now **2 OCPU / 12 GB total**
> (it used to be 4 / 24). That is the ceiling — you cannot resize above it, so do
> not plan around a 4-core box.

`1 OCPU / 6 GB` fits far more often than `2 OCPU / 12 GB`. Once the instance is
RUNNING: **Stop instance → Edit shape → 2 OCPU / 12 GB → Start.** The resize
often succeeds where a fresh full-size create does not.

The poller defaults to the full 2 / 12. When capacity is tight, run it smaller:

```bash
OCI_OCPUS=1 OCI_MEM_GB=6 bash scripts/oracle-capacity-poll.sh
```

---

## Create the VM (after a tactic unblocks capacity)

1. Compute → Instances → **Create Instance**
2. Name: `rxtruth`
3. Shape → **VM.Standard.A1.Flex** (start at 1 OCPU / 6 GB if capacity is tight,
   max 2 OCPU / 12 GB)
4. Image → any current **Canonical Ubuntu** (NOT Oracle Linux — the deploy targets
   Ubuntu; the 22.04 label is stale, pick whatever Ubuntu the console offers)
5. Networking → your VCN → **Assign a public IPv4 address** ✔
6. SSH keys → **Paste public key** → contents of `~/.ssh/id_ed25519.pub`
7. Boot volume: default (≤200 GB is Always Free)
8. **Create** → wait for **RUNNING** → copy the **Public IP**

## Open port 3001 — BOTH firewalls

**Cloud (VCN):** Instance page → VCN link → **Default Security List** → Add Ingress Rule
→ Source `0.0.0.0/0`, Protocol **TCP**, Destination Port **3001** → Add.

**Host (ufw):** handled automatically by the deploy script below.

## Deploy — one command from your machine

```bash
cd rxtruth
bash scripts/oracle-deploy-remote.sh <PUBLIC_IP>
# optional: bash scripts/oracle-deploy-remote.sh <PUBLIC_IP> ubuntu ~/.ssh/id_ed25519
```

It installs Node 22 + PM2, copies the project, builds, starts under PM2, enables
boot-start, opens ufw, and adds the anti-reclamation health ping.

Then fill in the VM's `.env` (the script copies yours) and restart:
```bash
ssh ubuntu@<PUBLIC_IP>
nano ~/rxtruth/.env     # set SOLANA_PRIVATE_KEY + RUN_TOKEN
pm2 restart rxtruth
```

## Verify

```bash
curl http://<PUBLIC_IP>:3001/api/health
# -> {"ok":true,"uptime_s":...,"telegraph":"http://13.237.89.59:7044","network":"devnet"}
```
- Dashboard: `http://<PUBLIC_IP>:3001/`
- Health (for the Alexandria submission): `http://<PUBLIC_IP>:3001/api/health`

## Make the URL permanent

The public IP is ephemeral (changes on stop/start). Networking → **Reserved Public IPs**
→ Reserve, then associate it. Optionally add a Cloudflare A record for a domain.

---

## Alternative: keep-only scripts

- `oracle-install.sh` — the same deploy, but copied onto the VM and run there.
- `scripts/oracle-capacity-poll.sh` — auto-grab capacity via the API.
- `scripts/oracle-deploy-remote.sh` — drive the deploy from your machine.
- `scripts/serve-public.sh` — local Docker + Cloudflare tunnel (needs your machine ON).

## Troubleshooting

- `curl: (7) Failed to connect` → one of the two firewalls is closed (VCN or ufw).
- `pm2: command not found` after install → `source ~/.bashrc` or reopen the shell.
- Idle reclamation → Oracle reclaims an Always Free instance when, over a **7-day**
  window, CPU **and** network **and** memory are all below 20% (memory applies to A1).
  A `/api/health` ping only exercises CPU/network, so the deploy script also installs a
  small memory guard — see `scripts/keepalive.sh`.
- Capacity still refused after TACTIC 1 → open a support ticket; PAYG tenancies get priority.
