# mirrors forgejo repos to github, picked by repo topic:
#   mirror            plain push of branches and tags
#   mirror-encrypted  github only ever gets age-encrypted git bundles, plus one
#                     commit per forgejo commit with its original dates so the
#                     contribution graph still fills in. restore: mirror-restore
set -euo pipefail

: "${STATE_DIRECTORY:?}" "${RUNTIME_DIRECTORY:?}" "${CREDENTIALS_DIRECTORY:?}"
: "${FORGEJO_URL:?}" "${OWNER:?}" "${AUTHOR_NAME:?}" "${AUTHOR_EMAIL:?}"
GITHUB_URL=${GITHUB_URL:-https://github.com}

# /etc/gitconfig signs commits and rewrites forgejo urls
export HOME=$STATE_DIRECTORY GIT_TERMINAL_PROMPT=0 GIT_CONFIG_NOSYSTEM=1
umask 077
hdr=$RUNTIME_DIRECTORY

fj_token=$(<"$CREDENTIALS_DIRECTORY/forgejo-token")
gh_token=$(<"$CREDENTIALS_DIRECTORY/github-token")
age_recipient=$(age-keygen -y "$CREDENTIALS_DIRECTORY/age-key")

# header files rather than arguments, so the tokens stay out of ps
printf 'Authorization: token %s\n' "$fj_token" >"$hdr/fj"
printf 'Authorization: Bearer %s\nAccept: application/vnd.github+json\n' "$gh_token" >"$hdr/gh"

fj_basic=$(printf '%s:%s' "$OWNER" "$fj_token" | base64 -w0)
gh_basic=$(printf 'x-access-token:%s' "$gh_token" | base64 -w0)
export GIT_CONFIG_COUNT=2
export GIT_CONFIG_KEY_0="http.$FORGEJO_URL/.extraHeader"
export GIT_CONFIG_VALUE_0="Authorization: Basic $fj_basic"
export GIT_CONFIG_KEY_1="http.$GITHUB_URL/.extraHeader"
export GIT_CONFIG_VALUE_1="Authorization: Basic $gh_basic"

fj() { curl -fsS --retry 2 -H @"$hdr/fj" "$FORGEJO_URL/api/v1/$1" "${@:2}"; }
gh() { curl -fsS --retry 2 -H @"$hdr/gh" "https://api.github.com/$1" "${@:2}"; }

list_repos() {
  local page=1 batch count
  while :; do
    batch=$(fj "user/repos?limit=50&page=$page")
    count=$(jq length <<<"$batch")
    ((count > 0)) || return 0
    jq -c --arg owner "$OWNER" '.[]
      | select(.owner.login == $owner and (.mirror | not) and (.empty | not))
      | (.topics // []) as $t
      | (if $t | index("mirror-encrypted") then "encrypted" elif $t | index("mirror") then "plain" else empty end) as $mode
      | {name, private, default_branch, description, $mode}' <<<"$batch"
    page=$((page + 1))
  done
}

ensure_github() {
  local status private=$repo_private desc=$repo_desc
  status=$(curl -sS -o /dev/null -w '%{http_code}' -H @"$hdr/gh" "https://api.github.com/repos/$OWNER/$name")
  case $status in
    200) return 0 ;;
    404) ;;
    *) echo "$name: github lookup returned $status" >&2; return 1 ;;
  esac
  if [[ $mode == encrypted ]]; then
    private=true
    desc="encrypted mirror"
  fi
  jq -n --arg name "$name" --arg desc "$desc" --argjson private "$private" \
    '{name: $name, description: $desc, private: $private, has_issues: false, has_projects: false, has_wiki: false}' \
    | gh user/repos -X POST --data @- >/dev/null
  echo "$name: created github repo"
  created=true
}

patch_github() {
  gh "repos/$OWNER/$name" -X PATCH --data "$1" >/dev/null
}

push_plain() {
  git -C "$src" push -q --prune "$gh_url" '+refs/heads/*:refs/heads/*' '+refs/tags/*:refs/tags/*'
  patch_github "$(jq -nc --arg b "$default_branch" '{default_branch: $b}')"
}

