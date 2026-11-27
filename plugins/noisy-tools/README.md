# noisy-tools for Codex

Keeps build, test, lint and log-tail output out of your main Codex session. When the main session tries to run one of those commands, a hook denies it and tells the agent to hand it to a `noisy_runner` subagent. The subagent runs it, keeps the full log, and returns a short pass/fail summary with the relevant failure excerpt.

Net effect: instead of 2,000 lines of Maven output in your main context, you get "3 tests failed at X:42, Y:87, Z:12 because …, full logs at /tmp/…".

Verified live against Codex CLI 0.162.1; installs and passes its hook tests on 0.172.0.

## How it works

1. **A `PreToolUse` hook on the shell tool** (`hooks/enforce-subagent.sh`) parses each command with [`bash-classify`](https://github.com/fprochazka/bash-classify), walking pipes, chains, subshells and wrappers such as `timeout`, `env`, `nice` or `bash -c`, and matches every command against a regex whitelist of noisy tools. A match is denied with a message telling the agent to spawn `noisy_runner`.
2. **A `noisy_runner` agent role** (`agents/noisy_runner.toml`) runs the commands it is given, wraps them in `tee` to keep full logs under `/tmp`, reads the files the output points at, and reports a concise summary plus the log paths. It does not explore, fix or modify anything.

The hook acts in the main session only. Subagent tool calls carry an `agent_id` in the hook payload, and those pass through, so `noisy_runner` and any other subagent can run what they are given.

The whitelist covers Maven and Gradle lifecycle phases and static-analysis tasks (`checkstyleMain`, `spotbugsMain`, `jacocoTestReport`), npm, pnpm, yarn and Nx build/test/lint targets, `tsc`, `eslint`, `biome`, the Python tools (`pytest`, `tox`, `nox`, `ruff`, `mypy`, `pyright`, `pylint`, `flake8`, bare or behind `uv run` / `poetry run`), Rust and Go toolchains, `make`, `bazel`, `buck`, and `kubectl logs`. Introspection passes through: `mvn help:*`, `mvn dependency:tree`, `gradle tasks`, `dependencies`, `nx graph`, `kubectl get`. Print the full list with `bash hooks/enforce-subagent.sh --print-patterns`.

## Install

Requirements: Codex CLI 0.162 or newer, `bash`, `jq`, and `bash-classify`:

```bash
uv tool install bash-classify
```

Then add the marketplace and the plugin:

```bash
codex plugin marketplace add jakubsvobodacz/agent-plugins
codex plugin add noisy-tools@jakubsvobodacz
```

Start Codex, run `/hooks`, review the `noisy-tools` hook and trust it. Codex skips plugin hooks until you trust them, and asks again after an update changes them.

Install the `noisy_runner` role. Codex loads agent roles only from `~/.codex/agents/` (or a trusted project's `.codex/agents/`) and plugins cannot ship them, so a script copies it there. Pick a cheap, fast model; without `--model`, the role gets the `model` from your `~/.codex/config.toml`.

```bash
ROOT="$(ls -d "${CODEX_HOME:-$HOME/.codex}"/plugins/cache/jakubsvobodacz/noisy-tools/*/ | tail -1)"
bash "$ROOT/scripts/install-roles.sh" --model noisy_runner=<cheaper-model>
```

`codex debug models` lists the models your account offers. Without the role, the deny message tells the agent to spawn a default subagent with the same instructions.

If `bash-classify` is not on your `PATH`, the hook fails open: commands run, and the agent is told once per session to suggest installing it.

## Using the runner directly

`noisy_runner` is not limited to the whitelist. Ask for it whenever you want a command run and interpreted rather than transcribed into your context, for example: "spawn noisy_runner to run `./mvnw test -pl foo` and `./gradlew :bar:check` and tell me what broke". Several commands run sequentially.

## Differences from the Claude Code original

- Enforced in the main session only, instead of at every depth with a list of exempt agent types.
- Fails open with a one-time hint when `bash-classify` is missing, instead of blocking every shell call.
- Written in bash and `jq` (Oniguruma regexes), so each shell call pays about 0.15 s instead of a Python start-up.

## Tests

```bash
bash hooks/test-enforce-subagent.sh
```

The whitelist cases run against a stub classifier; the end-to-end cases run when `bash-classify` is installed.

## Credits

A port of [noisy-tools-in-subagent](https://github.com/fprochazka/claude-code-plugins/tree/master/plugins/noisy-tools-in-subagent) from Filip Procházka's Claude Code plugins (MIT), adapted to Codex hooks and agent roles. `bash-classify` is also his.

## License

MIT. See [LICENSE](LICENSE).
