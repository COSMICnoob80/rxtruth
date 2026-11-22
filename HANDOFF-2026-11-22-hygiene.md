# Handoff — 2026-11-22 (Hermes hygiene pass)

## What was done
- Committed all tracked modifications (git add -u only; untracked files deliberately left alone) and pushed to origin.
- Unpushed local commits before this pass: 0

## Untracked files (15) — reviewed, NOT committed
?? .dockerignore
?? DEPLOY.md
?? DEPLOY_ORACLE.md
?? Dockerfile
?? HANDOFF-2026-11-22-hygiene.md
?? "Screenshot 2026-09-10 at 20-01-31 Railway.png"
?? fly.toml
?? oracle-install.sh
?? railway.toml
?? render.yaml
?? scripts/keepalive.sh
?? scripts/oracle-capacity-poll.sh

## Rules for the next worker
- NEVER run `git add -A` here (untracked files may include large artifacts).
- Current branch: main. Remote: https://github.com/COSMICnoob80/rxtruth.git.
