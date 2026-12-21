# Two games: a car of ours dropped on its roof and dented by our game shows the same dents and parts off on the partner's copy
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# The host's cars round the test field are ours; the command takes an
# ordinary parked car of ours within 100 m (inside the 120 m sharing range:
# nobody at its wheel, standing; a driven one its AI righted and drove on,
# no dent, 2026-12-21; never one of the traffic's lanes: still and with no
# driver mounted, the traffic held it on its rails and despawned it with
# two others of its road, 2026-12-21), only one in our view (our V turns to it first: one
# thrown out of every view left our world and the share before it landed,
# 2026-12-21), and drops it on its roof from 3 m at 12 m/s: the game dents
# it its own way (a push sideways only shoved one 11.7 m on its wheels,
# dents 0, 2026-12-21).
ensure host
partner_join
pause 5 # settle: the test field's parked cars shared with the partner before one is thrown (no line says so)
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
# One out of our view turns our V to it first and is asked for again (one
# thrown out of every view left our world 5 s later, 16777544, 2026-12-21).
await_report 8 'street crash: car [0-9]+ .* in our view: dropped on its roof' street crash 100
car=$(since | grep -oE 'street crash: car [0-9]+ .* in our view: dropped on its roof' | tail -1 | awk '{ print $4 }')
pause 6 # settle: time-based: the car lands and comes to rest (the dents come with each contact)
gone=$(since | grep -oE "street: vehicle $car \S+ no longer shared: .*" | tail -1 || true)
[ -z "$gone" ] || fail "car $car left the share after its throw (${gone##*shared: }), on neither game's list: $(since | grep -oE 'street crash: car .*' | tail -1)"
dents() { grep -oE "street list: $car (ours|proxy) .* dents \S+ parts [0-9]+" | tail -1 | sed -E 's/.* dents (\S+) parts ([0-9]+)/\1 \2/'; }
await_report 13 "street list: $car ours .* dents [0-9.]+ parts" street list
await_preport 13 "street list: $car proxy .* dents [0-9.]+ parts" street list
read -r mine mineparts < <(since | dents)
read -r theirs theirparts < <(psince | dents)
# The engine's own reports, raw: none means no contact deformed it (the
# impact, a); reports with cells while the session keeps 0, our reading (b).
reports=$(since | grep -c 'wheels: grid report of vehicle' || true)
note "engine grid reports since the drop: $reports; the last: $(since | grep -oE 'wheels: grid report of vehicle .*' | tail -1)"
expect_value "$mine" '>' 0.1
gap=$(awk -v a="$mine" -v b="$theirs" 'BEGIN { d = a - b; printf "%.3f", d < 0 ? -d : d }')
expect_value "$gap" '<' 0.1
expect_value "$theirparts" = "$mineparts"
note "dents: car $car, ours $mine ($mineparts parts off), the partner's $theirs ($theirparts)"
shotpair proof-dents
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
