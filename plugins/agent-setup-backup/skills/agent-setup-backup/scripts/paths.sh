# kind|source under $HOME|path in the repo|extra rsync exclude. json and toml are sanitized;
# mapping_entries adds mfile and mdir entries, which backup drops from the repo once the source is gone.

CONFIG_FILE="$HOME/.config/agent-setup-backup/config"
MANAGED_ROOTS="CLAUDE.md .claude.json .claude codex extra"
DIR_EXCLUDES=(.DS_Store '*.lock' '*.pid' .trash/ node_modules/ '*.bak' '*.bak-*')

MAPPING_TABLE='file|.claude/CLAUDE.md|CLAUDE.md|
json|.claude.json|.claude.json|
json|.claude/settings.json|.claude/settings.json|
json|.claude/settings.local.json|.claude/settings.local.json|
file|.claude/keybindings.json|.claude/keybindings.json|
dir|.claude/agents|.claude/agents|
dir|.claude/skills|.claude/skills|/synced/
dir|.claude/commands|.claude/commands|
dir|.claude/scripts|.claude/scripts|
dir|.claude/output-styles|.claude/output-styles|
dir|.claude/rules|.claude/rules|
dir|.claude/hooks|.claude/hooks|
file|.claude/plugins/installed_plugins.json|.claude/plugins/installed_plugins.json|
file|.claude/plugins/known_marketplaces.json|.claude/plugins/known_marketplaces.json|
file|.claude/plugins/config.json|.claude/plugins/config.json|
toml|.codex/config.toml|codex/config.toml|
file|.codex/AGENTS.md|codex/AGENTS.md|
json|.codex/hooks.json|codex/hooks.json|
dir|.codex/hooks|codex/hooks|
dir|.codex/agents|codex/agents|
dir|.codex/rules|codex/rules|
dir|.codex/commands|codex/commands|
dir|.codex/skills|codex/skills|.system/
file|AGENTS.md|codex/home/AGENTS.md|
file|.agents/plugins/marketplace.json|codex/dot-agents/plugins/marketplace.json|
dir|.agents/skills|codex/dot-agents/skills|'

resolve_repo() {
  local flag=$1 env_repo=${AGENT_SETUP_REPO:-}
  REPO_DIR="" EXTRA_FILES=""
  if [ -f "$CONFIG_FILE" ]; then . "$CONFIG_FILE"; fi
  REPO=${flag:-${env_repo:-$REPO_DIR}}
  if [ -z "$REPO" ]; then
    cat >&2 <<EOF
No backup repo configured. Point the scripts at a local clone of your PRIVATE backup repo, one of:
  --repo DIR
  export AGENT_SETUP_REPO=DIR
  echo 'REPO_DIR="\$HOME/path/to/clone"' >> $CONFIG_FILE
EOF
    exit 1
  fi
  if [ ! -e "$REPO/.git" ]; then
    echo "Not the root of a git repository: $REPO" >&2
    exit 1
  fi
  REPO=$(cd "$REPO" && pwd)
}

list_names() {
  local d
  for d in "$@"; do
    if [ -d "$d" ]; then ls -A "$d"; fi
  done | sort -u
}

mapping_entries() {
  local repo=$1 name p
  printf '%s\n' "$MAPPING_TABLE" | while IFS='|' read -r kind src dest extra; do
    printf '%s|%s|%s|%s\n' "$kind" "$HOME/$src" "$dest" "$extra"
  done
  list_names "$HOME/.claude" "$repo/.claude" | grep -E '\.(md|sh)$' | grep -vx 'CLAUDE.md' |
    while IFS= read -r name; do
      if [ -f "$HOME/.claude/$name" ] || [ -f "$repo/.claude/$name" ]; then
        printf 'mfile|%s|%s|\n' "$HOME/.claude/$name" ".claude/$name"
      fi
    done
  list_names "$HOME/.claude/projects" "$repo/.claude/projects" | while IFS= read -r name; do
    if [ -d "$HOME/.claude/projects/$name/memory" ] || [ -d "$repo/.claude/projects/$name/memory" ]; then
      printf 'mdir|%s|%s|\n' "$HOME/.claude/projects/$name/memory" ".claude/projects/$name/memory"
    fi
  done
  for p in $EXTRA_FILES; do
    printf 'file|%s|%s|\n' "$p" "extra/$(basename "$p")"
  done
}

set_excludes() {
  local p
  EXCL=()
  for p in "${DIR_EXCLUDES[@]}"; do EXCL+=("--exclude=$p"); done
  if [ -n "$1" ]; then EXCL+=("--exclude=$1"); fi
}
