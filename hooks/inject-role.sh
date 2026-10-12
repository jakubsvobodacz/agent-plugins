#!/usr/bin/env bash
set -euo pipefail

EVENT="${1:-}"
PAYLOAD=$(cat)
RESIDENT_TYPES="${AGENT_ROLES_RESIDENT_AGENT_TYPES:-}"

case "$EVENT" in
  SessionStart)  ROLE=orchestrator ;;
  SubagentStart) ROLE=task-worker ;;
  *) exit 0 ;;
esac

if command -v jq >/dev/null 2>&1; then
  AGENT_ID=$(printf '%s' "$PAYLOAD" | jq -r '.agent_id // empty' 2>/dev/null || true)
  AGENT_TYPE=$(printf '%s' "$PAYLOAD" | jq -r '.agent_type // empty' 2>/dev/null || true)
else
  AGENT_ID=""
  AGENT_TYPE=""
fi

if [ "$ROLE" = orchestrator ] && [ -n "$AGENT_ID" ]; then
  exit 0
fi

if [ "$ROLE" = task-worker ] && [ -n "$AGENT_TYPE" ] && [ -n "$RESIDENT_TYPES" ]; then
  for candidate in $(printf '%s' "$RESIDENT_TYPES" | tr ',' ' '); do
    if [ "$candidate" = "$AGENT_TYPE" ]; then
      ROLE=resident-worker
      break
    fi
  done
fi

PLUGIN_DIR="${PLUGIN_ROOT:-${CLAUDE_PLUGIN_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}}"
ROLE_FILE="${PLUGIN_DIR}/roles/${ROLE}.md"

[ -r "$ROLE_FILE" ] || exit 0

if command -v jq >/dev/null 2>&1; then
  jq -n --arg event "$EVENT" --rawfile ctx "$ROLE_FILE" \
    '{hookSpecificOutput: {hookEventName: $event, additionalContext: $ctx}}'
else
  cat -- "$ROLE_FILE"
fi
