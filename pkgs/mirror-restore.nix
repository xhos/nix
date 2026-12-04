{pkgs}:
# rebuilds a repo from an encrypted mirror written by forgejo-mirror
pkgs.writeShellApplication {
  name = "mirror-restore";
  runtimeInputs = with pkgs; [git age coreutils gawk findutils];
  text = ''
    die() { echo "mirror-restore: $1" >&2; exit "''${2:-1}"; }
    [[ $# -eq 3 ]] || die "usage: mirror-restore <mirror-url> <age-identity> <dest.git>"
    url=$1 identity=$2 dest=$3
    [[ -e $dest ]] && die "$dest already exists"

    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    git clone -q --depth=1 "$url" "$tmp/mirror"
    # exit 2 tells the installer this is a plain mirror, nothing to restore
    [[ -d $tmp/mirror/bundles ]] || die "$url is not an encrypted mirror" 2

    git init -q --bare "$dest"
    i=0
    # large bundles are split into NNNNNN.age.000, .001, ...
    mapfile -t ids < <(find "$tmp/mirror/bundles" -type f -printf '%f\n' | cut -d. -f1 | sort -u)
    for id in "''${ids[@]}"; do
      cat "$tmp/mirror/bundles/$id".age* | age -d -i "$identity" -o "$tmp/bundle"
      # each bundle builds on the previous ones; keep them all referenced until the end
      git -C "$dest" -c gc.auto=0 fetch -q "$tmp/bundle" "+refs/*:refs/restore/$i/*"
      i=$((i + 1))
    done

    age -d -i "$identity" -o "$tmp/refs" "$tmp/mirror/refs.age"
    {
      awk '$1 != "HEAD" {print "update " $2 " " $1}' "$tmp/refs"
      git -C "$dest" for-each-ref --format='delete %(refname)' refs/restore/
    } | git -C "$dest" update-ref --stdin
    head=$(awk '$1 == "HEAD" {print $2}' "$tmp/refs")
    [[ -z $head ]] || git -C "$dest" symbolic-ref HEAD "$head"

    echo "restored $i bundles into $dest"
  '';
}
