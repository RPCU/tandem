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
# gangers_near: the gangers within 50 m of the V whose `npc list` is on stdin,
# one line each.
# shellcheck disable=SC2016 # awk's own fields
gangers_near() {
  awk '{ for (i = 1; i <= NF; i++) if ($i == "at") { x = $(i + 1); y = $(i + 2) } }
    /npc list: our V at / { vx = x; vy = y; v = 1; next }
    /npc list: .*kab_tyger_claws_biker1_ranged1_saratoga_ma at / && v && (x - vx) ^ 2 + (y - vy) ^ 2 < 2500 { print }'
}
gone=0
for round in $(seq 1 "$rounds"); do
  pmark
  expect_partner "shots: npc [0-9]+.s shot at us fired from its proxy" 45
  pmark
  pat niwaki-plaza
  # (The count alone: the street's bodies come and go all the time, "0
  # waiting" may never be said.)
  start=$SECONDS
  now=$(deleted)
  while [ "${now:-0}" -le "$gone" ] && ((SECONDS - start < 30)); do
    pause 1
    now=$(deleted)
  done
  [ "${now:-0}" -gt "$gone" ] || fail "round $round: no copy was deleted as the partner left ($gone, then ${now:-none})"
  gone=$now
  note "round $round: $(psince | grep -oE 'bodies: .*' | tail -1)"
  pat "$near"
done
# Our own gangers deleted while they fire, and their copies with them.
# The bodies judged on the partner's game are their copies' alone: its street
# gives others all the time, and one of those stood for them here until
# 2026-12-24 (5 and 6 bodies judged, 4 of ours and the street's). Told by
# their numbers: the list's, then the body last made for it (the partner is
# just back: until all four are there).
copies=''
start=$SECONDS
while [ "$(wc -w <<<"$copies")" -lt 4 ] && ((SECONDS - start < 45)); do
  pcmd npc list
  pause 2 # settle: the list said, a copy more made
  copies=''
  for npc in $(psince | gangers_near | sed -nE 's/.*npc list: ([0-9]+) proxy .*/\1/p' | sort -u); do
    body=$(psince | sed -nE "s/.*puppet for player $((npc + 65536)) is entity ([0-9a-f]+).*/\1/p" | tail -1)
    [ -n "$body" ] && copies+=" $((16#$body))"
  done
done
[ "$(wc -w <<<"$copies")" = 4 ] || fail "the partner's game shows $(wc -w <<<"$copies") of our 4 gangers:$copies"
pmark
expect_partner "shots: npc [0-9]+.s shot at us fired from its proxy" 45
# Each body waits 8 s first (in play a frame or two: no time to look): hidden
# meanwhile, then gone. The partner's game is told once ours is gone: its
# copies are hidden 8.0 to 8.1 s after ours (11:37, 19:43: a wait of 8 s here
# passed on a street body alone), then wait their own 8 s.
cmd npc bodies hold 8
pcmd npc bodies hold 8
mark
pmark
cmd npc hostile clear
expect 'npc hostile clear: [1-9][0-9]* test NPC\(s\) deleted' 5
expect 'bodies: [0-9]+ out of sight while it waits' 5
pause 1                    # settle: each of them hidden, the frame after drawn
shot pair-armed-leave-wait # no ganger, no gun, though the four still wait
hidden_of() { grep -oE 'bodies: [0-9]+ out of sight while it waits' <<<"$1" | grep -oE '[0-9]+' | sort -u; }
ours=$(hidden_of "$(since)")
theirs=${copies# }
for body in $theirs; do
  expect_partner "bodies: $body out of sight while it waits" 15
done
pause 1 # settle: each of them hidden, the frame after drawn
pshot pair-armed-leave-wait-partner
# None fires on from where nobody is seen: the last shots at the partner's V
# were on their way a second ago.
fired() { psince | grep -cE "shots: npc [0-9]+.s shot at us fired from its proxy" || true; }
fired_before=$(fired)
# all_gone NAME LOG-FUNCTION IDS: each of these bodies gone, within the hold
# and what a scene may take (30 s in all).
hidden=0
all_gone() {
  local id left start=$SECONDS
  [ -n "$3" ] || fail "$1: no body was hidden while it waited"
  while :; do
    left=''
    for id in $3; do
      "$2" | has -E "bodies: $id gone, out of sight for" || left+=" $id"
    done
    [ -n "$left" ] || break
    ((SECONDS - start < 30)) || fail "$1: hidden and not gone after 30 s:$left"
    pause 1
  done
  hidden=$((hidden + $(wc -w <<<"$3")))
  note "$1: $(wc -w <<<"$3") bodies hidden while they waited (the scenario's hold, 8 s), all gone"
}
all_gone "our game" since "$ours"
all_gone "the partner's game" psince "$theirs"
cmd npc bodies hold 0
pcmd npc bodies hold 0
note "ours: $(since | grep -oE 'bodies: [0-9]+ of ours deleted.*' | tail -1)"
note "the partner's: $(psince | grep -oE 'bodies: [0-9]+ of ours deleted.*' | tail -1)"
[ "$(fired)" = "$fired_before" ] || fail "a body that waits fires on: $(($(fired) - fired_before)) shot(s) at the partner's V after it was hidden"
note "shots of waiting bodies dropped: $(since | grep -c 'fires on its way out' || true) in our game, $(psince | grep -c 'fires on its way out' || true) in the partner's"
happened "$hidden" 'armed bodies waiting to be deleted, on both games'
# None left standing: no body of a ganger in either game's list within 50 m of
# its V, where ours fought. (Six of the world's own people stand 78 m off, at
# -843 1922, two of them of the same record: 2026-12-24.)
mark
pmark
cmd npc list
pcmd npc list
expect 'npc list: [0-9]+ ours, ' 5
expect_partner 'npc list: [0-9]+ ours, ' 5
left=$(since | gangers_near | head -1)
[ -z "$left" ] || fail "a ganger still stands in our game: ${left##*npc list: }"
left=$(psince | gangers_near | head -1)
[ -z "$left" ] || fail "a ganger still stands in the partner's game: ${left##*npc list: }"
pause 20 # settle: a game that goes down after a deletion does so within seconds (2026-12-24: under one)
query alive players
pquery palive players
cmd god off
pcmd god off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
