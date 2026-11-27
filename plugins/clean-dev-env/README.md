# clean-dev-env

A skill for Claude Code and Codex that frees disk space on a Mac. It clears developer caches, leftover app-update downloads, and build folders in checkouts whose pull request is merged or closed.

It measures first and shows you a table. It deletes only what you confirm.

## What it looks at

- **Safe to delete**, because tools download or rebuild them on demand: uv, pip, npm, npx, Yarn, pnpm, Bun and Homebrew caches, the Go build cache, the Cargo download cache, the Codex plugin catalog cache, Xcode DerivedData, iOS Simulator caches, Puppeteer, Playwright and Cypress browsers, and Electron app-update leftovers (`*.ShipIt`).
- **Asks first**, because deleting costs you something: the Maven repository, Gradle caches, JetBrains IDE caches, Xcode device support files, Docker Desktop data, the Claude desktop Cowork VM image, old Codex app-server releases, the Codex document and spreadsheet runtime, and the Trash.
- **Build folders in finished checkouts**: `node_modules`, `.venv`, `target`, `dist`, `build` and `.next`. A folder counts only if git ignores it, and only if the branch's pull request (via `gh`) or merge request (via `glab`) is merged or closed, or the branch was deleted on the remote.

It also reports swap usage and macOS update snapshots, which explain space you cannot delete directly.

## What it never does

It never runs `sudo`, never forces a tool past a lock, and never deletes source code or a whole checkout. When files belong to root, it gives you the command to run yourself.

## Requirements

macOS. `gh` and `glab` are optional; without them, finished checkouts are detected from git alone.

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

Or copy `skills/clean-dev-env` into `~/.claude/skills/` or `~/.agents/skills/`.

## Use

Ask your agent to free up disk space, or invoke the skill directly: `/clean-dev-env` in Claude Code, `$clean-dev-env` in Codex. The two scripts in `skills/clean-dev-env/scripts/` also work on their own, and both are read-only:

```bash
skills/clean-dev-env/scripts/scan.sh
skills/clean-dev-env/scripts/checkouts.sh ~/code
```

## License

MIT
