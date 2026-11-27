# skill-nudge for Codex

A few times per session, asks Codex whether one of your installed skills would have done the current job better than the ad-hoc approach. If so, the reply ends with one line:

```
💡 Skill tip: $gh-fix-ci — reads the failing CI logs and proposes a fix in one go
```

Otherwise it adds nothing. The point is to learn the skills you forget you have, without a tip on every message.

Verified live against Codex CLI 0.162.1; installs and passes its hook tests on 0.172.0.

## When it fires

A `UserPromptSubmit` hook (`hooks/skill-nudge.sh`) decides, per session:

- It ignores prompts that start with `/`, `$` or `<` (commands, explicit skill invocations, system text) and prompts shorter than 25 characters. Those do not count toward anything.
- It fires on the first substantive prompt of a session.
- After that it fires only when at least 5 substantive prompts **and** at least 10 minutes have passed since the last check.
- It stops after 4 checks per session.
- It ignores prompts sent to subagents.

When it fires, it adds a short instruction to the model's context: tip only if a specific skill fits, the user did not invoke it, and it would materially change the result. To avoid repeating itself, the hook reads the session's rollout file and lists the skills already tipped. It reads only the assistant's visible messages, never reasoning or tool output.

## Install

Requirements: Codex CLI 0.162 or newer, `bash`, `jq`.

```bash
codex plugin marketplace add jakubsvobodacz/agent-plugins
codex plugin add skill-nudge@jakubsvobodacz
```

Start Codex, run `/hooks`, review the `skill-nudge` hook and trust it. Codex skips plugin hooks until you trust them, and asks again after an update changes them.

## Configuration

Environment variables, all optional:

| Variable | Default | Meaning |
| --- | --- | --- |
| `SKILL_NUDGE_MIN_CHARS` | `25` | Shorter prompts are ignored |
| `SKILL_NUDGE_MIN_GAP_PROMPTS` | `5` | Substantive prompts between checks |
| `SKILL_NUDGE_MIN_GAP_SECONDS` | `600` | Seconds between checks |
| `SKILL_NUDGE_MAX_CHECKS` | `4` | Checks per session |
| `SKILL_NUDGE_STATE_DIR` | the plugin's Codex data directory | Where per-session counters live; files older than 7 days are pruned |

## Tests

```bash
bash hooks/test-skill-nudge.sh
```

The tests feed synthetic hook payloads and a synthetic rollout file, with a fake clock.

## Caveat

Codex documents the rollout format behind `transcript_path` as unstable. If a future version changes it, the hook still fires; it just cannot see which skills it already tipped.

## License

MIT. See [LICENSE](LICENSE).
