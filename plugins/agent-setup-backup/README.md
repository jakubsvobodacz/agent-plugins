# agent-setup-backup

A skill for Claude Code and Codex that backs up both tools' configuration into a private git repo you own, and restores it on this or a new machine.

Secret values are replaced with `PLACEHOLDER` before anything is staged. Then every staged file is scanned for token-shaped values, and any hit aborts the backup before the commit. The scan prints file names and line numbers, never the secret.

## What gets backed up

Paths are relative to your home folder on the left and to the backup repo on the right.

| Live | In the repo | Notes |
|---|---|---|
| `.claude/CLAUDE.md` | `CLAUDE.md` | |
| `.claude.json` | `.claude.json` | sanitized |
| `.claude/settings.json`, `.claude/settings.local.json` | `.claude/` | sanitized |
| `.claude/keybindings.json` | `.claude/` | |
| `.claude/{agents,skills,commands,scripts,output-styles,rules,hooks}/` | `.claude/<folder>/` | mirrored |
| `.claude/plugins/{installed_plugins,known_marketplaces,config}.json` | `.claude/plugins/` | nothing else from `plugins/` |
| `.claude/*.md`, `.claude/*.sh` | `.claude/` | for example a status line script; `*.bak-*` files do not match |
| `.claude/projects/*/memory/` | `.claude/projects/<name>/memory/` | auto-memory only, never transcripts |
| `.codex/config.toml` | `codex/config.toml` | sanitized |
| `.codex/AGENTS.md` | `codex/AGENTS.md` | |
| `.codex/hooks.json` | `codex/hooks.json` | sanitized |
| `.codex/{hooks,agents,rules,commands,skills}/` | `codex/<folder>/` | mirrored, without `skills/.system/` |
| `AGENTS.md` | `codex/home/AGENTS.md` | |
| `.agents/plugins/marketplace.json` | `codex/dot-agents/plugins/marketplace.json` | |
| `.agents/skills/` | `codex/dot-agents/skills/` | mirrored |
| `EXTRA_FILES` from the config | `extra/<file name>` | |

Mirrored folders are copied with `rsync --delete`, so a file you delete locally disappears from the backup too. They skip `.DS_Store`, `*.lock`, `*.pid`, `*.bak`, `*.bak-*`, `.trash/` and `node_modules/`. A memory folder or top-level `.md`/`.sh` file that no longer exists locally is dropped from the repo.

## What is never backed up

- Credentials: `.claude/.credentials.json` and `.codex/auth.json`.
- History, sessions, transcripts, logs, telemetry, file history and caches.
- Plugin `cache/` and `data/` folders and plugin catalogs. Installed plugins are recorded in `installed_plugins.json` and `config.toml` instead.
- All of `.codex/plugins/`, which holds a large app-server binary.
- SQLite databases.
- Remote settings and policy files, which your organization manages.

## Sanitizing

Values of keys that look secret (`*_TOKEN`, `*_API_KEY`, `*_PASSWORD`, `*_SECRET`, `*_PAT`, `apiKey`, `accessToken`, `Authorization`, `token` and similar) become `PLACEHOLDER`, at any depth in JSON and in TOML `key = "value"` lines and inline tables. `Bearer <token>` becomes `Bearer PLACEHOLDER`. Values that only reference an environment variable, such as `${GITHUB_TOKEN}`, are kept. Token-shaped strings, passwords in database URLs and `?token=` query parameters are replaced wherever they appear in those files.

The scan then checks every staged file, Markdown and scripts included, for GitHub, GitLab, Slack, Anthropic, OpenAI, Google, AWS, Stripe and Context7 token shapes, private keys, bearer tokens, database URLs with a password, and token assignments. A hit in a file that is not sanitized, such as a skill or script, aborts the backup: move that secret into an environment variable and run it again.

## Requirements

macOS or Linux with bash, git, rsync and python3. `gh` is optional; with it, the backup refuses to push to a GitHub repo that is not private.

## Install

Claude Code:

```bash
claude plugin marketplace add jakubsvobodacz/agent-plugins
claude plugin install agent-setup-backup@jakubsvobodacz
```

Codex:

```bash
codex plugin marketplace add jakubsvobodacz/agent-plugins
codex plugin add agent-setup-backup@jakubsvobodacz
```

## Configure

Create a private repo and clone it, for example with `gh repo create agent-setup --private --clone`. Then tell the scripts where the clone is:

```bash
mkdir -p ~/.config/agent-setup-backup
cat > ~/.config/agent-setup-backup/config <<'EOF'
REPO_DIR="$HOME/agent-setup"
EXTRA_FILES="$HOME/.tmux.conf"
EOF
```

`EXTRA_FILES` is optional and takes space-separated absolute paths. `--repo DIR` or `AGENT_SETUP_REPO` override `REPO_DIR` for one run. The scripts never guess a repo.

## Use

Ask your agent to back up or restore your setup, or invoke the skill: `/agent-setup-backup:agent-setup-backup` in Claude Code, `$agent-setup-backup` in Codex. The scripts in `skills/agent-setup-backup/scripts/` also work on their own:

```bash
scripts/backup.sh --dry-run          # copy, sanitize, scan, list changes, commit nothing
scripts/backup.sh -m "message"       # commit and push
scripts/backup.sh --no-push          # commit only
scripts/restore.sh                   # list each entry as same, differs, missing locally or missing in backup
scripts/restore.sh --apply --only codex
scripts/restore.sh --apply ~/.claude/skills
```

`restore.sh --apply` first copies every live file or folder it replaces to `~/.agent-setup-restore-backups/<timestamp>/`. It merges folders, so local-only files stay. Sanitized files are restored only when the live file does not exist; pass `--force-sanitized` to overwrite them anyway. Afterwards it lists every restored file that still contains `PLACEHOLDER`.

After a restore, put your secrets back in place of each `PLACEHOLDER`, sign in to both tools again, restart them, and in Codex re-trust plugin hooks with `/hooks`.

`scripts/test.sh` runs the test suite against a fake home folder and a temporary repo. It needs no network.

## License

MIT
