#!/usr/bin/env bash
set -u

HERE=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d "${TMPDIR:-/tmp}/agent-setup-backup-test.XXXXXX")
trap 'rm -rf "$T"' EXIT

export HOME="$T/home" GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.invalid
unset AGENT_SETUP_REPO
R="$T/repo"
pass=0 fail=0

check() {
  local what=$1
  shift
  if "$@" >/dev/null 2>&1; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL: $what"; fi
}
not() { ! "$@"; }
has() { grep -qF -- "$2" "$1"; }
jget() { python3 -c $'import json,sys\nd=json.load(open(sys.argv[1]))\nfor k in sys.argv[2:]: d=d[k]\nprint(d)' "$@"; }
jeq() { [ "$(jget "$1" "${@:3}")" = "$2" ]; }
tracked() { [ -n "$(git -C "$R" ls-files -- "$1")" ]; }
put() { mkdir -p "$(dirname "$1")"; printf '%s\n' "$2" > "$1"; }
backup() { "$BASH" "$HERE/backup.sh" "$@" > "$T/out" 2>&1; }
restore() { "$BASH" "$HERE/restore.sh" "$@" > "$T/out" 2>&1; }
rep() { printf "%${2}s" | tr ' ' "$1"; }

# Token-shaped values are assembled at runtime so no literal token is ever committed.
GH_TOK="gh""p_$(rep a 18)$(rep 7 18)"
GL_TOK="glp""at-$(rep b 10)$(rep 3 10)"
SK_TOK="sk-""ant-$(rep c 12)$(rep 9 12)"
BEARER_VAL="$(rep d 16)1234567890"

mkdir -p "$HOME"
put "$HOME/.claude/CLAUDE.md" "global instructions"
put "$HOME/.claude/CLAUDE.md.bak-20260101-000000" "old"
put "$HOME/.claude/role.md" "role"
put "$HOME/.claude/status.sh" "echo status"
put "$HOME/.claude/status.sh.bak-1" "old"
put "$HOME/.claude/.credentials.json" '{"token": "x"}'
put "$HOME/.claude/history.jsonl" '{}'
cat > "$HOME/.claude.json" <<EOF
{
  "mcpServers": {
    "gl": {"command": "x", "env": {"GITLAB_TOKEN": "$GL_TOK", "GITLAB_URL": "https://example.com", "LOG_PATH": "/tmp/x"}},
    "ctx": {"type": "http", "headers": {"Authorization": "Bearer $BEARER_VAL"}}
  },
  "path": "keep-path", "pattern": "keep-pattern", "file_path": "keep-file-path"
}
EOF
put "$HOME/.claude/settings.json" "{\"env\": {\"GITHUB_PAT\": \"$GH_TOK\", \"REF_TOKEN\": \"\${FOO}\"}}"
put "$HOME/.claude/settings.local.json" '{"permissions": {}}'
put "$HOME/.claude/agents/a.md" "agent a"
put "$HOME/.claude/skills/s1/SKILL.md" "skill"
put "$HOME/.claude/skills/s1/x.lock" "lock"
put "$HOME/.claude/skills/s1/SKILL.md.bak-1" "old"
put "$HOME/.claude/skills/.trash/old/SKILL.md" "trash"
put "$HOME/.claude/skills/node_modules/x.js" "js"
put "$HOME/.claude/skills/.DS_Store" "ds"
put "$HOME/.claude/plugins/installed_plugins.json" '{"plugins": {}}'
put "$HOME/.claude/plugins/known_marketplaces.json" '{}'
put "$HOME/.claude/plugins/config.json" '{}'
put "$HOME/.claude/plugins/blocklist.json" '{}'
put "$HOME/.claude/plugins/cache/big/file" "cache"
put "$HOME/.claude/plugins/data/x.json" "data"
put "$HOME/.claude/projects/p1/memory/MEMORY.md" "memory one"
put "$HOME/.claude/projects/p1/transcript.jsonl" "transcript"
put "$HOME/.claude/projects/p2/memory/m.md" "memory two"
mkdir -p "$HOME/.codex"
cat > "$HOME/.codex/config.toml" <<EOF
model = "gpt"
path = "/keep"

[mcp_servers.gl]
command = "x"
env = { GITLAB_TOKEN = "$GL_TOK", MODE = "on" }

[mcp_servers.other.env]
API_KEY = "$SK_TOK"
EOF
put "$HOME/.codex/auth.json" '{"tokens": {}}'
put "$HOME/.codex/AGENTS.md" "codex agents"
put "$HOME/.codex/hooks.json" '{"hooks": {}, "env": {"SLACK_TOKEN": "abc"}}'
put "$HOME/.codex/skills/k/SKILL.md" "codex skill"
put "$HOME/.codex/skills/.system/s/SKILL.md" "system"
put "$HOME/.codex/plugins/.plugin-appserver/bin" "binary"
put "$HOME/.codex/sessions/s.jsonl" "session"
put "$HOME/AGENTS.md" "home agents"
put "$HOME/.agents/plugins/marketplace.json" '{"plugins": []}'
put "$HOME/.agents/skills/z/SKILL.md" "agents skill"
put "$HOME/.tmux.conf" "set -g mouse on"

