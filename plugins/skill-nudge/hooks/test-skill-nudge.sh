#!/usr/bin/env bash
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOOK="$HERE/skill-nudge.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
fail=0

check() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected '$2', got '$3'"; fail=1; fi
}

LONG="please refactor the payment retry logic in the billing service"

run() {
  local session="$1" prompt="$2" now="$3" transcript="${4:-}" agent="${5:-}"
  jq -nc --arg s "$session" --arg p "$prompt" --arg t "$transcript" --arg a "$agent" '
    {session_id: $s, turn_id: "t", hook_event_name: "UserPromptSubmit", prompt: $p,
     cwd: "/tmp", model: "m", permission_mode: "default",
     transcript_path: (if $t == "" then null else $t end)}
    + (if $a == "" then {} else {agent_id: "a1", agent_type: $a} end)' \
  | SKILL_NUDGE_STATE_DIR="$TMP/state" SKILL_NUDGE_NOW="$now" bash "$HOOK"
}

fired() {
  local out
  out=$(run "$@")
  if [ -z "$out" ]; then echo silent; return; fi
  printf '%s' "$out" | jq -r 'if .hookSpecificOutput.hookEventName == "UserPromptSubmit" and (.hookSpecificOutput.additionalContext | test("skill-nudge check")) then "fire" else "invalid" end' 2>/dev/null || echo invalid
}

check "first substantive prompt fires"            fire   "$(fired s1 "$LONG" 1000)"
check "second prompt is silent"                   silent "$(fired s1 "$LONG" 2000)"
check "third prompt is silent"                    silent "$(fired s1 "$LONG" 2000)"
check "fourth prompt is silent"                   silent "$(fired s1 "$LONG" 2000)"
check "fifth prompt is silent"                    silent "$(fired s1 "$LONG" 2000)"
check "sixth prompt, 5 apart and 1000 s later, fires" fire "$(fired s1 "$LONG" 2000)"

for _ in 1 2 3 4 5; do run s2 "$LONG" 1000 >/dev/null; done
check "five prompts apart but 300 s later stays silent" silent "$(fired s2 "$LONG" 1300)"
check "seven prompts apart but 500 s later stays silent" silent "$(fired s2 "$LONG" 1500)"
check "once 10 min have passed it fires"                 fire   "$(fired s2 "$LONG" 1600)"

for i in $(seq 1 40); do run s3 "$LONG" $((i * 1000)) >/dev/null; done
checks=$(jq -r '.checks' "$TMP/state/s3.json")
check "capped at 4 checks per session"            4      "$checks"

check "slash command is skipped"                  silent "$(fired s4 "/review this pull request for correctness please" 1000)"
check "dollar skill invocation is skipped"        silent "$(fired s4 "\$gh-fix-ci please fix the failing pipeline now" 1000)"
check "angle-bracket system text is skipped"      silent "$(fired s4 "<environment_context>something long enough here</environment_context>" 1000)"
check "short prompt is skipped"                   silent "$(fired s4 "yes do it" 1000)"
check "leading whitespace before slash is skipped" silent "$(fired s4 "   /plan the migration of the importer service" 1000)"
check "skipped prompts do not use up the first fire" fire "$(fired s4 "$LONG" 1000)"

check "subagent prompts are skipped"              silent "$(fired s5 "$LONG" 1000 "" scout)"
check "missing session id is skipped"             "" "$(jq -nc --arg p "$LONG" '{prompt: $p}' | SKILL_NUDGE_STATE_DIR="$TMP/state" bash "$HOOK")"
check "malformed payload is skipped"              "" "$(printf 'garbage' | SKILL_NUDGE_STATE_DIR="$TMP/state" bash "$HOOK")"

ROLLOUT="$TMP/rollout.jsonl"
{
  jq -nc '{timestamp: "2026-10-10T10:00:00Z", type: "session_meta", payload: {id: "s6"}}'
  jq -nc '{type: "response_item", payload: {type: "message", role: "user", content: [{type: "input_text", text: "💡 Skill tip: $user-typed — ignore me"}]}}'
  jq -nc '{type: "response_item", payload: {type: "message", role: "assistant", phase: "final_answer", content: [{type: "output_text", text: "Done.\n💡 Skill tip: $gh-fix-ci — reads the CI logs for you"}]}}'
  jq -nc '{type: "event_msg", payload: {type: "agent_message", message: "Also 💡 Skill tip: $prompt-build — better handoff prompts", phase: "final_answer"}}'
  jq -nc '{type: "response_item", payload: {type: "reasoning", summary: [{type: "summary_text", text: "💡 Skill tip: $hidden-reasoning — no"}]}}'
  jq -nc '{type: "response_item", payload: {type: "function_call_output", output: "💡 Skill tip: $tool-output — no"}}'
} > "$ROLLOUT"

ctx=$(run s6 "$LONG" 1000 "$ROLLOUT" | jq -r '.hookSpecificOutput.additionalContext')
listed=$(printf '%s' "$ctx" | sed -n 's/.*already-suggested list: \(.*\)\.$/\1/p')
check "dedup reads only assistant visible text"   "gh-fix-ci,prompt-build" "$listed"
check "tip format uses \$skill invocation"        "yes" "$(printf '%s' "$ctx" | grep -qF '💡 Skill tip: $<skill-name>' && echo yes || echo no)"

ctx=$(run s7 "$LONG" 1000 "$TMP/missing.jsonl" | jq -r '.hookSpecificOutput.additionalContext')
check "missing transcript means none suggested"   "none" "$(printf '%s' "$ctx" | sed -n 's/.*already-suggested list: \(.*\)\.$/\1/p')"

exit $fail
