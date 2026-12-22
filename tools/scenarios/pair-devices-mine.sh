# Two games: the partner sets off a placed trap (a mine: ExplosiveTriggerDevice); it goes up on both screens, from the partner's puppet on ours, and stays gone on both; the cars it dents dented alike on both
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# Where: DEVICES_AT (a fixture or "X Y Z": a spot 10 to 40 m from a
# placed trap still whole; unset: find_spot mine 10 40: first the stands
# 25 m from Dogtown's open-world traps the sectors place
# (tools/scenarios/placed.txt, research §13.210), then Dogtown's pins of
# every sort; none at any fixture or the 16 pins nearest the test field,
# 2026-12-05).
# To look at and listen to: one blast on each screen, with its sound, at the
# same moment give or take a ping; the wreck left on both; neither V hurt
# at that distance; a car near the blast dented and missing the same parts
# on both.
# The street's cars, each game's last list (street list): one body at each
# car's spot, before the blast; after it, every shared car whose dents
# changed on either game shows the same dents (within 0.1), parts off and
# wreck on both (the owner's word on the other's proxy). The blast dented
# two cars of ours and two of the partner's, alike on both games (7.85,
# 5.07, 2.05, 0.78; 2026-12-21). None near, or none dented: said, not a
# failure (where the cars stand is the traffic's luck; proof-dents, which
# put one by the mine, found trucks the blast never dents, or a dent of
# 0.02, 2026-12-22).
ensure host
if [ -z "${DEVICES_AT:-}" ]; then
  # shellcheck disable=SC2034 # (find_spot's)
  SPOT_DISTRICT=dogtown
  # shellcheck disable=SC2034 # (find_spot's)
  SPOT_FROM=$(awk '$1 == "dogtown" { print $2, $3, $4 }' "$cache/spots.txt" 2>/dev/null | tail -1)
  [ -n "$SPOT_FROM" ] || SPOT_FROM=$(spot dogtown | awk '{ print $1, $2, $3 }')
