# V's apartment as the game has it round V's door: every entity and device with its place, and where a dialogue choice comes up (bed, shower, mirror, coffee), for scenarios where the pilot presses the keys a person does today
# shellcheck shell=bash disable=SC2317,SC2154
# A map, not a check of the mod: its result is apartment-map.txt in the
# evidence folder and the picture. Needs a save whose V may use H10.
# APARTMENT_AT: where V stands (a fixture or "X Y Z [YAW]", default v-door).
ensure host
at "${APARTMENT_AT:-v-door}"
query here position
read -r x y z _ <<<"$here"
mark
cmd parity 25
expect 'parity: end, [1-9][0-9]* entities' 20
mkdir -p "$out"
since | sed -n 's/.*\(parity \(entity\|device\): .*\)/\1/p' | tr -d '\r' >"$out/apartment-map.txt"
note "$(wc -l <"$out/apartment-map.txt") entities and devices within 25 m: $out/apartment-map.txt"
grep -iE 'mq000|bed|shower|mirror|wardrobe|stash|coffee|nibbles|computer|terminal' "$out/apartment-map.txt" | head -40 | sed 's/^/  /' || true
# V beside each of those, facing it: does a choice come up there?
hubs=0
while read -r ex ey ez what; do
  # 1.3 m from it on V's side, facing it.
  stand=$(awk -v ex="$ex" -v ey="$ey" -v x="$x" -v y="$y" 'BEGIN { a = atan2(y - ey, x - ex); printf "%.2f %.2f %.0f", ex + 1.3 * cos(a), ey + 1.3 * sin(a), atan2(cos(a), -sin(a)) * 45 / atan2(1, 1) }')
  read -r sx sy yaw <<<"$stand"
  at "$sx $sy $z $yaw" try || continue
  mark
  cmd test choice
  line=$(await 'test choice: [0-9]+ hub' 5) || continue
  echo "  beside $what ($ex $ey $ez), V at $sx $sy yaw $yaw: ${line#*test choice: }" | tee -a "$out/apartment-map.txt"
  [[ $line == *'test choice: 0 hub'* ]] || {
    hubs=$((hubs + 1))
    shot "apartment-map-$hubs"
  }
done < <(grep -iE 'mq000|bed|shower|mirror|wardrobe|stash|coffee' "$out/apartment-map.txt" |
  sed -nE 's/^parity (entity|device): [0-9a-f]+ (.*) at (-?[0-9.]+) (-?[0-9.]+) (-?[0-9.]+) .*/\3 \4 \5 \2/p' | sort -u | head -12)
note "choices up beside $hubs of them"
shot apartment-map
reject 'watchdog: game thread silent'
