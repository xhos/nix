#!/usr/bin/env bash
# builds a drv's uncached deps in dependency-ordered steps, rooting and pushing each,
# then gc'ing so build-time deps don't pile up on /nix. usage: build-host.sh <drv>
set -euo pipefail

drv=$1
min_free=$((50 * 1024 * 1024 * 1024))
# not /tmp: the runner has PrivateTmp, so the daemon's gc wouldn't see roots there
roots=$(mktemp -d -p "$PWD" .gcroots.XXXXXX)
trap 'rm -rf "$roots"' EXIT

# root the drv closure too, or gc would drop not-yet-built drvs
nix build --out-link "$roots/drv" "$drv"

tool() { nix build --print-out-paths --out-link "$roots/$1" --inputs-from . "$2"; }
jq=$(tool jq nixpkgs#jq.bin)/bin/jq
if [ -n "${NIKS3_SERVER_URL:-}" ]; then
  niks3=$(tool niks3 niks3#niks3)/bin/niks3
fi

push() {
  if [ -n "${niks3:-}" ] && [ $# -gt 0 ]; then "$niks3" push "$@"; fi
}

mapfile -t todo < <(nix build --dry-run "$drv^*" 2>&1 \
  | sed -n '/derivations\? will be built:/,/^[^ ]/p' | grep -oE '^ +/nix/store/\S+\.drv' | tr -d ' ' || true)
[ ${#todo[@]} -eq 0 ] && todo=("$drv")

# steps in dependency order: per level, one parallel batch of trivial drvs (local-only
# builds, crate unpacks), then each real build alone so two big ones never overlap.
# fetchers go with the step that consumes them, so big sources aren't kept rooted
nix derivation show "${todo[@]}" >"$roots/drvs.json"
steps_out=$("$jq" -r '
  .derivations as $d
  | ($d | map_values(.outputs | any(.[]; has("hash") or has("method")))) as $fod
  | ($d | map_values(.inputs.drvs | keys)) as $deps
  | ($d | to_entries | map({key, value: ((.value.structuredAttrs // .value.env) as $a
      | $a.preferLocalBuild == true or $a.preferLocalBuild == "1"
        or $a.allowSubstitutes == false or $a.allowSubstitutes == ""
        or (.value.name | startswith("cargo-package-")))}) | from_entries) as $light
  | def out: map("/nix/store/\(.)^*") | join(" ");
    def level($done; $rest):
      if ($rest | length) == 0 then empty else
        [$rest[] | select(all($deps[.][]; $d[.] == null or $fod[.] or $done[.] != null))] as $ready
        | if ($ready | length) == 0 then error("dependency cycle") else
            ([$ready[] | select($light[.])] | select(length > 0) | out),
            ($ready[] | select($light[.] | not) | [.] | out),
            level($done + ($ready | map({(.): true}) | add); $rest - $ready)
          end
      end;
    level({}; [$d | keys[] | select($fod[.] | not)])
' "$roots/drvs.json")
mapfile -t steps <<<"$steps_out"

echo "${#todo[@]} derivations to build in ${#steps[@]} steps"
i=0
for step in "${steps[@]}"; do
  i=$((i + 1))
  read -ra targets <<<"$step"
  echo "::group::step $i/${#steps[@]}: ${#targets[@]} derivations, $(df -h --output=avail /nix | tail -1 | tr -d ' ') free"
  if ! nix build --keep-going -L --out-link "$roots/l$i" "${targets[@]}"; then
    # keep what did build for reruns
    built=()
    for t in "${targets[@]}"; do nix path-info "$t" &>/dev/null && built+=("$t"); done
    push "${built[@]}"
    exit 1
  fi
  push "${targets[@]}"
  echo "::endgroup::"
  if [ "$(df -B1 --output=avail /nix | tail -1)" -lt "$min_free" ]; then nix store gc; fi
done

nix build --no-link --print-out-paths "$drv^*"
