#!/usr/bin/env bash
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOOK="$HERE/enforce-subagent.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
fail=0
pass_count=0

ok() { pass_count=$((pass_count + 1)); [ -z "${VERBOSE:-}" ] || echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }

STUB="$TMP/stub-classify"
cat > "$STUB" <<'EOF'
#!/usr/bin/env bash
cat >/dev/null
printf '%s' "${STUB_OUTPUT:-}"
EOF
chmod +x "$STUB"

payload() {
  jq -nc --arg cmd "$1" --arg agent "${2:-}" '
    {session_id: "s-test", turn_id: "t1", tool_name: "Bash", tool_use_id: "c1",
     tool_input: {command: $cmd}, cwd: "/tmp", hook_event_name: "PreToolUse",
     model: "m", permission_mode: "default", transcript_path: null}
    + (if $agent == "" then {} else {agent_id: "a1", agent_type: $agent} end)'
}

decision() {
  local out
  out=$(cat | PLUGIN_DATA="$TMP/data" bash "$HOOK" "$@" 2>/dev/null)
  if [ -z "$out" ]; then echo pass; return; fi
  printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecision // "context"' 2>/dev/null || echo invalid
}

argv_decision() {
  local stub_json
  stub_json=$(printf '%s\0' "$@" | jq -Rsc 'split("\u0000") | .[:-1] | {commands: [{argv: ., inner_commands: []}]}')
  payload "$*" | STUB_OUTPUT="$stub_json" NOISY_TOOLS_BASH_CLASSIFY="$STUB" decision
}

expect_argv() {
  local want="$1"; shift
  local got
  got=$(argv_decision "$@")
  if [ "$got" = "$want" ]; then ok "argv $want: $*"; else bad "argv expected $want, got $got: $*"; fi
}

expect_argv deny pytest
expect_argv deny pytest tests/
expect_argv deny yarn nx test
expect_argv deny nx test
expect_argv deny npx nx test
expect_argv deny nx run-many --target=test
expect_argv deny nx affected:test
expect_argv deny mvn clean install
expect_argv deny ./gradlew :app:compileJava
expect_argv deny ./gradlew compileTestJava
expect_argv deny ./gradlew :coverage:testCodeCoverageReport
expect_argv deny ./gradlew publishToMavenLocal
expect_argv deny ./gradlew :order-scoring-harness:installDist
expect_argv deny ./gradlew :app:checkstyleMain :app:checkstyleTest
expect_argv deny ./gradlew spotbugsMain
expect_argv deny ./mvnw checkstyle:check@scrutinize-checkstyle
expect_argv deny /home/x/repo/gradlew :app:test
expect_argv deny /home/x/repo/mvnw clean install
expect_argv deny yarn tscheck
expect_argv deny yarn nx tscheck om-template-api
expect_argv deny npx prettier --check src/
expect_argv deny kubectl logs my-pod-abc12
expect_argv deny cargo test
expect_argv deny go build ./...
expect_argv deny make
expect_argv deny uv run pytest
expect_argv deny poetry run mypy src
expect_argv deny ruff check .
expect_argv deny tsc --noEmit
expect_argv deny eslint src
expect_argv deny biome ci
expect_argv deny bazel test //...

expect_argv pass echo yarn test
expect_argv pass nx list
expect_argv pass nx graph
expect_argv pass nx show projects
expect_argv pass ./gradlew help --console=plain --warning-mode all
expect_argv pass ./gradlew :testing-typed-ids-hibernate-73:dependencies
expect_argv pass ./gradlew tasks --all
expect_argv pass ./gradlew projects -q
expect_argv pass ./gradlew -q :app:dependencyInsight --configuration runtimeClasspath
expect_argv pass ./mvnw -q dependency:tree --projects modules/app
expect_argv pass mvn help:effective-pom
expect_argv pass kubectl get pods
expect_argv pass git status
expect_argv pass cat package.json
expect_argv pass timeout 300 yarn nx test
expect_argv pass rtk yarn test
expect_argv pass ruff --version

nested='{"commands":[{"argv":["rtk","timeout","300","yarn","test"],"inner_commands":[{"argv":["timeout","300","yarn","test"],"inner_commands":[{"argv":["yarn","test"],"inner_commands":[]}]}]}]}'
got=$(payload "rtk timeout 300 yarn test" | STUB_OUTPUT="$nested" NOISY_TOOLS_BASH_CLASSIFY="$STUB" decision)
[ "$got" = deny ] && ok "stacked wrappers reach the inner command" || bad "stacked wrappers: got $got"

got=$(payload "pytest" | STUB_OUTPUT="" NOISY_TOOLS_BASH_CLASSIFY="$STUB" decision)
[ "$got" = deny ] && ok "empty classifier output falls back to the raw command" || bad "raw fallback (empty): got $got"

got=$(payload "pytest -q" | STUB_OUTPUT="not json" NOISY_TOOLS_BASH_CLASSIFY="$STUB" decision)
[ "$got" = deny ] && ok "invalid classifier output falls back to the raw command" || bad "raw fallback (invalid): got $got"