fi
at_device DEVICES_AT mine 10 40
partner_join
cmd device near mine
expect 'devices: nearest mine [0-9a-f]+ [A-Za-z]+ at ' 10
mine=$(since | grep -oE 'nearest mine [0-9a-f]+' | tail -1 | cut -d' ' -f3)
note "the mine: $mine"
cmd where
expect 'where: [-0-9.]+ ' 5
read -r x y z < <(since | grep -oE 'where: [-0-9.]+ [-0-9.]+ [-0-9.]+' | tail -1 | awk '{ print $2, $3, $4 }')
pat "$(awk -v x="$x" 'BEGIN { print x + 1.0 }') $y $z"
pause 5 # settle: the street here shared with the partner (no line says so)
# One car at one spot (traffic::Paired, AdoptsOwn): each world's own parked
# cars at the test field (Judy's van, the gangs' cars) were both shared after
# the join, each shown twice on both games (16777608 and 67109536,
# 2026-12-21). On a game's last list, of one record within 2.5 m: a proxy's
# body beside one of ours ("twice"), or a proxy left without a body beside
# our own unshared copy of it ("still": the owner's car drives off there,
# ours stands still here). Each game ends with one body there, the owner's.
# shellcheck disable=SC2016 # awk's own fields
twins() {
  local program
  program='{ sub(/\r$/, "") } /street list: our V at / { k = 0 }'
  program+=' match($0, /street list: /) { n = split(substr($0, RSTART + 13), w, " "); i = 0;'
  program+=' if ((w[2] == "ours" || w[2] == "proxy") && w[5] == "at") { kind = w[2]; r = w[3]; i = 6 }'
  program+=' else if (w[2] == "proxy" && w[4] == "no" && w[6] == "at") { kind = "bodiless"; r = w[3]; i = 7 }'
  program+=' else if (w[1] == "own" && w[3] == "at") { kind = "own"; r = w[2]; i = 4 }'
  program+=' if (i == 0) next; k++; id[k] = (kind == "own") ? "own" : w[1]; kinds[k] = kind; rec[k] = r; x[k] = w[i]; y[k] = w[i + 1]; z[k] = w[i + 2] }'
  program+=' END { for (a = 1; a <= k; a++) for (b = 1; b <= k; b++) if (rec[a] == rec[b]) {'
  program+=' if (kinds[a] == "proxy" && kinds[b] == "ours") what = "twice"; else if (kinds[a] == "bodiless" && kinds[b] == "own") what = "still"; else continue;'
  program+=' d = sqrt((x[a] - x[b]) ^ 2 + (y[a] - y[b]) ^ 2 + (z[a] - z[b]) ^ 2); if (d <= 2.5) printf "%s %s/%s %s %.1f m; ", what, id[b], id[a], rec[a], d } }'
  awk "$program"
}
# A game's last list, a car a line: id, ours|proxy, dents, parts off, wreck.
# shellcheck disable=SC2016 # awk's own fields
dentrows() {
  local program
  program='{ sub(/\r$/, "") } /street list: our V at / { split("", row) }'
  program+=' match($0, /street list: [0-9]+ (ours|proxy) .* wreck [01] .* dents [-0-9.]+ parts [0-9]+/) {'
  program+=' n = split(substr($0, RSTART, RLENGTH), w, " ");'
  program+=' for (i = 5; i < n; i++) { if (w[i] == "wreck") wr = w[i + 1]; if (w[i] == "dents") d = w[i + 1]; if (w[i] == "parts") p = w[i + 1] }'
  program+=' row[w[3]] = w[3] " " w[4] " " d " " p " " wr }'
  program+=' END { for (id in row) print row[id] }'
  awk "$program"
}
# Both games' lists, now (mark, pmark): their rows in lists_ours, lists_theirs.
lists() {
  mark
  pmark
  await_report 13 'street list: [0-9]+ vehicle\(s\)' street list
  await_preport 13 'street list: [0-9]+ vehicle\(s\)' street list
  sleep 1 # (the rows logged before the count: all of them mirrored)
  synced >/dev/null
  psynced >/dev/null
  lists_ours=$(since | dentrows)
  lists_theirs=$(psince | dentrows)
}
lists
twice=$(since | twins)
[ -z "$twice" ] || fail "a car at one spot not one body on our game (ours/the partner's, one record within 2.5 m): $twice"
twice=$(psince | twins)
[ -z "$twice" ] || fail "a car at one spot not one body on the partner's game (its/ours, one record within 2.5 m): $twice"
before_ours=$lists_ours
before_theirs=$lists_theirs
pmark
pcmd device near mine
expect_partner "devices: nearest mine $mine " 10
shot pair-mine-before
mark
pmark
pcmd device explode mine
expect_partner "devices: $mine [A-Za-z]+ changed here \\([a-z]+, [a-z+]*exploded[a-z+]*, value -?[0-9]+\\): asked of the host" 10
expect "devices: player [0-9]+ operated $mine" 10
# From the partner's puppet: its kills and its crime are the partner's.
expect "devices: $mine [A-Za-z]+ set off by player [0-9]+.s puppet" 5
expect "devices: $mine [A-Za-z]+ after player [0-9]+.s request: [a-z]+, [a-z+]*exploded" 10
pause 2 # settle: the screenshot shows the blast
shot pair-mine-blast
compare devices "$mine"
# The cars it dented: each shared car whose dents changed on either game
# (on our list and the partner's, ours on one and a proxy on the other),
# "!" before one whose two games differ; one dented on a single game's
# list only is said ("alone"). Asked again for up to 9 s while two differ
# (the owner's word on its way).
# shellcheck disable=SC2016 # awk's own fields
dented() {
  local program
  program='function abs(v) { return v < 0 ? -v : v }'
  program+=' NF < 6 { next } $1 == "b1" { b1[$2] = $4 } $1 == "b2" { b2[$2] = $4 }'
  program+=' $1 == "a1" { k1[$2] = $3; d1[$2] = $4; p1[$2] = $5; w1[$2] = $6 }'
  program+=' $1 == "a2" { k2[$2] = $3; d2[$2] = $4; p2[$2] = $5; w2[$2] = $6 }'
  program+=' END { for (id in k1) { c1 = abs(d1[id] - ((id in b1) ? b1[id] : 0)) > 0.001;'
  program+=' if (!(id in k2)) { if (c1) printf "alone %s ours-game %s %s/%s/%s\n", id, k1[id], d1[id], p1[id], w1[id]; continue }'
  program+=' c2 = abs(d2[id] - ((id in b2) ? b2[id] : 0)) > 0.001; if (k1[id] == k2[id] || !(c1 || c2)) continue;'
  program+=' bad = abs(d1[id] - d2[id]) >= 0.1 || p1[id] != p2[id] || w1[id] != w2[id];'
  program+=' printf "%s%s %s here %s/%s/%s, partner %s/%s/%s\n", bad ? "!" : "", id, k1[id], d1[id], p1[id], w1[id], d2[id], p2[id], w2[id] }'
  program+=' for (id in k2) if (!(id in k1) && abs(d2[id] - ((id in b2) ? b2[id] : 0)) > 0.001)'
  program+=' printf "alone %s partner-game %s %s/%s/%s\n", id, k2[id], d2[id], p2[id], w2[id] }'
  {
    awk -v t=b1 '{ print t, $0 }' <<<"$before_ours"
    awk -v t=b2 '{ print t, $0 }' <<<"$before_theirs"
    awk -v t=a1 '{ print t, $0 }' <<<"$lists_ours"
    awk -v t=a2 '{ print t, $0 }' <<<"$lists_theirs"
  } | awk "$program"
}
pause 4 # settle: time-based: the blast and the cars' contacts are over (the dents come with each)
for round in 1 2 3; do
  lists
  cars=$(dented)
  grep -q '^!' <<<"$cars" || break
  [ "$round" = 3 ] || pause 3
done
alone=$(grep '^alone ' <<<"$cars" | tr '\n' ';' || true)
[ -z "$alone" ] || note "dented on one game's list only (id, game, ours|proxy, dents/parts/wreck): $alone"
both=$(grep -v '^alone ' <<<"$cars" | grep . || true)
if [ -z "$both" ]; then
  note "no shared car dented by the blast ($(grep -c . <<<"$lists_ours" || true) car(s) on our list): nothing to compare"
else
  note "dented (id ours|proxy here, dents/parts/wreck here and on the partner's): $(tr '\n' ';' <<<"$both")"
  differ=$(grep '^!' <<<"$both" | tr '\n' ';' || true)
  [ -z "$differ" ] || fail "a car dented by the blast not the same on both games (dents within 0.1, parts off, wreck): $differ"
fi
# Gone on both: neither game finds it whole any more.
mark
pmark
cmd device near mine
expect 'devices: (nearest mine [0-9a-f]+ |no mine within)' 10
reject "nearest mine $mine "
pcmd device near mine
expect_partner 'devices: (nearest mine [0-9a-f]+ |no mine within)' 10
reject_partner "nearest mine $mine "
reject 'watchdog: game thread silent'
