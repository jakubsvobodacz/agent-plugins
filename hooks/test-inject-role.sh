#!/usr/bin/env bash
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
HOOK="$HERE/inject-role.sh"
INSTALL="$ROOT/scripts/install-roles.sh"
fail=0

role_of() {
  local event="$1" payload="$2"; shift 2
  env -u AGENT_ROLES_RESIDENT_AGENT_TYPES PLUGIN_ROOT="$ROOT" "$@" bash "$HOOK" "$event" <<<"$payload" \
    | jq -r '.hookSpecificOutput.additionalContext' | head -1
}

event_of() {
  PLUGIN_ROOT="$ROOT" bash "$HOOK" "$1" <<<"$2" | jq -r '.hookSpecificOutput.hookEventName'
}

check() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected '$2', got '$3'"; fail=1; fi
}

SESSION='{"session_id":"s1","hook_event_name":"SessionStart","source":"startup","cwd":"/tmp","model":"m","permission_mode":"default","transcript_path":null}'
SUB='{"session_id":"s1","hook_event_name":"SubagentStart","agent_id":"a1","agent_type":"scout","turn_id":"t1","cwd":"/tmp","model":"m","permission_mode":"default","transcript_path":null}'

check "session start is the orchestrator"           "# Orchestrator role"    "$(role_of SessionStart "$SESSION")"
check "session start echoes its event name"          "SessionStart"           "$(event_of SessionStart "$SESSION")"
check "subagent start echoes its event name"         "SubagentStart"          "$(event_of SubagentStart "$SUB")"
check "a subagent is a task worker"                  "# Task worker role"     "$(role_of SubagentStart "$SUB")"
check "default role subagent is a task worker"       "# Task worker role"     "$(role_of SubagentStart '{"agent_id":"a2","agent_type":"default"}')"
check "no agent_type is a task worker"               "# Task worker role"     "$(role_of SubagentStart '{}')"
check "no resident types configured by default"      "# Task worker role"     "$(role_of SubagentStart '{"agent_type":"watcher"}')"
check "resident type from comma list"                "# Resident worker role" "$(role_of SubagentStart '{"agent_type":"watcher"}' AGENT_ROLES_RESIDENT_AGENT_TYPES='x,watcher')"
check "resident type from space list"                "# Resident worker role" "$(role_of SubagentStart '{"agent_type":"watcher"}' AGENT_ROLES_RESIDENT_AGENT_TYPES='x watcher')"
check "partial name is not resident"                 "# Task worker role"     "$(role_of SubagentStart '{"agent_type":"watch"}' AGENT_ROLES_RESIDENT_AGENT_TYPES='watcher')"
check "session start with an agent_id prints nothing" ""                      "$(PLUGIN_ROOT="$ROOT" bash "$HOOK" SessionStart <<<'{"agent_id":"a1"}' | head -1)"
check "unknown event prints nothing"                 ""                       "$(PLUGIN_ROOT="$ROOT" bash "$HOOK" Stop <<<'{}' | head -1)"
check "falls back to the script's own plugin dir"    "# Task worker role"     "$(env -u PLUGIN_ROOT -u CLAUDE_PLUGIN_ROOT bash "$HOOK" SubagentStart <<<'{}' | jq -r '.hookSpecificOutput.additionalContext' | head -1)"

ORCH_BYTES=$(wc -c < "$ROOT/roles/orchestrator.md" | tr -d ' ')
check "orchestrator role stays under 12 KB"          "yes"                    "$([ "$ORCH_BYTES" -lt 12000 ] && echo yes || echo "no ($ORCH_BYTES bytes)")"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/home"
printf 'model = "base-model"\nmodel_reasoning_effort = "high"\n\n[features]\nmodel = "not-this"\n' > "$TMP/home/config.toml"

CODEX_HOME="$TMP/home" bash "$INSTALL" --model scout=cheap-model >/dev/null
check "install writes scout"                          "yes" "$([ -f "$TMP/home/agents/scout.toml" ] && echo yes || echo no)"
check "install pins the requested scout model"        'model = "cheap-model"' "$(grep '^model =' "$TMP/home/agents/scout.toml")"
check "install defaults to the config.toml model"     'model = "base-model"'  "$(grep '^model =' "$TMP/home/agents/implementer.toml")"
check "installed role keeps its effort"               'model_reasoning_effort = "high"' "$(grep '^model_reasoning_effort' "$TMP/home/agents/implementer.toml")"
check "installed role parses as TOML with a name"     "implementer" "$(python3 -c 'import sys,tomllib;print(tomllib.load(open(sys.argv[1],"rb"))["name"])' "$TMP/home/agents/implementer.toml")"

echo 'name = "scout"' > "$TMP/home/agents/scout.toml"
set +e
CODEX_HOME="$TMP/home" bash "$INSTALL" >/dev/null 2>&1
rc=$?
set -e
check "install refuses to overwrite a foreign role"   "1 scout" "$rc $(awk -F'"' '/^name/{print $2}' "$TMP/home/agents/scout.toml")"
check "foreign role file left untouched"               "1" "$(wc -l < "$TMP/home/agents/scout.toml" | tr -d ' ')"

CODEX_HOME="$TMP/home" bash "$INSTALL" --uninstall >/dev/null
check "uninstall removes managed roles"                "no"  "$([ -f "$TMP/home/agents/implementer.toml" ] && echo yes || echo no)"
check "uninstall keeps foreign roles"                  "yes" "$([ -f "$TMP/home/agents/scout.toml" ] && echo yes || echo no)"

mkdir -p "$TMP/bare"
CODEX_HOME="$TMP/bare" bash "$INSTALL" >/dev/null
check "no config model means no model line"            "" "$(grep '^model =' "$TMP/bare/agents/scout.toml" || true)"

exit $fail
