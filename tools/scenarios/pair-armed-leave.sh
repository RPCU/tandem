# Two games, armed people gone while they fire: four gangers of ours fire at the partner's V from their copies on its game; five times it leaves the area mid-fight and comes back, then ours are deleted mid-fight: each copy goes by its scene's leave, none by force, none left standing; one that waits is hidden
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# npcs.md, "Bodies taken away": a copy that fires is deleted as the two Vs
# part. A forced deletion (`body deleted late`) is a fallback nobody
# declares here: it fails the scenario by itself.
allow_fallback "hit shown by twitch"
rounds=${LEAVE_ROUNDS:-5}
ensure host
partner_join
cmd god on
pcmd god immortal
near="$(spot test-field | awk '{ print $1 + 7, $2, $3, $4 }')"
pat "$near"
mark
for _ in 1 2 3 4; do
  cmd npc hostile puppets
done
expect 'npc hostile: .* spawning \(true\)' 10
pause 2 # settle: the gangers spawned before they are made immortal (their report comes only every 5 s)
cmd npc hostile immortal
expect 'npc hostile immortal: [1-9]' 5
cmd npc hostile open
expect 'npc hostile open: [1-9][0-9]* of [1-9][0-9]* test NPC\(s\) use no cover' 5
# deleted: how many bodies the partner's game deleted, by its last count.
deleted() { psince | grep -oE 'bodies: [0-9]+ of ours deleted so far' | tail -1 | grep -oE '[0-9]+' || true; }
gone=0
for round in $(seq 1 "$rounds"); do
  pmark
  expect_partner "shots: npc [0-9]+.s shot at us fired from its proxy" 45
  pmark
  pat niwaki-plaza
  expect_partner 'bodies: [0-9]+ of ours deleted so far, .* 0 waiting' 30
  now=$(deleted)
  [ "$now" -gt "$gone" ] || fail "round $round: no copy was deleted as the partner left ($gone, then $now)"
  gone=$now
  note "round $round: $(psince | grep -oE 'bodies: .*' | tail -1)"
  pat "$near"
done
# Our own gangers deleted while they fire, and their copies with them.
pmark
expect_partner "shots: npc [0-9]+.s shot at us fired from its proxy" 45
# Each body waits 8 s first (in play a frame or two: no time to look): hidden
# on both games meanwhile (look at the picture: no ganger, no gun), then gone.
cmd npc bodies hold 8
pcmd npc bodies hold 8
mark
pmark
cmd npc hostile clear
expect 'npc hostile clear: [1-9][0-9]* test NPC\(s\) deleted' 5
expect 'bodies: [0-9]+ out of sight while it waits' 5
expect_partner 'bodies: [0-9]+ out of sight while it waits' 8
pause 1 # settle: each of them hidden, the frame after drawn
shotpair pair-armed-leave-wait
# None fires on from where nobody is seen: the last shots at the partner's V
# were on their way a second ago.
fired() { psince | grep -cE "shots: npc [0-9]+.s shot at us fired from its proxy" || true; }
fired_before=$(fired)
expect 'bodies: [0-9]+ of ours deleted so far, .* 0 waiting' 30
expect_partner 'bodies: [0-9]+ of ours deleted so far, .* 0 waiting' 30
note "ours: $(since | grep -oE 'bodies: [0-9]+ of ours deleted.*' | tail -1)"
[ "$(fired)" = "$fired_before" ] || fail "a body that waits fires on: $(($(fired) - fired_before)) shot(s) at the partner's V after it was hidden"
note "shots of waiting bodies dropped: $(since | grep -c 'fires on its way out' || true) in our game, $(psince | grep -c 'fires on its way out' || true) in the partner's"
pause 1 # settle: the ticks after the last deletion say each body gone
# hidden_all NAME LOG: every body hidden went.
hidden_all() {
  local hid gone_after
  hid=$(grep -cE 'bodies: [0-9]+ out of sight while it waits' <<<"$2" || true)
  gone_after=$(grep -cE 'bodies: [0-9]+ gone, out of sight for' <<<"$2" || true)
  [ "$hid" -gt 0 ] || fail "$1: no body was hidden while it waited"
  [ "$gone_after" = "$hid" ] || fail "$1: $hid bodies hidden, $gone_after gone"
  note "$1: $hid bodies hidden while they waited, all gone"
  hidden=$((hidden + hid))
}
hidden=0
hidden_all "our game" "$(since)"
hidden_all "the partner's game" "$(psince)"
happened "$hidden" 'armed bodies waiting to be deleted, on both games'
cmd npc bodies hold 0
pcmd npc bodies hold 0
# None left standing: no body of a ganger in either game's list.
mark
pmark
cmd npc list
pcmd npc list
expect 'npc list: [0-9]+ ours, ' 5
expect_partner 'npc list: [0-9]+ ours, ' 5
left=$(since | grep -aE 'npc list: .*kab_tyger_claws_biker1_ranged1_saratoga_ma at ' | head -1 || true)
[ -z "$left" ] || fail "a ganger still stands in our game: ${left##*npc list: }"
left=$(psince | grep -aE 'npc list: .*kab_tyger_claws_biker1_ranged1_saratoga_ma at ' | head -1 || true)
[ -z "$left" ] || fail "a ganger still stands in the partner's game: ${left##*npc list: }"
pause 20 # settle: a game that goes down after a deletion does so within seconds (2026-12-24: under one)
query alive players
pquery palive players
cmd god off
pcmd god off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
