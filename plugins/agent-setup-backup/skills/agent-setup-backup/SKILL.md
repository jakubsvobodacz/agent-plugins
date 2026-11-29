---
name: agent-setup-backup
description: Backs up Claude Code and OpenAI Codex configuration (instructions, settings, MCP servers, skills, agents, commands, hooks, plugin lists, auto-memory) into a private git repo with secrets replaced by PLACEHOLDER, and restores it on this or a new machine. Use when the user asks to back up, save, snapshot, sync or push their Claude Code or Codex setup or config, or to restore, recover, compare or set up their agent config from a backup.
---

# Agent setup backup

Keep Claude Code and Codex configuration in a private git repo the user owns, without ever committing a secret.

Invoke it as `/agent-setup-backup:agent-setup-backup` in Claude Code or `$agent-setup-backup` in Codex. The scripts live in `scripts/` in this skill's folder (the folder that holds this file).

## Rules

- Never bypass sanitization or the secret scan. Do not edit the scripts, skip a step, or commit by hand to get past them. When the scan aborts, tell the user which files it named and fix the source: move the secret into an environment variable or remove it, then run the backup again.
- Never push to a remote that is not private. `backup.sh` refuses when GitHub reports the repo as public or internal; do not work around it.
- Restore is diff-first. Run `restore.sh` without `--apply`, show the user the listing, and run `--apply` only after the user confirms. Pass `--force-sanitized` only when the user explicitly asks for it, because it puts PLACEHOLDER in place of their working secrets.
- Never print secret values. Show file names and line numbers only.
- The backup needs network access to push and to check repo visibility with `gh`, and it writes outside the project. If your sandbox blocks network or writes outside the working folder (the Codex default), ask for approval to run the script outside the sandbox instead of working around the sandbox.

## First run: configure the repo

The scripts never guess a target. Check whether `~/.config/agent-setup-backup/config` exists. If not:

1. Ask the user for the local path of a clone of their private backup repo. If they have none, offer to create one with `gh repo create <name> --private --clone`, run from the folder where they want the clone.
2. Write the config file:

```bash
mkdir -p ~/.config/agent-setup-backup
cat > ~/.config/agent-setup-backup/config <<'EOF'
REPO_DIR="$HOME/path/to/agent-setup"
# Optional: more files to back up into extra/, space-separated absolute paths
EXTRA_FILES="$HOME/.tmux.conf"
EOF
```

`--repo DIR` or the `AGENT_SETUP_REPO` environment variable override `REPO_DIR` for one run.

## Back up

1. Preview: `scripts/backup.sh --dry-run`. It copies, sanitizes and scans, then lists the changes without committing. The copied files stay in the repo's working tree.
2. If the scan reports secrets, stop and follow the first rule.
3. Back up: `scripts/backup.sh`, optionally with `-m "message"`. Add `--no-push` to commit without pushing.
4. Report the commit, the number of changed files, and anything the script warned about.

The script stages only `CLAUDE.md`, `.claude.json`, `.claude/`, `codex/` and `extra/` in the repo, so other files there are never swept in.

## Restore

1. Make sure the repo clone is up to date (`git -C <repo> pull`).
2. Run `scripts/restore.sh` and show the listing. Each entry is `same`, `differs`, `missing locally` or `missing in backup`. Narrow it with `--only claude`, `--only codex`, or paths such as `~/.claude/skills`.
3. After the user confirms, run `scripts/restore.sh --apply` with the same filters. Every live file or folder it replaces is first copied to `~/.agent-setup-restore-backups/<timestamp>/`. Folders are merged, so local-only files stay.
4. Files the backup holds sanitized (`~/.claude.json`, the Claude settings files, `~/.codex/config.toml`, `~/.codex/hooks.json`) are restored only when the live file does not exist. Otherwise the script reports them; help the user merge the changes by hand.

## After a restore

- Replace every PLACEHOLDER the script lists with the real secret.
- Sign in again: Claude Code and Codex credentials are never backed up.
- Restart Claude Code and Codex. Reinstall plugins listed in `installed_plugins.json` and `config.toml` if they do not come back on their own.
- In Codex, re-trust plugin hooks with `/hooks`.
