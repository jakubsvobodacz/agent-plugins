#!/usr/bin/env bash
set -uo pipefail

CLASSIFIER="${NOISY_TOOLS_BASH_CLASSIFY:-bash-classify}"

PHASES='\b(clean|compile\w*|package|install|installDist|deploy|site|build|assemble|jar|war|shadowJar|bootJar|publishToMavenLocal|test|testClasses|testCodeCoverageReport|verify|check|integrationTest|functionalTest|e2e|javadoc|dokka)\b'
ANALYSIS='\b(checkstyle|spotbugs|pmd|detekt|ktlint|jacoco|sonarqube)\w*\b'
WRAPPER_PATH='(?:\S*/)?'
NODE='\b(build|test|lint|check|typecheck|tsc|tscheck|tsCheck|e2e|unit|integration|coverage|prettier|vitest|jest|karma|cypress|playwright)\b'
NX='(?:\b(?:build|test|lint|e2e|serve|run|run-many|affected|migrate)(?::\w+)?\b|--target[=\s]+(?:build|test|lint|e2e|serve)\b)'
PY_RUNNER='^(?:(?:uv|poetry)\s+run\s+)?'

PATTERNS="^mvn\\s+.*(?:${PHASES}|${ANALYSIS})
^${WRAPPER_PATH}mvnw\\s+.*(?:${PHASES}|${ANALYSIS})
^gradle\\s+.*(?:${PHASES}|${ANALYSIS})
^${WRAPPER_PATH}gradlew\\s+.*(?:${PHASES}|${ANALYSIS})
^(?:npm|pnpm|yarn|npx)\\s+.*${NODE}
^npx\\s+nx\\s+.*${NX}
^nx\\s+.*${NX}
^tsc(?:\\s|\$)
^eslint(?:\\s|\$)
^biome\\s+(?:check|lint|ci)\\b
${PY_RUNNER}pytest(?:\\s|\$)
${PY_RUNNER}tox(?:\\s|\$)
${PY_RUNNER}nox(?:\\s|\$)
${PY_RUNNER}ruff\\s+(?:check|format)\\b
${PY_RUNNER}mypy(?:\\s|\$)
${PY_RUNNER}pyright(?:\\s|\$)
${PY_RUNNER}pylint(?:\\s|\$)
${PY_RUNNER}flake8(?:\\s|\$)
^cargo\\s+(?:build|test|check|clippy|bench|doc)\\b
^go\\s+(?:build|test|vet|generate)\\b
^golangci-lint(?:\\s|\$)
^kubectl\\s+logs\\b
^make(?:\\s|\$)
^bazel\\s+(?:build|test)\\b
^buck2?\\s+(?:build|test)\\b"

if [ "${1:-}" = "--print-patterns" ]; then
  printf '%s\n' "$PATTERNS"
  exit 0
fi

command -v jq >/dev/null 2>&1 || exit 0

PAYLOAD=$(cat) || exit 0
TOOL_NAME=$(printf '%s' "$PAYLOAD" | jq -r '.tool_name // ""' 2>/dev/null) || exit 0
[ "$TOOL_NAME" = "Bash" ] || exit 0
AGENT_ID=$(printf '%s' "$PAYLOAD" | jq -r '.agent_id // ""' 2>/dev/null) || exit 0
[ -z "$AGENT_ID" ] || exit 0
SESSION_ID=$(printf '%s' "$PAYLOAD" | jq -r '.session_id // ""' 2>/dev/null)
COMMAND=$(printf '%s' "$PAYLOAD" | jq -r '.tool_input.command // "" | if type == "array" then join(" ") else tostring end' 2>/dev/null) || exit 0
TRIMMED=$(printf '%s' "$COMMAND" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')
[ -n "$TRIMMED" ] || exit 0

missing_classifier() {
  local state_dir marker
  state_dir="${PLUGIN_DATA:-${TMPDIR:-/tmp}/noisy-tools}"
  marker="$state_dir/bash-classify-missing.$(printf '%s' "${SESSION_ID:-nosession}" | tr -cd 'A-Za-z0-9._-')"
  [ -e "$marker" ] && exit 0
  mkdir -p "$state_dir" 2>/dev/null && : > "$marker" 2>/dev/null
  jq -nc '{hookSpecificOutput: {hookEventName: "PreToolUse", additionalContext:
    "The noisy-tools plugin needs `bash-classify` to spot noisy build, test and lint commands, and it is not on PATH, so the check is off for this session. Tell the user once and suggest: uv tool install bash-classify"}}'
  exit 0
}

command -v "$CLASSIFIER" >/dev/null 2>&1 || missing_classifier

CLASSIFIED=$(printf '%s' "$COMMAND" | "$CLASSIFIER" 2>/dev/null) || CLASSIFIED=""

RAW_MATCH_PROGRAM='$raw as $line
  | if any($patterns | split("\n")[] | select(length > 0); . as $p | $line | test($p)) then $raw else empty end'
PARSED_MATCH_PROGRAM='
  def noisy: . as $line | any($patterns | split("\n")[] | select(length > 0); . as $p | $line | test($p));
  ([.commands[]? | recurse(.inner_commands[]?) | .argv? | select(type == "array") | map(tostring) | join(" ")]) as $argvs
  | if ($argvs | length) == 0 then [$raw] else $argvs end
  | map(select(noisy)) | first // empty'

if [ -n "$CLASSIFIED" ] \
  && MATCH=$(printf '%s' "$CLASSIFIED" | jq -r --arg patterns "$PATTERNS" --arg raw "$TRIMMED" "$PARSED_MATCH_PROGRAM" 2>/dev/null); then
  :
else
  MATCH=$(jq -rn --arg patterns "$PATTERNS" --arg raw "$TRIMMED" "$RAW_MATCH_PROGRAM" 2>/dev/null)
fi

[ -n "$MATCH" ] || exit 0

REASON="Noisy command (matched \`${MATCH}\`): the main session does not run builds, tests, linters or log tails itself, because their output floods the context. Delegate it: call spawn_agent with agent_type \"noisy_runner\" and the command(s) verbatim as the message, then use its short pass/fail summary. If the noisy_runner role is not available, spawn a default agent with the message: \"Run exactly these commands, capture the full output with tee to a log under /tmp, and reply with one pass/fail line per command plus the relevant failure excerpt and the log paths: <commands>\". Do not retry the command here and do not rewrite it to get past this check."

jq -nc --arg reason "$REASON" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $reason}}'
exit 0
