# Handoff — rxtruth (Prescription Truth)

_Last pass: 2026-11-22 (Hermes hygiene, kanban t_24af2dcb)_

## What was done
- Committed the whole deploy layer that had been left untracked: `Dockerfile`,
  `.dockerignore`, `fly.toml`, `railway.toml`, `render.yaml`, `oracle-install.sh`,
  the four `scripts/*.sh` helpers, `DEPLOY.md` + `DEPLOY_ORACLE.md`, and the
  public half of the Oracle SSH key.
- Pushed to `origin/main` (COSMICnoob80/rxtruth).

## State at handoff
- Working tree clean. Live app: the Railway/Fly deployment described in DEPLOY.md.
- `ssh-key-2026-09-14.key` (private) stays local — it is covered by `*.key` in
  `.gitignore`. Only the `.pub` file is in git.

## Rules for the next worker
- Branch: `main`. Remote: https://github.com/COSMICnoob80/rxtruth.git
- Never commit `.env` (gitignored) or the private key.
- `JUDGE-NOTES.md` is deliberately ignored — internal notes, not published.
