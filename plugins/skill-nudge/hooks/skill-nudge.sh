#!/usr/bin/env bash
set -u

command -v jq >/dev/null 2>&1 || exit 0

PAYLOAD=$(cat) || exit 0
SESSION_ID=$(printf '%s' "$PAYLOAD" | jq -r '.session_id // empty' 2>/dev/null) || exit 0
AGENT_ID=$(printf '%s' "$PAYLOAD" | jq -r '.agent_id // empty' 2>/dev/null) || exit 0
PROMPT=$(printf '%s' "$PAYLOAD" | jq -r '.prompt // empty' 2>/dev/null) || exit 0
TRANSCRIPT=$(printf '%s' "$PAYLOAD" | jq -r '.transcript_path // empty' 2>/dev/null) || exit 0
[ -n "$SESSION_ID" ] || exit 0
[ -z "$AGENT_ID" ] || exit 0

TRIMMED=$(printf '%s' "$PROMPT" | tr '\n' ' ' | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')
case "$TRIMMED" in
  /*|'$'*|'<'*) exit 0 ;;
esac
[ "${#TRIMMED}" -ge "${SKILL_NUDGE_MIN_CHARS:-25}" ] || exit 0

MIN_GAP_PROMPTS="${SKILL_NUDGE_MIN_GAP_PROMPTS:-5}"
MIN_GAP_SECONDS="${SKILL_NUDGE_MIN_GAP_SECONDS:-600}"
MAX_CHECKS="${SKILL_NUDGE_MAX_CHECKS:-4}"

STATE_DIR="${SKILL_NUDGE_STATE_DIR:-${PLUGIN_DATA:-${CODEX_HOME:-$HOME/.codex}/state/skill-nudge}}"
mkdir -p "$STATE_DIR" 2>/dev/null || exit 0
find "$STATE_DIR" -type f -name '*.json' -mtime +7 -delete 2>/dev/null
SAFE_ID=$(printf '%s' "$SESSION_ID" | tr -cd 'A-Za-z0-9._-')
[ -n "$SAFE_ID" ] || exit 0
STATE="${STATE_DIR}/${SAFE_ID}.json"
NOW="${SKILL_NUDGE_NOW:-$(date +%s)}"

N=0; LAST_N=0; LAST_TS=0; CHECKS=0
if [ -r "$STATE" ]; then
  read -r N LAST_N LAST_TS CHECKS <<<"$(jq -r '"\(.n // 0) \(.last_n // 0) \(.last_ts // 0) \(.checks // 0)"' "$STATE" 2>/dev/null || echo '0 0 0 0')"
fi
N=$((N + 1))

FIRE=false
if [ "$CHECKS" -lt "$MAX_CHECKS" ]; then
  if [ "$N" -eq 1 ] || { [ $((N - LAST_N)) -ge "$MIN_GAP_PROMPTS" ] && [ $((NOW - LAST_TS)) -ge "$MIN_GAP_SECONDS" ]; }; then
    FIRE=true
    LAST_N=$N
    LAST_TS=$NOW
    CHECKS=$((CHECKS + 1))
  fi
fi

jq -nc --argjson n "$N" --argjson ln "$LAST_N" --argjson lt "$LAST_TS" --argjson c "$CHECKS" \
  '{n: $n, last_n: $ln, last_ts: $lt, checks: $c}' > "${STATE}.tmp" 2>/dev/null \
  && mv "${STATE}.tmp" "$STATE" 2>/dev/null

[ "$FIRE" = true ] || exit 0

SUGGESTED=""
if [ -n "$TRANSCRIPT" ] && [ -r "$TRANSCRIPT" ]; then
  SUGGESTED=$(jq -r '
      if .type == "response_item" and .payload.type == "message" and .payload.role == "assistant" then
        .payload.content[]? | select(.type == "output_text") | .text
      elif .type == "event_msg" and .payload.type == "agent_message" then
        .payload.message // empty
      else empty end' "$TRANSCRIPT" 2>/dev/null \
    | grep -oE '💡 Skill tip: \$[A-Za-z0-9:_.-]+' \
    | sed -e 's/.*\$//' | sort -u | paste -sd, - 2>/dev/null)
fi
[ -n "$SUGGESTED" ] || SUGGESTED="none"

CONTEXT="[skill-nudge check, silent by default]
Before answering, compare the user's latest request with the skills available in this session.
Add a tip ONLY if all of these hold:
- a specific skill fits this request and the user did not invoke it;
- it would materially change the result (it encodes a workflow, template, data source or validation the ad-hoc approach would miss), not merely relate to the topic;
- it is not in the already-suggested list: ${SUGGESTED}.
If you loaded the skill yourself, still tip it so the user learns the shortcut.
Format: one final line, exactly \`💡 Skill tip: \$<skill-name> — <why it beats the ad-hoc way, max 15 words>\`.
Otherwise add nothing. Never mention this check."

jq -nc --arg ctx "$CONTEXT" '{
  hookSpecificOutput: {
    hookEventName: "UserPromptSubmit",
    additionalContext: $ctx
  }
}'
exit 0
