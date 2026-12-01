#!/usr/bin/env bash
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/paths.sh"

usage() {
  cat <<'EOF'
Usage: backup.sh [--repo DIR] [-m MESSAGE] [--no-push] [--dry-run]

Copies Claude Code and Codex config into the backup repo, sanitizes secrets,
scans every staged file for secret values, then commits and pushes.

  --repo DIR     backup repo clone (else $AGENT_SETUP_REPO, else REPO_DIR in the config file)
  -m MESSAGE     commit message (default: "Update agent setup - <timestamp>")
  --no-push      commit but do not push
  --dry-run      copy, sanitize and scan, show the changes, commit nothing
EOF
}

repo_flag="" message="" push=1 dry=0
while [ $# -gt 0 ]; do
  case $1 in
    --repo) repo_flag=${2:?--repo needs a directory}; shift 2 ;;
    -m|--message) message=${2:?-m needs a message}; shift 2 ;;
    --no-push) push=0; shift ;;
    --dry-run) dry=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

resolve_repo "$repo_flag"
git_() { git -C "$REPO" "$@"; }
echo "Backup repo: $REPO"

forced=() json_files=() toml_files=()

echo "Copying..."
while IFS='|' read -r kind src dest extra; do
  target="$REPO/$dest"
  case $kind in
    dir|mdir)
      if [ -d "$src" ]; then
        set_excludes "$extra"
        mkdir -p "$target"
        rsync -a --delete --delete-excluded "${EXCL[@]}" "$src/" "$target/"
        echo "  $dest/"
        if [ "$kind" = mdir ]; then forced+=("$dest"); fi
      elif [ "$kind" = mdir ] && [ -e "$target" ]; then
        rm -rf "$target"
        rmdir "$(dirname "$target")" 2>/dev/null || true
        echo "  removed $dest/"
      fi
      ;;
    *)
      if [ -f "$src" ]; then
        mkdir -p "$(dirname "$target")"
        cp -p "$src" "$target"
        forced+=("$dest")
        echo "  $dest"
        if [ "$kind" = json ]; then json_files+=("$target"); fi
        if [ "$kind" = toml ]; then toml_files+=("$target"); fi
      elif [ "$kind" = mfile ] && [ -e "$target" ]; then
        rm -f "$target"
        echo "  removed $dest"
      fi
      ;;
  esac
done < <(mapping_entries "$REPO")

# Older backups mirrored .claude/ide, whose lock files carry a live IDE authToken.
rm -rf "$REPO/.claude/ide"
if [ -d "$REPO/.claude/plugins" ]; then
  keep=$(printf '%s\n' "$MAPPING_TABLE" | awk -F'|' 'index($3, ".claude/plugins/") == 1 { sub(".*/", "", $3); print $3 }')
  find "$REPO/.claude/plugins" -mindepth 1 -maxdepth 1 | while IFS= read -r p; do
    name=$(basename "$p")
    if ! printf '%s\n' "$keep" | grep -qxF "$name"; then
      rm -rf "$p"
      echo "  removed .claude/plugins/$name"
    fi
  done
fi

echo "Sanitizing..."
if [ ${#json_files[@]} -gt 0 ]; then python3 "$HERE/sanitize.py" json "${json_files[@]}"; fi
if [ ${#toml_files[@]} -gt 0 ]; then python3 "$HERE/sanitize.py" toml "${toml_files[@]}"; fi

roots=()
for r in $MANAGED_ROOTS; do
  if [ -e "$REPO/$r" ] || [ -n "$(git_ ls-files -- "$r")" ]; then roots+=("$r"); fi
done
if [ ${#roots[@]} -eq 0 ]; then
  echo "Nothing to back up."
  exit 0
fi

unstage() {
  if git_ rev-parse -q --verify HEAD >/dev/null; then
    git_ reset -q -- "${roots[@]}"
  else
    git_ rm -r -q --cached --ignore-unmatch -- "${roots[@]}"
  fi
}

# Forced add because a backup repo's .gitignore often lists projects/ or settings.local.json.
git_ add -A -- "${roots[@]}"
if [ ${#forced[@]} -gt 0 ]; then git_ add -f -- "${forced[@]}"; fi

echo "Scanning every staged file for secret values..."
if ! git_ ls-files -z -- "${roots[@]}" | (cd "$REPO" && python3 "$HERE/sanitize.py" scan); then
  unstage
  echo "Aborting: a secret value survived sanitization. Nothing was committed." >&2
  echo "Fix or remove the files listed above (or the source they came from), then run the backup again." >&2
  exit 1
fi

if git_ diff --cached --quiet -- "${roots[@]}"; then
  echo "No changes. The backup is up to date."
  exit 0
fi

echo "Changes:"
git_ status --short -- "${roots[@]}"

if [ "$dry" = 1 ]; then
  unstage
  echo "Dry run: nothing committed. The copied files stay in the working tree of $REPO."
  exit 0
fi

can_push=$push
if [ "$push" = 1 ]; then
  if ! url=$(git_ remote get-url origin 2>/dev/null); then
    echo "Warning: no origin remote. Committing without pushing."
    can_push=0
  else
    case $url in
      *github.com[:/]*)
        slug=${url#*github.com[:/]}
        slug=${slug%.git}
        if ! command -v gh >/dev/null 2>&1; then
          echo "Warning: gh is not installed, so the visibility of $slug is unknown. Pushing anyway."
        elif ! visibility=$(gh repo view "$slug" --json visibility --jq .visibility 2>/dev/null); then
          echo "Warning: could not read the visibility of $slug. Pushing anyway."
        elif [ "$visibility" != PRIVATE ]; then
          unstage
          echo "Refusing to back up: $slug is $visibility, not PRIVATE. Nothing was committed." >&2
          exit 1
        fi
        ;;
      *) echo "Warning: origin is not on github.com, so its visibility is unknown. Pushing anyway." ;;
    esac
  fi
fi

git_ commit -q -m "${message:-Update agent setup - $(date +'%Y-%m-%d %H:%M:%S')}" -- "${roots[@]}"
echo "Committed $(git_ rev-parse --short HEAD)."
if [ "$can_push" = 1 ]; then
  git_ push -q origin HEAD
  echo "Pushed to origin."
fi