readme='Encrypted mirror. Each bundles/NNNNNN.age is an age-encrypted incremental git
bundle (split into .age.000, .age.001, ... when large), and refs.age holds the
branch and tag tips. Restore with mirror-restore from https://github.com/xhos/nix.'

# github refuses files over 100M and nags over 50M
chunk_size=45M

push_encrypted() {
  local work=$STATE_DIRECTORY/enc/$name.git tmp
  [[ -d $work ]] || git init -q --bare "$work"
  tmp=$(mktemp -d -p "$STATE_DIRECTORY/tmp")
  wgit() { GIT_INDEX_FILE=$tmp/index git -C "$work" "$@"; }

  local head parent="" has_bundles=false
  head=$(git ls-remote --symref "$gh_url" HEAD | awk '$1 == "ref:" {print $2}')
  if [[ -n $head ]]; then
    wgit fetch -q "$gh_url" "+$head:refs/heads/gh"
    parent=$(wgit rev-parse refs/heads/gh)
    wgit cat-file -e "$parent:bundles" 2>/dev/null && has_bundles=true
  fi

  # seen refs are what earlier bundles hold; worthless unless github still has those bundles
  if ! $has_bundles; then
    git -C "$src" for-each-ref --format='delete %(refname)' refs/seen/ | git -C "$src" update-ref --stdin
  fi
  local have_seen=false
  [[ -n $(git -C "$src" for-each-ref --count=1 refs/seen/) ]] && have_seen=true

  # one github commit per new forgejo commit, unless github already shows them
  # (plaintext mirror being converted) or local state was lost
  local backfill=false
  if [[ -z $parent ]] || { $has_bundles && $have_seen; }; then backfill=true; fi

  local commits
  commits=$(git -C "$src" log --reverse --author-date-order --date=raw --format='%ad%x09%cd' \
    --branches --tags --not --glob='refs/seen/*' --)

  local bundle=false
  if git -C "$src" bundle create -q "$tmp/bundle" --branches --tags --not --glob='refs/seen/*' 2>"$tmp/err"; then
    age -r "$age_recipient" -o "$tmp/bundle.age" "$tmp/bundle"
    bundle=true
  elif ! grep -q 'empty bundle' "$tmp/err"; then
    cat "$tmp/err" >&2
    return 1
  fi

  {
    git -C "$src" for-each-ref --format='%(objectname) %(refname)' refs/heads refs/tags
    echo "HEAD refs/heads/$default_branch"
  } | age -r "$age_recipient" -o "$tmp/refs.age"

  local n=0 base_tree tree
  if $has_bundles; then
    wgit read-tree "$parent"
    n=$(wgit ls-tree --name-only "$parent" bundles/ | sed -n 's|^bundles/\([0-9]*\)\..*|\1|p' | sort -n | tail -n1)
    n=$((10#${n:-0}))
  else
    wgit read-tree --empty
  fi
  wgit update-index --add --cacheinfo "100644,$(wgit hash-object -w --stdin <<<"$readme"),README.md"
  base_tree=$(wgit write-tree)
  if $bundle; then
    local id chunk
    id=bundles/$(printf '%06d' $((n + 1))).age
    split -b "$chunk_size" -d -a 3 "$tmp/bundle.age" "$tmp/chunk."
    if [[ -e $tmp/chunk.001 ]]; then
      for chunk in "$tmp"/chunk.*; do
        wgit update-index --add --cacheinfo "100644,$(wgit hash-object -w "$chunk"),$id.${chunk##*.}"
      done
    else
      wgit update-index --add --cacheinfo "100644,$(wgit hash-object -w "$tmp/bundle.age"),$id"
    fi
  fi
  wgit update-index --add --cacheinfo "100644,$(wgit hash-object -w "$tmp/refs.age"),refs.age"
  tree=$(wgit write-tree)

  local tip=$parent
  commit() {
    GIT_AUTHOR_NAME=$AUTHOR_NAME GIT_AUTHOR_EMAIL=$AUTHOR_EMAIL GIT_AUTHOR_DATE=$2 \
      GIT_COMMITTER_NAME=$AUTHOR_NAME GIT_COMMITTER_EMAIL=$AUTHOR_EMAIL GIT_COMMITTER_DATE=$3 \
      wgit commit-tree "$1" ${tip:+-p "$tip"} -m sync
  }

  local ad cd
  if $backfill && [[ -n $commits ]]; then
    local lines i last t
    mapfile -t lines <<<"$commits"
    last=$((${#lines[@]} - 1))
    for i in "${!lines[@]}"; do
      IFS=$'\t' read -r ad cd <<<"${lines[i]}"
      t=$base_tree
      if ((i == last)); then t=$tree; fi
      tip=$(commit "$t" "$ad" "$cd")
    done
  else
    if [[ -z $commits && -n $parent ]]; then
      # refs moved without new commits; reuse the last date so no square appears for it
      IFS=$'\t' read -r ad cd < <(wgit log -1 --date=raw --format='%ad%x09%cd' "$parent")
    else
      ad="$(date +'%s %z')"
      cd=$ad
    fi
    tip=$(commit "$tree" "$ad" "$cd")
  fi

  wgit push -q "$gh_url" "+$tip:refs/heads/main"
  patch_github '{"default_branch":"main","private":true}'
  # leftovers from a plaintext mirror
  git ls-remote --heads --tags "$gh_url" \
    | awk '$2 != "refs/heads/main" && $2 !~ /\^\{\}$/ {print ":" $2}' \
    | xargs -r git -C "$work" push -q "$gh_url"

  git -C "$src" for-each-ref --format='delete %(refname)' refs/seen/ | git -C "$src" update-ref --stdin
  git -C "$src" for-each-ref --format='%(objectname)' refs/heads refs/tags | sort -u \
    | sed 's|.*|create refs/seen/& &|' | git -C "$src" update-ref --stdin
  wgit update-ref refs/heads/gh "$tip"

  rm -rf "$tmp"
  echo "$name: pushed $(grep -c . <<<"$commits") new commits (encrypted)"
}

sync_repo() {
  local repo=$1
  name=$(jq -r .name <<<"$repo")
  mode=$(jq -r .mode <<<"$repo")
  repo_private=$(jq -r .private <<<"$repo")
  repo_desc=$(jq -r '.description // ""' <<<"$repo")
  default_branch=$(jq -r .default_branch <<<"$repo")
  gh_url=$GITHUB_URL/$OWNER/$name.git
  src=$STATE_DIRECTORY/src/$name.git
  created=false

  ensure_github

  [[ -d $src ]] || git init -q --bare "$src"
  git -C "$src" fetch -q --prune "$FORGEJO_URL/$OWNER/$name.git" '+refs/heads/*:refs/heads/*' '+refs/tags/*:refs/tags/*'

  local tips stamp=$STATE_DIRECTORY/stamps/$name.$mode
  tips=$(git -C "$src" for-each-ref --format='%(objectname) %(refname)' refs/heads refs/tags; echo "HEAD $default_branch")
  if ! $created && [[ -f $stamp && $(<"$stamp") == "$tips" ]]; then
    return 0
  fi

  case $mode in
    plain)
      push_plain
      echo "$name: pushed (plain)"
      ;;
    encrypted) push_encrypted ;;
  esac
  rm -f "$STATE_DIRECTORY"/stamps/"$name".*
  printf '%s' "$tips" >"$stamp"
}

# each repo in its own process so set -e works and one broken repo can't stop the rest
if [[ ${1:-} == --repo ]]; then
  sync_repo "$2"
  exit
fi

mkdir -p "$STATE_DIRECTORY"/{src,enc,stamps}
rm -rf "$STATE_DIRECTORY/tmp"
mkdir -p "$STATE_DIRECTORY/tmp"

repos=$(list_repos)
failed=()
while IFS= read -r repo; do
  [[ -n $repo ]] || continue
  "$0" --repo "$repo" </dev/null || failed+=("$(jq -r .name <<<"$repo")")
done <<<"$repos"

if ((${#failed[@]})); then
  echo "failed: ${failed[*]}" >&2
  exit 1
fi
