# agent-roles for Codex

Turns the top-level Codex session into an orchestrator that delegates to subagents, and turns every subagent into a focused worker that finishes in the foreground and reports findings.

- **The main session orchestrates.** It talks to you, decides, delegates and synthesizes. Code exploration, code changes, builds, tests and anything with large output go to subagents.
- **At most three subagents at once**, unless you ask for more, so you can follow what is happening.
- **You stay in the loop.** The orchestrator keeps working or hands the turn back while subagents run, and calls `wait_agent` only when its next step depends on a result.
- **Workers never delegate further and never background anything.** A worker ends its turn with findings, never with "I'll check back later".
- **Model and effort by subtask.** A `scout` role (cheaper model, medium effort) for search and retrieval, an `implementer` role (strong model, high effort) for real work.
- **Denials go to you.** When an approval, guardian or policy check blocks a subagent, the orchestrator reports it instead of routing around it.

Verified live against Codex CLI 0.162.1; installs and passes its hook tests on 0.172.0.

## How it works

Codex only spawns subagents when the user or the instructions explicitly ask for delegation. This plugin supplies that instruction.

- A `SessionStart` hook injects `roles/orchestrator.md` into the top-level session. Codex fires `SessionStart` only for top-level sessions.
- A `SubagentStart` hook injects `roles/task-worker.md` into every spawned subagent, or `roles/resident-worker.md` for the agent types you list as resident.
- `agents/scout.toml` and `agents/implementer.toml` are Codex agent roles. Codex loads roles only from `~/.codex/agents/` (or a trusted project's `.codex/agents/`), and plugins cannot ship them, so `scripts/install-roles.sh` copies them there and pins the models you choose.

The roles pair well with [noisy-tools](../noisy-tools/), whose `noisy_runner` role the orchestrator uses for builds, tests and linters.

## Install

Requirements: Codex CLI 0.162 or newer, `bash`, `jq`.

```bash
codex plugin marketplace add jakubsvobodacz/agent-plugins
codex plugin add agent-roles@jakubsvobodacz
```

Start Codex, run `/hooks`, review the two `agent-roles` hooks and trust them. Codex skips plugin hooks until you trust them, and asks again after an update changes them.

Install the subagent roles. Pick a cheaper model for `scout`; without `--model`, a role gets the `model` from your `~/.codex/config.toml`.

```bash
ROOT="$(ls -d "${CODEX_HOME:-$HOME/.codex}"/plugins/cache/jakubsvobodacz/agent-roles/*/ | tail -1)"
bash "$ROOT/scripts/install-roles.sh" --model scout=<cheaper-model> --model implementer=<strong-model>
```

`codex debug models` lists the models your account offers. Re-run the script to change models, or pass `--uninstall` to remove the roles.

## Configuration

- **Resident agent types.** Set `AGENT_ROLES_RESIDENT_AGENT_TYPES` (comma or space separated) to the agent types that should get the resident worker role instead of the task worker role.
- **Hard concurrency cap.** The three-agent limit is guidance. To enforce a cap, set it in `~/.codex/config.toml`:
  ```toml
  [agents]
  max_concurrent_threads_per_session = 3
  ```
- **Belt and braces.** If your model ignores hook-injected instructions, add one line to `~/.codex/AGENTS.md`: `Work as an orchestrator and delegate to subagents as the agent-roles orchestrator role describes.`

## Check that it works

```bash
codex exec --skip-git-repo-check \
  "Quote the first Markdown heading of the role instructions you received at session start. Nothing else."
```

Expect `# Orchestrator role`. Tests for the hook and the install script: `bash hooks/test-inject-role.sh`.

## What it isn't

Not enforcement: nothing blocks a tool call, so a command that breaks the rules still runs. For an enforced version of the "builds and tests go to a subagent" rule, use noisy-tools. The rules are calibrated, not neutral: the parallelism cap and the ban on backgrounding come from real use, and installing the plugin is an opt-in to working that way.

## Credits

A port of [agent-roles](https://github.com/fprochazka/claude-code-plugins/tree/master/plugins/agent-roles) from Filip Procházka's Claude Code plugins (MIT), adapted to Codex hooks, tools and agent roles.

## License

MIT. See [LICENSE](LICENSE).
