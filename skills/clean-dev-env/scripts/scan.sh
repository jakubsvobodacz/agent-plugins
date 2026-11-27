#!/usr/bin/env bash
# Prints free space, swap, local snapshots and the size of known developer
# cache locations on macOS. Read-only: it deletes nothing.
set -u

MIN_KB=${MIN_KB:-51200}
TMP=${TMPDIR:-/tmp}
TMP=${TMP%/}
CODEX=${CODEX_HOME:-$HOME/.codex}
TAB=$(printf '\t')

kb() { du -sk "$@" 2>/dev/null | awk '{s += $1} END {print s + 0}'; }
human() { awk -v k="$1" 'BEGIN { if (k >= 1048576) printf "%.1f GB", k / 1048576; else printf "%d MB", k / 1024 }'; }
has() { command -v "$1" >/dev/null 2>&1; }
pick() { if has "$1"; then echo "$2"; else echo "rm -rf"; fi; }

entry() {
  local tier=$1 label=$2 cost=$3 cmd=$4 found="" k=0 p
  shift 4
  for p in "$@"; do
    [ -e "$p" ] || continue
    found="$found${found:+ | }$p"
    k=$((k + $(kb "$p")))
  done
  [ -n "$found" ] && [ "$k" -ge "$MIN_KB" ] || return 0
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$k" "$tier" "$(human "$k")" "$label" "$cost" "$cmd" "$found"
}

vol=/System/Volumes/Data
[ -d "$vol" ] || vol=/
read -r total avail <<<"$(df -k "$vol" | awk 'NR == 2 {print $2, $4}')"
echo "Free space: $(human "$avail") free of $(human "$total") on $vol"
echo "Swap: $(sysctl -n vm.swapusage 2>/dev/null)"
snaps=$(tmutil listlocalsnapshots / 2>/dev/null)
echo "Local snapshots: $(grep -c 'com.apple.os.update' <<<"$snaps") macOS update, $(grep -c 'com.apple.TimeMachine' <<<"$snaps") Time Machine"
echo

printf 'TIER\tSIZE\tWHAT\tCOST OF DELETING\tCLEAN WITH\tPATHS\n'
{
  entry safe "uv package cache" "re-download" "$(pick uv 'uv cache clean')" "$HOME/.cache/uv"
  entry safe "pip cache" "re-download" "$(pick pip3 'pip3 cache purge')" "$HOME/Library/Caches/pip"
  entry safe "Yarn cache" "re-download" "$(pick yarn 'yarn cache clean')" "$HOME/Library/Caches/Yarn" "$HOME/.yarn/berry/cache"
  entry safe "npm cache" "re-download" "$(pick npm 'npm cache clean --force')" "$HOME/.npm/_cacache"
  entry safe "npx cache" "re-download" "rm -rf" "$HOME/.npm/_npx"
  entry safe "pnpm store" "re-download" "$(pick pnpm 'pnpm store prune')" "$HOME/Library/pnpm/store"
  entry safe "Bun cache" "re-download" "$(pick bun 'bun pm cache rm')" "$HOME/.bun/install/cache"
  entry safe "Homebrew downloads" "re-download" "$(pick brew 'brew cleanup --prune=all')" "$HOME/Library/Caches/Homebrew"
  entry safe "Go build cache" "slower next build" "$(pick go 'go clean -cache')" "$HOME/Library/Caches/go-build"
  entry safe "Cargo download cache" "re-download" "rm -rf" "$HOME/.cargo/registry/cache"
  entry safe "Xcode DerivedData" "slower next build" "rm -rf" "$HOME/Library/Developer/Xcode/DerivedData"
  entry safe "iOS Simulator caches" "regenerated" "rm -rf" "$HOME/Library/Developer/CoreSimulator/Caches"
  entry safe "Puppeteer browsers" "re-download" "rm -rf" "$HOME/.cache/puppeteer"
  entry safe "Playwright browsers" "re-download" "rm -rf" "$HOME/Library/Caches/ms-playwright"
  entry safe "Cypress binaries" "re-download" "rm -rf" "$HOME/Library/Caches/Cypress"
  entry safe "Rust toolchain uv uses for builds" "re-download" "rm -rf" "$HOME/Library/Caches/puccinialin"
  entry safe "Claude Code CLI logs" "nothing" "rm -rf" "$HOME/Library/Caches/claude-cli-nodejs"
  entry safe "Codex plugin and app catalog cache" "re-download" "rm -rf" "$CODEX/cache"
  entry safe "App update leftovers" "nothing" "rm -rf" "$HOME"/Library/Caches/*.ShipIt "$HOME"/Library/Caches/*-updater "$TMP"/*.ShipIt.* "$TMP/DockerDesktopUpdates"
  entry ask "Maven repository" "every build downloads its dependencies again" "rm -rf" "$HOME/.m2/repository"
  entry ask "Gradle caches" "every build downloads its dependencies again" "rm -rf" "$HOME/.gradle/caches"
  entry ask "JetBrains IDE caches" "IDEs re-index every project" "rm -rf" "$HOME/Library/Caches/JetBrains"
  entry ask "Xcode device support files" "copied again when a device connects" "rm -rf" "$HOME/Library/Developer/Xcode/iOS DeviceSupport"
  entry ask "Docker Desktop data" "every Docker Desktop image, container and volume" "/Applications/Docker.app/Contents/MacOS/uninstall" "$HOME/Library/Containers/com.docker.docker"
  entry ask "Docker Desktop installer leftovers" "nothing" "rm -rf" "$HOME/Library/Application Support/com.docker.install"
  entry ask "Claude desktop Cowork VM image" "the app should download it again for the next Cowork task" "quit Claude, then rm -rf" "$HOME/Library/Application Support/Claude/vm_bundles"
  set --
  [ -e "$CODEX/packages/app-server-daemon/current" ] && for p in "$CODEX"/packages/app-server-daemon/releases/*; do
    [ "$p" -ef "$CODEX/packages/app-server-daemon/current" ] || set -- ${1+"$@"} "$p"
  done
  entry ask "Old Codex app-server releases" "Codex cannot switch back to them without a download" "rm -rf" ${1+"$@"}
  entry ask "Codex document and spreadsheet runtime" "document, slides, spreadsheet and PDF skills stop working until the ChatGPT app downloads it again" "quit ChatGPT and Codex, then rm -rf" "$HOME/.cache/codex-runtimes"
  entry ask "Trash" "the files in it" "empty the Trash in Finder" "$HOME/.Trash"
} | sort -t "$TAB" -k1,1nr | cut -f2-
