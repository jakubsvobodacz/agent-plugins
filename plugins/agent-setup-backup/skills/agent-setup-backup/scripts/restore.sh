#!/usr/bin/env bash
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/paths.sh"

usage() {
  cat <<'EOF'
Usage: restore.sh [--repo DIR] [--apply [--only claude|codex] [--force-sanitized]] [PATH...]

Without --apply, lists every mapped entry as same, differs, missing locally or
missing in backup, and changes nothing.

  --apply            copy the backup over the live files. Every live file or folder it
                     replaces is first copied to ~/.agent-setup-restore-backups/<timestamp>/.
                     Folders are merged: files that exist only locally stay.
  --only AREA        claude or codex
  --force-sanitized  also overwrite existing live files that the backup holds sanitized
                     (they contain PLACEHOLDER instead of your secrets)
  PATH               limit to these entries, given as the live path (~/.claude/agents)
                     or the repo path (.claude/agents) shown in the listing
EOF
}

repo_flag="" apply=0 only="" force_sanitized=0 picks=()
while [ $# -gt 0 ]; do
  case $1 in
    --repo) repo_flag=${2:?--repo needs a directory}; shift 2 ;;
    --apply) apply=1; shift ;;
    --only) only=${2:-}; shift 2 || { usage >&2; exit 2; } ;;
    --force-sanitized) force_sanitized=1; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
    *) picks+=("$1"); shift ;;
  esac
done
case $only in ""|claude|codex) ;; *) echo "--only takes claude or codex" >&2; exit 2 ;; esac

resolve_repo "$repo_flag"
backup_root="$HOME/.agent-setup-restore-backups/$(date +%Y%m%d-%H%M%S)"

home_rel() {
  case $1 in
    "$HOME"/*) printf '%s\n' "${1#"$HOME"/}" ;;
    *) printf '%s\n' "${1#/}" ;;
  esac
}

show() {
  case $1 in
    "$HOME"/*) printf '~/%s\n' "${1#"$HOME"/}" ;;
    *) printf '%s\n' "$1" ;;
  esac
}

selected() {
  local src=$1 dest=$2 area p
  case $dest in codex/*) area=codex ;; extra/*) area=extra ;; *) area=claude ;; esac
  if [ -n "$only" ] && [ "$only" != "$area" ]; then return 1; fi
  if [ ${#picks[@]} -eq 0 ]; then return 0; fi
  for p in "${picks[@]}"; do
    p=${p%/}
    p=${p#"$HOME"/}
    p=${p#\~/}
    if [ "$p" = "$dest" ] || [ "$p" = "$(home_rel "$src")" ]; then return 0; fi
  done
  return 1
}

entry_status() {
  local kind=$1 src=$2 dest=$3 extra=$4
  if [ ! -e "$REPO/$dest" ]; then echo "missing in backup"
  elif [ ! -e "$src" ]; then echo "missing locally"
  elif [ -d "$REPO/$dest" ]; then
    set_excludes "$extra"
    if [ -z "$(rsync -rlcn --itemize-changes "${EXCL[@]}" "$REPO/$dest/" "$src/")" ]; then echo same; else echo differs; fi
  elif cmp -s "$REPO/$dest" "$src"; then echo same
  else echo differs
  fi
}

restored=() backed_up=0
while IFS='|' read -r kind src dest extra; do
  selected "$src" "$dest" || continue
  if [ ! -e "$src" ] && [ ! -e "$REPO/$dest" ]; then continue; fi
  status=$(entry_status "$kind" "$src" "$dest" "$extra")
  sanitized=0
  case $kind in json|toml) sanitized=1 ;; esac
  if [ "$apply" = 0 ]; then
    note=""
    if [ "$sanitized" = 1 ]; then note=" (sanitized in backup)"; fi
    printf '%-18s %-50s %s%s\n' "$status" "$(show "$src")" "$dest" "$note"
    continue
  fi
  case $status in differs|"missing locally") ;; *) continue ;; esac
  if [ "$sanitized" = 1 ] && [ -e "$src" ] && [ "$force_sanitized" = 0 ]; then
    echo "skipped   $(show "$src"): the backup copy contains PLACEHOLDER secrets, merge by hand from $REPO/$dest"
    continue
  fi
  if [ -e "$src" ]; then
    saved="$backup_root/$(home_rel "$src")"
    mkdir -p "$(dirname "$saved")"
    if [ -d "$src" ]; then rsync -a "$src/" "$saved/"; else cp -p "$src" "$saved"; fi
    backed_up=1
  fi
  if [ -d "$REPO/$dest" ]; then
    set_excludes "$extra"
    mkdir -p "$src"
    rsync -a "${EXCL[@]}" "$REPO/$dest/" "$src/"
  else
    mkdir -p "$(dirname "$src")"
    cp -p "$REPO/$dest" "$src"
  fi
  echo "restored  $(show "$src")"
  restored+=("$src")
done < <(mapping_entries "$REPO")

if [ "$apply" = 0 ]; then
  echo
  echo "Dry run: nothing changed. Run again with --apply to restore."
  exit 0
fi

if [ "$backed_up" = 1 ]; then echo "The live files that were replaced are saved in $(show "$backup_root")"; fi
if [ ${#restored[@]} -eq 0 ]; then
  echo "Nothing to restore."
  exit 0
fi
left=$(grep -rlI PLACEHOLDER -- "${restored[@]}" 2>/dev/null || true)
if [ -n "$left" ]; then
  echo "These restored files still contain PLACEHOLDER. Put your real secrets back in:"
  printf '%s\n' "$left" | while IFS= read -r f; do echo "  $(show "$f")"; done
fi
echo "Next: restart Claude Code and Codex, sign in again where asked, and in Codex re-trust plugin hooks with /hooks."