git init -q "$R"
put "$R/notes.txt" "unrelated"
put "$R/.gitignore" "projects/"
put "$R/.claude/plugins/data/old.json" "old plugin data"
put "$R/.claude/projects/gone/memory/x.md" "stale memory"
put "$R/.claude/ide/1.lock" '{"authToken": "stale"}'
git -C "$R" add -A && git -C "$R" add -f .claude/projects && git -C "$R" commit -qm init
put "$R/scratch.txt" "untracked, must stay untracked"

echo "== configuration"
backup --no-push
check "no repo configured exits non-zero" not backup --no-push
check "no repo configured explains how to configure" has "$T/out" "REPO_DIR"
put "$HOME/.config/agent-setup-backup/config" "REPO_DIR=\"$R\"
EXTRA_FILES=\"\$HOME/.tmux.conf\""

echo "== first backup"
backup --no-push
check "backup succeeds" test $? -eq 0
check "a commit is made" test "$(git -C "$R" log --oneline | wc -l | tr -d ' ')" -eq 2
check "default commit message" has <(git -C "$R" log -1 --format=%s) "Update agent setup - "
check "unrelated untracked file is not staged" not tracked scratch.txt

echo "== JSON sanitize"
check "MCP env token replaced" jeq "$R/.claude.json" PLACEHOLDER mcpServers gl env GITLAB_TOKEN
check "Authorization header replaced" jeq "$R/.claude.json" "Bearer PLACEHOLDER" mcpServers ctx headers Authorization
check "non-secret env kept" jeq "$R/.claude.json" https://example.com mcpServers gl env GITLAB_URL
check "LOG_PATH kept" jeq "$R/.claude.json" /tmp/x mcpServers gl env LOG_PATH
check "path kept" jeq "$R/.claude.json" keep-path path
check "pattern kept" jeq "$R/.claude.json" keep-pattern pattern
check "file_path kept" jeq "$R/.claude.json" keep-file-path file_path
check "settings PAT replaced" jeq "$R/.claude/settings.json" PLACEHOLDER env GITHUB_PAT
check "env reference kept" jeq "$R/.claude/settings.json" '${FOO}' env REF_TOKEN
check "codex hooks.json sanitized" jeq "$R/codex/hooks.json" PLACEHOLDER env SLACK_TOKEN
check "live file untouched" has "$HOME/.claude.json" "$GL_TOK"

echo "== TOML sanitize"
check "inline table token replaced" has "$R/codex/config.toml" 'GITLAB_TOKEN = "PLACEHOLDER"'
check "inline table neighbour kept" has "$R/codex/config.toml" 'MODE = "on"'
check "key = value replaced" has "$R/codex/config.toml" 'API_KEY = "PLACEHOLDER"'
check "path kept in TOML" has "$R/codex/config.toml" 'path = "/keep"'
check "no token left in TOML" not grep -qE "glpat|sk-ant" "$R/codex/config.toml"

echo "== layout"
check "CLAUDE.md at repo root" test -f "$R/CLAUDE.md"
check "no CLAUDE.md under .claude" not test -e "$R/.claude/CLAUDE.md"
check "top-level md copied" tracked .claude/role.md
check "top-level sh copied" tracked .claude/status.sh
check "CLAUDE.md backups excluded" not test -e "$R/.claude/CLAUDE.md.bak-20260101-000000"
check "sh backups excluded" not test -e "$R/.claude/status.sh.bak-1"
check "settings.local.json committed" tracked .claude/settings.local.json
check "agents mirrored" tracked .claude/agents/a.md
check "skills mirrored" tracked .claude/skills/s1/SKILL.md
check "lock files excluded" not test -e "$R/.claude/skills/s1/x.lock"
check "bak files in dirs excluded" not test -e "$R/.claude/skills/s1/SKILL.md.bak-1"
check "skill trash excluded" not test -e "$R/.claude/skills/.trash"
check "node_modules excluded" not test -e "$R/.claude/skills/node_modules"
check ".DS_Store excluded" not test -e "$R/.claude/skills/.DS_Store"
check "only the plugin JSONs" test "$(ls -A "$R/.claude/plugins" | tr '\n' ' ')" = "config.json installed_plugins.json known_marketplaces.json "
check "old plugin data removed from git" not tracked .claude/plugins/data
check "legacy IDE lock files removed" not tracked .claude/ide
check "memory copied despite .gitignore" tracked .claude/projects/p1/memory/MEMORY.md
check "second memory folder copied" tracked .claude/projects/p2/memory/m.md
check "transcripts not copied" not test -e "$R/.claude/projects/p1/transcript.jsonl"
check "stale memory folder dropped" not tracked .claude/projects/gone
check "codex config" tracked codex/config.toml
check "codex AGENTS.md" tracked codex/AGENTS.md
check "codex skills" tracked codex/skills/k/SKILL.md
check "codex .system skills excluded" not test -e "$R/codex/skills/.system"
check "codex plugins never copied" not test -e "$R/codex/plugins"
check "home AGENTS.md" tracked codex/home/AGENTS.md
check "dot-agents marketplace" tracked codex/dot-agents/plugins/marketplace.json
check "dot-agents skills" tracked codex/dot-agents/skills/z/SKILL.md
check "extra file" tracked extra/.tmux.conf
check "no credentials anywhere" test -z "$(find "$R" -name .credentials.json -o -name auth.json -o -name history.jsonl -o -name 'sessions')"

