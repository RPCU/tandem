# Two games: a car of ours thrown over and dented by our game shows the same dents and parts off on the partner's copy
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# The host's cars round the test field are ours; the command takes an
# ordinary parked car of ours within 100 m (inside the 120 m sharing range:
# nobody at its wheel, standing; a driven one its AI righted and drove on,
# no dent, 2026-12-21), one in our view first (one thrown out of every view
# left our world and the share before it landed, 2026-12-21), and throws it
# over: the game dents it its own way.
ensure host
partner_join
pause 5 # settle: the test field's parked cars shared with the partner before one is thrown (no line says so)
mark
pmark
cmd street crash 100
expect 'street crash: car [0-9]+ ' 5
car=$(since | grep -oE 'street crash: car [0-9]+' | tail -1 | awk '{ print $4 }')
pause 6 # settle: time-based: the car lands and comes to rest (the dents come with each contact)
gone=$(since | grep -oE "street: vehicle $car \S+ no longer shared: .*" | tail -1 || true)
[ -z "$gone" ] || fail "car $car left the share after its throw (${gone##*shared: }), on neither game's list: $(since | grep -oE 'street crash: car .*' | tail -1)"
dents() { grep -oE "street list: $car (ours|proxy) .* dents \S+ parts [0-9]+" | tail -1 | sed -E 's/.* dents (\S+) parts ([0-9]+)/\1 \2/'; }
await_report 13 "street list: $car ours .* dents [0-9.]+ parts" street list
await_preport 13 "street list: $car proxy .* dents [0-9.]+ parts" street list
read -r mine mineparts < <(since | dents)
read -r theirs theirparts < <(psince | dents)
expect_value "$mine" '>' 0.1
gap=$(awk -v a="$mine" -v b="$theirs" 'BEGIN { d = a - b; printf "%.3f", d < 0 ? -d : d }')
expect_value "$gap" '<' 0.1
expect_value "$theirparts" = "$mineparts"
note "dents: car $car, ours $mine ($mineparts parts off), the partner's $theirs ($theirparts)"
shotpair proof-dents
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
