# entries.sh <players> <traffic> <traffic entries before players> <out dir>
players=$1 traffic=$2 offset=$3 out=$4

mapfile -t t < "$traffic"
mapfile -t p < "$players"
[ "${#p[@]}" -gt 0 ] || { echo "no player cars in $players" >&2; exit 78; }
for car in "${p[@]}"; do
  [[ $car =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]*$ ]] || { echo "bad car name: $car" >&2; exit 78; }
done

i=0
entry() {
  printf '[CAR_%d]\nMODEL=%s\nSKIN=\nSPECTATOR_MODE=0\nDRIVERNAME=\nTEAM=\nGUID=\nBALLAST=0\nRESTRICTOR=0\n%s\n' "$i" "$1" "${2:+$2$'\n'}"
  i=$((i + 1))
}
{
  # indices must be contiguous, real traffic slots fill the prefix
  for car in "${t[@]:0:offset}"; do entry "$car" AI=fixed; done
  for car in "${p[@]}"; do entry "$car"; done
  for car in "${t[@]:offset}"; do entry "$car" AI=fixed; done
} > "$out/entry_list.ini"

printf '%s\n' "${p[@]}" "${t[@]}" | sort -u > "$out/cars.txt"
jq -Rn '{cars: [inputs | {(.): {file: "downloads/cars/\(.).zip"}}] | add, track: {file: "downloads/track.zip"}}' \
  < "$out/cars.txt" > "$out/cm_content/content.json"
