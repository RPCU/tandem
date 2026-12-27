# Two games beside one busy street: every car has the same paint on both screens
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# Five cars of this street in two minutes had another paint on the partner's
# screen (2026-12-27): said by the first look of a family and drawn as another
# of it (TandemCarLooks), or a car of the partner's own world taken as the
# body with its own paint kept (Repaint). Both games' `street list` (the
# look each body is drawn with) every 5 s for a minute: a car within 60 m whose looks
# differ in three lists fails it. The lists must have held a car
# told by another look than it says, or nothing was tested.
# To look at: the stills, the same cars in the same colours.
allow_fallback "corpse pose"
ensure host
partner_join
mark
pmark
pat "${CARS_AT:--912 1850 36.2 180}"
at "${CARS_HOST:--915 1850 36.2 180}"
pause 15 # settle: the street full
for n in $(seq 1 12); do
  cmd street list
  pcmd street list
  [ $((n % 4)) != 0 ] || shotpair "pair-car-paint-$n"
  pause 4 # settle: the lists 5 s apart, the street's cars moved on
done
synced
psynced
mkdir -p "$out"
since >"$out/host-lists.log"
psince >"$out/partner-lists.log"
python3 tools/street-compare.py "$out/host-lists.log" "$out/partner-lists.log" --near 60 --min-lists 10 >"$out/compare-street.txt" 2>&1 ||
  fail "fewer than 10 pairs of lists compared (compare-street.txt)"
told=$(grep -c 'told as drawn' "$out/host-lists.log" || true)
taken=$(grep -c "takes its owner's look" "$out/partner-lists.log" || true)
note "$told car(s) told as drawn, $taken of the partner's own repainted"
differ=$(grep -oE '^  look: shared [0-9]+ .*' "$out/compare-street.txt" | awk '{ n[$3]++; what[$3] = $0 } END { for (i in n) if (n[i] >= 3) print what[i] }')
[ -z "$differ" ] || fail "another paint on the partner's screen: $(head -3 <<<"$differ" | tr '\n' ';')"
happened "$told" 'cars told by another look than they say'
