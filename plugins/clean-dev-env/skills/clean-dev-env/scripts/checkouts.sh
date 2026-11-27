#!/usr/bin/env bash
# Lists build folders that git ignores (node_modules, .venv, target, dist,
# build, .next) inside git checkouts under the given folders, with the
# checkout's branch and whether its pull or merge request is finished.
# Read-only: it deletes nothing and does not fetch.
set -u

[ $# -gt 0 ] || { echo "usage: $0 FOLDER..." >&2; exit 2; }
MIN_KB=${MIN_KB:-51200}
TAB=$(printf '\t')

human() { awk -v k="$1" 'BEGIN { if (k >= 1048576) printf "%.1f GB", k / 1048576; else printf "%d MB", k / 1024 }'; }
has() { command -v "$1" >/dev/null 2>&1; }

review_state() {
  local top=$1 branch=$2 url
  url=$(git -C "$top" remote get-url origin 2>/dev/null) || return 0
  case "$url" in
    *github.com*)
      has gh && (cd "$top" && gh pr list --head "$branch" --state all --json state -q '.[0].state // ""' 2>/dev/null) | tr '[:upper:]' '[:lower:]' ;;
    *gitlab*)
      has glab && has jq && (cd "$top" && glab api "projects/:fullpath/merge_requests?source_branch=$(printf %s "$branch" | jq -sRr @uri)&state=all" 2>/dev/null) | jq -r '.[0].state // ""' 2>/dev/null ;;
  esac
}

checkout_state() {
  local top=$1 branch def
  branch=$(git -C "$top" symbolic-ref -q --short HEAD) || { echo detached; return; }
  def=$(git -C "$top" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null)
  case "$branch" in "${def#origin/}"|main|master) echo default-branch; return ;; esac
  case "$(review_state "$top" "$branch")" in
    merged) echo merged; return ;;
    closed) echo closed; return ;;
    open|opened|locked) echo open; return ;;
  esac
  case "$(git -C "$top" for-each-ref --format='%(upstream:track)' "refs/heads/$branch")" in
    *gone*) echo branch-gone; return ;;
  esac
  echo unknown
}

list=$(mktemp)
trap 'rm -f "$list"' EXIT

find "$@" \( -type d -name .git -prune \) -o \
  \( -type d \( -name node_modules -o -name .venv -o -name target -o -name dist -o -name build -o -name .next \) -prune -print \) 2>/dev/null |
  while IFS= read -r dir; do
    top=$(git -C "$(dirname "$dir")" rev-parse --show-toplevel 2>/dev/null) || continue
    git -C "$top" check-ignore -q "$dir/" 2>/dev/null || continue
    k=$(du -sk "$dir" 2>/dev/null | cut -f1)
    [ "${k:-0}" -ge "$MIN_KB" ] || continue
    printf '%s\t%s\t%s\n' "$top" "$k" "$dir"
  done | sort >"$list"

printf 'STATE\tFINISHED\tSIZE\tBRANCH\tLAST COMMIT\tPATH\n'
prev=""
while IFS="$TAB" read -r top k dir; do
  if [ "$top" != "$prev" ]; then
    prev=$top
    state=$(checkout_state "$top" </dev/null)
    branch=$(git -C "$top" symbolic-ref -q --short HEAD || echo "(detached)")
    age=$(git -C "$top" log -1 --format=%cr 2>/dev/null)
    case "$state" in merged|closed|branch-gone) finished=yes ;; *) finished=no ;; esac
  fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$state" "$finished" "$(human "$k")" "$branch" "$age" "$dir"
done <"$list"