echo "== mirror with delete"
rm "$HOME/.claude/agents/a.md"
put "$HOME/.claude/agents/b.md" "agent b"
rm -r "$HOME/.claude/projects/p2" "$HOME/.claude/role.md"
backup --no-push
check "second backup succeeds" test $? -eq 0
check "deleted agent removed" not tracked .claude/agents/a.md
check "new agent added" tracked .claude/agents/b.md
check "removed memory folder dropped" not tracked .claude/projects/p2
check "removed top-level md dropped" not tracked .claude/role.md
check "nothing left staged" git -C "$R" diff --cached --quiet

echo "== value-scan gate"
head_before=$(git -C "$R" rev-parse HEAD)
put "$HOME/.claude/skills/s1/notes.md" "use $GH_TOK here"
backup --no-push
check "token in .md aborts" test $? -eq 1
check "gate names the file" has "$T/out" ".claude/skills/s1/notes.md"
check "gate never prints the secret" not has "$T/out" "$GH_TOK"
check "nothing committed after .md hit" test "$(git -C "$R" rev-parse HEAD)" = "$head_before"
check "index clean after .md hit" git -C "$R" diff --cached --quiet
rm "$HOME/.claude/skills/s1/notes.md"
put "$HOME/.claude/scripts/call.sh" "curl -H \"Authorization: Bear""er $BEARER_VAL\""
backup --no-push
check "token in .sh aborts" test $? -eq 1
check "gate names the .sh file" has "$T/out" ".claude/scripts/call.sh"
check "nothing committed after .sh hit" test "$(git -C "$R" rev-parse HEAD)" = "$head_before"
rm "$HOME/.claude/scripts/call.sh"

echo "== dry run and push"
put "$HOME/.claude/CLAUDE.md" "changed instructions"
backup --dry-run
check "dry run succeeds" test $? -eq 0
check "dry run lists the change" has "$T/out" "CLAUDE.md"
check "dry run commits nothing" test "$(git -C "$R" rev-parse HEAD)" = "$head_before"
check "dry run leaves index clean" git -C "$R" diff --cached --quiet
git init -q --bare "$T/remote.git"
git -C "$R" remote add origin "$T/remote.git"
backup -m "custom message"
check "push to non-GitHub remote succeeds" test $? -eq 0
check "custom message used" test "$(git --git-dir="$T/remote.git" log -1 --format=%s)" = "custom message"

echo "== restore dry run"
put "$HOME/.claude/agents/b.md" "edited locally"
put "$HOME/.claude/agents/local-only.md" "only here"
rm "$HOME/.claude/status.sh"
put "$HOME/.claude/new.md" "not backed up yet"
restore
check "restore dry run succeeds" test $? -eq 0
check "differs status" grep -qE '^differs +~/.claude/agents ' "$T/out"
check "missing locally status" grep -qE '^missing locally +~/.claude/status.sh ' "$T/out"
check "missing in backup status" grep -qE '^missing in backup +~/.claude/new.md ' "$T/out"
check "same status" grep -qE '^same +~/.codex/AGENTS.md ' "$T/out"
check "dry run changes nothing" has "$HOME/.claude/agents/b.md" "edited locally"

echo "== restore apply"
restore --apply
check "apply succeeds" test $? -eq 0
saved=$(ls -d "$HOME"/.agent-setup-restore-backups/*)
check "live file saved before overwrite" has "$saved/.claude/agents/b.md" "edited locally"
check "file restored from backup" has "$HOME/.claude/agents/b.md" "agent b"
check "local-only file survives" test -f "$HOME/.claude/agents/local-only.md"
check "missing file restored" test -f "$HOME/.claude/status.sh"
check "existing sanitized file skipped" has "$HOME/.claude.json" "$GL_TOK"
check "skip is reported" has "$T/out" "merge by hand"
rm "$HOME/.codex/config.toml"
put "$HOME/.claude/agents/b.md" "edited again"
restore --apply --only codex
check "fresh sanitized file restored" has "$HOME/.codex/config.toml" "PLACEHOLDER"
check "PLACEHOLDER files listed" has "$T/out" "~/.codex/config.toml"
check "--only codex leaves claude alone" has "$HOME/.claude/agents/b.md" "edited again"
restore --apply ~/.claude/agents
check "path filter restores that entry" has "$HOME/.claude/agents/b.md" "agent b"

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
