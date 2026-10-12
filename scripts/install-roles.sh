#!/usr/bin/env bash
set -euo pipefail

PLUGIN_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLUGIN_NAME="$(basename "$PLUGIN_DIR")"
if command -v jq >/dev/null 2>&1 && [ -r "$PLUGIN_DIR/.codex-plugin/plugin.json" ]; then
  PLUGIN_NAME="$(jq -r '.name // empty' "$PLUGIN_DIR/.codex-plugin/plugin.json")"
fi
SRC_DIR="$PLUGIN_DIR/agents"
CODEX_DIR="${CODEX_HOME:-$HOME/.codex}"
DEST_DIR="$CODEX_DIR/agents"
CONFIG_FILE="$CODEX_DIR/config.toml"
MARKER="# Installed by the ${PLUGIN_NAME} Codex plugin (scripts/install-roles.sh). Re-run it to update."

DEFAULT_MODEL=""
ROLE_MODELS=""
FORCE=false
DRY_RUN=false
UNINSTALL=false

usage() {
  cat <<USAGE
Usage: install-roles.sh [options]

Copies this plugin's subagent roles (agents/*.toml) into \$CODEX_HOME/agents
(default ~/.codex/agents), where Codex loads custom agent roles from.

Options:
  --model ROLE=MODEL    Pin MODEL for ROLE (repeatable), e.g. --model scout=<cheaper-model>
  --default-model MODEL Model for roles without --model. Defaults to the top-level
                        'model' in \$CODEX_HOME/config.toml; without one, roles
                        inherit the parent session's model.
  --dest DIR            Install into DIR instead of \$CODEX_HOME/agents
  --force               Overwrite role files this plugin did not install
  --dry-run             Print what would be written, change nothing
  --uninstall           Remove the role files this plugin installed
  -h, --help            Show this help
USAGE
}

while [ $# -gt 0 ]; do
  case "$1" in
    --model) ROLE_MODELS="${ROLE_MODELS}${2}"$'\n'; shift 2 ;;
    --model=*) ROLE_MODELS="${ROLE_MODELS}${1#--model=}"$'\n'; shift ;;
    --default-model) DEFAULT_MODEL="$2"; shift 2 ;;
    --default-model=*) DEFAULT_MODEL="${1#--default-model=}"; shift ;;
    --dest) DEST_DIR="$2"; shift 2 ;;
    --dest=*) DEST_DIR="${1#--dest=}"; shift ;;
    --force) FORCE=true; shift ;;
    --dry-run) DRY_RUN=true; shift ;;
    --uninstall) UNINSTALL=true; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "install-roles.sh: unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if [ -z "$DEFAULT_MODEL" ] && [ -r "$CONFIG_FILE" ]; then
  DEFAULT_MODEL="$(awk '
    /^[[:space:]]*\[/ { exit }
    /^[[:space:]]*model[[:space:]]*=/ {
      sub(/^[^=]*=[[:space:]]*/, "")
      gsub(/^"|"[[:space:]]*(#.*)?$/, "")
      print
      exit
    }' "$CONFIG_FILE")"
fi

model_for() {
  local role="$1" line
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    if [ "${line%%=*}" = "$role" ]; then
      printf '%s' "${line#*=}"
      return
    fi
  done <<EOF
$ROLE_MODELS
EOF
  printf '%s' "$DEFAULT_MODEL"
}

is_managed() {
  [ -f "$1" ] && head -n 1 "$1" | grep -qF "$MARKER"
}

shopt -s nullglob
SOURCES=("$SRC_DIR"/*.toml)
if [ ${#SOURCES[@]} -eq 0 ]; then
  echo "install-roles.sh: no role files in $SRC_DIR" >&2
  exit 1
fi

$DRY_RUN || mkdir -p "$DEST_DIR"

status=0
for src in "${SOURCES[@]}"; do
  role="$(awk -F'"' '/^name[[:space:]]*=/ { print $2; exit }' "$src")"
  if [ -z "$role" ]; then
    echo "skip   $src (no name)" >&2
    status=1
    continue
  fi
  dest="$DEST_DIR/$role.toml"

  if $UNINSTALL; then
    if is_managed "$dest"; then
      $DRY_RUN || rm -f "$dest"
      echo "remove $dest"
    elif [ -e "$dest" ]; then
      echo "keep   $dest (not installed by $PLUGIN_NAME)"
    fi
    continue
  fi

  if [ -e "$dest" ] && ! is_managed "$dest" && ! $FORCE; then
    echo "skip   $dest exists and was not installed by $PLUGIN_NAME (use --force)" >&2
    status=1
    continue
  fi

  model="$(model_for "$role")"
  content="$MARKER"$'\n'
  if [ -n "$model" ]; then
    content="${content}model = \"${model}\""$'\n'
  fi
  content="${content}$(grep -v '^model[[:space:]]*=' "$src")"$'\n'

  if $DRY_RUN; then
    echo "--- would write $dest"
    printf '%s' "$content"
  else
    printf '%s' "$content" > "$dest.tmp"
    mv "$dest.tmp" "$dest"
    echo "write  $dest (model: ${model:-inherited from the parent session})"
  fi
done

exit $status
