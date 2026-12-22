# Two games: a car of ours dented by a mine's blast shows the same dents, parts off and wreck on the partner's copy
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# The impact is one shown to dent cars on both games: a placed mine's
# blast (pair-devices-mine dented two cars of ours, 7.85 and 5.07, the same
# on the partner's copies, 2026-12-21). Our own pushes never dented one: a
# shove slid a car 11.7 m on its wheels, one lifted to be dropped hung
# where it was put (16777536, 16777713, 2026-12-21). Where: DEVICES_AT, or
# Dogtown's traps (find_spot mine 10 40, as pair-devices-mine). An
# ordinary parked car of ours within 100 m (never a lane car: the traffic
# holds those on their rails; never a truck or a bike: a Barghest container
# truck 3 m from the blast took no dent, no engine report at all,
# 2026-12-22) is put 3 m from the mine, our V back where it stood, and the
# mine goes up: the game dents the car its own way.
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
cmd where
expect 'where: [-0-9.]+ ' 5
read -r x y z < <(since | grep -oE 'where: [-0-9.]+ [-0-9.]+ [-0-9.]+' | tail -1 | awk '{ print $2, $3, $4 }')
pat "$(awk -v x="$x" 'BEGIN { print x + 1.0 }') $y $z"
pause 5 # settle: the street here shared with the partner before a car is put by the mine (no line says so)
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
mark
pmark
await_report 13 'street list: [0-9]+ vehicle\(s\)' street list
await_preport 13 'street list: [0-9]+ vehicle\(s\)' street list
twice=$(since | twins)
[ -z "$twice" ] || fail "a car at one spot not one body on our game (ours/the partner's, one record within 2.5 m): $twice"
twice=$(psince | twins)
[ -z "$twice" ] || fail "a car at one spot not one body on the partner's game (its/ours, one record within 2.5 m): $twice"
mark
pmark
cmd device near mine
expect 'devices: nearest mine [0-9a-f]+ [A-Za-z]+ at ' 10
mine=$(since | grep -oE 'nearest mine [0-9a-f]+' | tail -1 | cut -d' ' -f3)
# The car's place: 3 m from the mine, on our side of it (our V never walks
# into its trigger).
read -r mx my mz < <(since | grep -oE "nearest mine $mine .*; at \\([-0-9.]+, [-0-9.]+, [-0-9.]+\\)" | tail -1 | sed -E 's/.*; at \(([-0-9.]+), ([-0-9.]+), ([-0-9.]+)\)/\1 \2 \3/')
read -r gx gy gz < <(awk -v mx="$mx" -v my="$my" -v mz="$mz" -v x="$x" -v y="$y" 'BEGIN { dx = x - mx; dy = y - my; d = sqrt(dx * dx + dy * dy); if (d < 0.1) d = 0.1; printf "%.2f %.2f %.2f", mx + 3 * dx / d, my + 3 * dy / d, mz + 0.1 }')
mark
cmd street park 100 "$gx" "$gy" "$gz"
expect 'street park: car [0-9]+ .*: put there' 10
car=$(since | grep -oE 'street park: car [0-9]+' | tail -1 | awk '{ print $4 }')
note "the mine $mine, car $car put at $gx $gy $gz"
pause 2 # settle: the car at rest by the mine and its new place said to the partner
mark
pmark
cmd device explode mine
# (One the car set off itself is no mine any more: blown all the same.)
expect "devices: (explode $mine |no mine within)" 10
pause 6 # settle: time-based: the blast and the car's contacts are over (the dents come with each)
gone=$(since | grep -oE "street: vehicle $car \S+ no longer shared: .*" | tail -1 || true)
[ -z "$gone" ] || fail "car $car left the share after the blast (${gone##*shared: })"
row() { grep -oE "street list: $car (ours|proxy) .* wreck [01] .* dents \S+ parts [0-9]+" | tail -1; }
dents() { sed -E 's/.* dents (\S+) parts ([0-9]+)/\1 \2/'; }
wreck() { sed -E 's/.* wreck ([01]) .*/\1/'; }
await_report 13 "street list: $car ours .* dents [0-9.]+ parts" street list
await_preport 13 "street list: $car proxy .* dents [0-9.]+ parts" street list
ours=$(since | row)
theirs=$(psince | row)
read -r mine mineparts < <(dents <<<"$ours")
read -r their theirparts < <(dents <<<"$theirs")
# The engine's own reports, raw: none means the blast deformed nothing.
reports=$(since | grep -c 'wheels: grid report of vehicle' || true)
note "engine grid reports since the blast: $reports; the last: $(since | grep -oE 'wheels: grid report of vehicle .*' | tail -1)"
# None on our game is the game's: its blast deformed nothing (no engine
# report), no dent for the partner to show; said as such.
awk -v a="$mine" 'BEGIN { exit !(a > 0.1) }' || fail "the blast dented car $car not at all on our game ($(since | grep -oE "street park: car $car \S+" | tail -1 | awk '{ print $5 }'), $reports engine grid report(s)): nothing to compare on the partner's"
gap=$(awk -v a="$mine" -v b="$their" 'BEGIN { d = a - b; printf "%.3f", d < 0 ? -d : d }')
expect_value "$gap" '<' 0.1
expect_value "$theirparts" = "$mineparts"
expect_value "$(wreck <<<"$theirs")" = "$(wreck <<<"$ours")"
note "dents: car $car, ours $mine ($mineparts parts off, wreck $(wreck <<<"$ours")), the partner's $their ($theirparts, wreck $(wreck <<<"$theirs"))"
shotpair proof-dents
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
