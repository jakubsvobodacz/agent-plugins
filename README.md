# agent-plugins

Plugins for Claude Code and Codex. This one repo is the marketplace for both tools: Claude Code reads `.claude-plugin/marketplace.json`, Codex reads `.agents/plugins/marketplace.json`, and every plugin lives in its own folder under `plugins/`.

## Plugins

| Plugin | What it does | Claude Code | Codex |
|---|---|---|---|
| [clean-dev-env](plugins/clean-dev-env/) | Frees disk space on a Mac: developer caches, leftover app-update downloads, and build folders in checkouts whose pull request is merged or closed | Yes | Yes |
| [agent-roles](plugins/agent-roles/) | Makes the top-level session an orchestrator that delegates to subagents, and gives every subagent a focused worker role | Use the [original](https://github.com/fprochazka/claude-code-plugins/tree/master/plugins/agent-roles) | Yes |
| [noisy-tools](plugins/noisy-tools/) | Sends builds, tests and linters to a subagent so their output stays out of the main session | Use the [original](https://github.com/fprochazka/claude-code-plugins/tree/master/plugins/noisy-tools-in-subagent) | Yes |
| [skill-nudge](plugins/skill-nudge/) | A few times per session, suggests an installed skill you forgot to use | No | Yes |
| [agent-setup-backup](plugins/agent-setup-backup/) | Backs up and restores Claude Code and Codex config in a private git repo, with secrets replaced by placeholders and a scan that blocks any commit still holding one | Yes | Yes |

## Install

Claude Code:

```bash
claude plugin marketplace add jakubsvobodacz/agent-plugins
claude plugin install clean-dev-env@jakubsvobodacz
```

Codex:

```bash
codex plugin marketplace add jakubsvobodacz/agent-plugins
codex plugin add clean-dev-env@jakubsvobodacz
```

Replace `clean-dev-env` with any plugin name from the table. Some plugins need a setup step after install, such as trusting their hooks or installing subagent roles; each plugin's README says what.

## Credits

`agent-roles` and `noisy-tools` are Codex ports of plugins from [Filip Procházka](https://github.com/fprochazka)'s [claude-code-plugins](https://github.com/fprochazka/claude-code-plugins), released under the MIT license. `noisy-tools` also depends on his [bash-classify](https://github.com/fprochazka/bash-classify). Both ported plugins keep his copyright notice in their own `LICENSE`.

## License

MIT. See [LICENSE](LICENSE), and the `LICENSE` file in each plugin folder.