got=$(payload "git status" | STUB_OUTPUT='{"commands":[]}' NOISY_TOOLS_BASH_CLASSIFY="$STUB" decision)
[ "$got" = pass ] && ok "no parsed commands and a quiet raw command passes" || bad "empty commands quiet: got $got"

got=$(payload "pytest" "noisy_runner" | STUB_OUTPUT='{"commands":[{"argv":["pytest"]}]}' NOISY_TOOLS_BASH_CLASSIFY="$STUB" decision)
[ "$got" = pass ] && ok "noisy_runner subagent may run noisy commands" || bad "noisy_runner subagent: got $got"

got=$(payload "pytest" "scout" | STUB_OUTPUT='{"commands":[{"argv":["pytest"]}]}' NOISY_TOOLS_BASH_CLASSIFY="$STUB" decision)
[ "$got" = pass ] && ok "any subagent may run noisy commands (main session only)" || bad "other subagent: got $got"

got=$(jq -nc '{tool_name: "apply_patch", tool_input: {command: "pytest"}}' | NOISY_TOOLS_BASH_CLASSIFY="$STUB" decision)
[ "$got" = pass ] && ok "non-shell tools pass" || bad "non-shell tool: got $got"

got=$(printf 'not json' | NOISY_TOOLS_BASH_CLASSIFY="$STUB" decision)
[ "$got" = pass ] && ok "malformed payload passes" || bad "malformed payload: got $got"

got=$(payload "   " | NOISY_TOOLS_BASH_CLASSIFY="$STUB" decision)
[ "$got" = pass ] && ok "blank command passes" || bad "blank command: got $got"

first=$(payload "pytest" | NOISY_TOOLS_BASH_CLASSIFY="$TMP/does-not-exist" decision)
second=$(payload "pytest" | NOISY_TOOLS_BASH_CLASSIFY="$TMP/does-not-exist" decision)
[ "$first $second" = "context pass" ] && ok "missing bash-classify fails open, tells the agent once per session" || bad "missing classifier: got '$first $second'"

reason=$(payload "pytest" | STUB_OUTPUT='{"commands":[{"argv":["pytest"]}]}' NOISY_TOOLS_BASH_CLASSIFY="$STUB" PLUGIN_DATA="$TMP/data" bash "$HOOK" | jq -r '.hookSpecificOutput.permissionDecisionReason')
case "$reason" in
  *noisy_runner*spawn*|*spawn_agent*noisy_runner*) ok "deny reason names spawn_agent and noisy_runner" ;;
  *) bad "deny reason: $reason" ;;
esac
keys=$(payload "pytest" | STUB_OUTPUT='{"commands":[{"argv":["pytest"]}]}' NOISY_TOOLS_BASH_CLASSIFY="$STUB" PLUGIN_DATA="$TMP/data" bash "$HOOK" | jq -c 'keys')
[ "$keys" = '["hookSpecificOutput"]' ] && ok "deny output has no fields Codex rejects on PreToolUse" || bad "deny output keys: $keys"

if command -v bash-classify >/dev/null 2>&1; then
  e2e() {
    local want="$1" cmd="$2" got
    got=$(payload "$cmd" | decision)
    if [ "$got" = "$want" ]; then ok "e2e $want: $cmd"; else bad "e2e expected $want, got $got: $cmd"; fi
  }
  e2e deny 'cd app && timeout 300 yarn nx test foo --testPathPattern=bar 2>&1 | tail -25'
  e2e deny 'rtk yarn nx test'
  e2e deny 'env FOO=1 pytest'
  e2e deny 'nice -n 10 cargo test'
  e2e deny 'rtk timeout 300 yarn test'
  e2e deny 'env FOO=1 bash -c "yarn test"'
  e2e deny 'nx test'
  e2e deny 'npx nx test'
  e2e deny 'yarn nx test'
  e2e deny 'mvn clean install'
  e2e deny './gradlew :app:compileJava -q'
  e2e deny './gradlew :app:checkstyleMain :app:checkstyleTest -Pscrutinize'
  e2e deny 'yarn tscheck 2>&1'
  e2e deny 'kubectl logs my-pod --context foo | tail -50'
  e2e deny 'uv run pytest -x tests/'
  e2e pass 'echo yarn test'
  e2e pass 'nx list'
  e2e pass 'nx graph'
  e2e pass './gradlew help --console=plain --warning-mode all'
  e2e pass './gradlew :testing-typed-ids-hibernate-73:dependencies -q'
  e2e pass 'kubectl get pods'
  e2e pass 'git status'
  e2e pass 'cat package.json'
  got=$(payload "pytest" "default" | decision)
  [ "$got" = pass ] && ok "e2e subagent passes" || bad "e2e subagent: got $got"
else
  echo "skip end-to-end cases: bash-classify not on PATH (uv tool install bash-classify)"
fi

echo "$pass_count passed"
[ $fail -eq 0 ] && echo "all ok"
exit $fail
