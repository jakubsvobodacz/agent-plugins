---
name: clean-dev-env
description: Frees disk space on a Mac by clearing developer caches (uv, npm, Yarn, pnpm, Homebrew, Go, Xcode and more), leftover app-update downloads, and build folders such as node_modules in checkouts whose pull request is merged or closed. Use when macOS warns that the disk is almost full, or when the user asks to free up disk space, clean up the dev environment, clear caches, or find out what is filling the disk.
---

# Clean dev env

Free disk space on macOS without deleting anything that cannot be downloaded or rebuilt again.

## Rules

- Measure first. Delete only after the user confirms. One confirmation covers the whole `safe` tier; each `ask` item needs its own yes.
- Delete only what the two scripts below report. Never delete source code, a whole checkout, or anything outside those reports.
- Never run `sudo`. When files belong to root, give the user the command to run in their own terminal.
- Never pass `--force` to a tool that is waiting for a lock. Report which processes hold the lock and let the user decide.
- Every number says what it counts. Measure free space with `df` before and after.

## 1. Measure

Run `scripts/scan.sh` from this skill's folder (the folder that holds this file). It prints free space, swap usage, local snapshots, and every known cache location over 50 MB with its size, tier, cost of deleting, and clean command. It deletes nothing.

Ask the user which folders hold their code checkouts, unless they already said, then run `scripts/checkouts.sh <folder>...`. It lists build folders that git ignores (`node_modules`, `.venv`, `target`, `dist`, `build`, `.next`) with the checkout's branch and state:

- `merged` or `closed`: the pull request (via `gh`) or merge request (via `glab`) for the branch is finished.
- `branch-gone`: no review found, but the branch was deleted on the remote. This relies on the last `git fetch --prune`.
- `open`, `default-branch`, `detached`, `unknown`: not finished. Keep these.

The `gh` and `glab` lookups need network access. If your sandbox blocks the network (Codex does by default), ask to run `checkouts.sh` outside the sandbox; otherwise every state falls back to git alone.

If `docker info` succeeds, also run `docker system df` and note the reclaimable space.

## 2. Report

Lead with the current free space. Then show one table sorted by size: what it is, size, tier, and what deleting it costs. Add these explanations when they apply:

- Swap is RAM that macOS wrote to disk. A reboot frees it, but it grows back as memory fills.
- `com.apple.os.update` snapshots belong to a pending macOS update and go away once it installs. Do not try to delete them. Install the update only after freeing space, because it needs room to unpack.
- Finished checkouts: offer to delete their build folders. List the folder paths so the user sees exactly what goes.

## 3. Delete

After the confirmation, run the clean command from the scan for each confirmed item. If your sandbox only allows writes inside the project (the Codex default), request approval for each delete instead of working around the sandbox. Prefer the tool's own command, such as `uv cache clean`, over `rm -rf`, so the tool's index stays consistent. Delete finished-checkout build folders with `rm -rf <path>`.

When a step fails:

- A lock is held (common with uv): run `pgrep -fl <tool>` to see who holds it. Long-running MCP servers started with `uvx` are a frequent cause. Explain that forcing could break those processes, and ask.
- Permission denied: run `find <path> ! -user "$(id -un)" | head` to confirm root-owned files. Give the user `sudo chown -R "$(id -u)":"$(id -g)" <path>` followed by the delete command, to run in their own terminal.

## 4. Finish

Measure with `df` again. Report the gain, what failed and why, and the `ask` items still open. If swap or update snapshots are large, suggest a reboot or installing the pending macOS update.
