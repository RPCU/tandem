# Two games, real gangers: the host's hostiles pick the guest's V (its puppet) as their target and attack it, guns then melee; on the guest the copies fire at its own V and its health drops; both screens show the same NPC facing the same V; then the reverse, gangers the guest's game runs (regions) attacking the host's V
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# needs two games
# To look at (the shots, taken at one moment on both games, each V turned
# to its nearest hostile): pair-combat-guns and pair-combat-melee, the
# host's gangers on the partner's V; pair-combat-reverse, the partner's
# gangers on our V.
# Not what this tests, and open (degradations.md): a hit the game's hit
# reaction lets pass (its pacing, two bullets in one frame) is shown on the
# puppet as its own twitch; once in a fight of dozens (2026-11-28).
allow_fallback "hit shown by twitch"
ensure host
partner_join
cmd god on
# The two Vs 7 m apart, the gangers to the side of the one they attack:
# from them the other V is some 60° off, so whom they face is told.
pat "$(spot test-field | awk '{ print $1 + 7, $2, $3, $4 }')"
pause 3 # settle: the partner's puppet at its new spot on ours before the gangers spawn beside it; no line shows it
# ONLY=3: the reverse alone (a diagnosis run).
if [ "${ONLY:-}" != 3 ]; then
  # ---- (1) the host's gangers, guns, on the partner ----
  # Its health before; whom they face is read on their first shots (two
  # gunners put a V down in four seconds, and a downed V is nobody's target).
  pquery before health points
  mark
  pmark
  cmd npc threats spawn puppets side
  expect 'threats: 2 hostiles .*by player [0-9]+.s puppet' 10
  # (a) On our game: the puppet is their top threat and their combat target.
  expect "npc hostile: combat target player [0-9]+'s puppet" 20
  cmd npc threats
  expect 'threats: npc [0-9]+ top player [0-9]+ ' 10
  # (b) On the partner: the copies fire at its own V.
  expect_partner 'shots: npc [0-9]+.s shot at us fired from its proxy' 20
  # (c) At that moment, on both games: whom they fight is the same V (on
  # ours both name the puppet their top threat; on the partner's both
  # copies fire at its own V). Their bodies' yaw to each V is noted (a
  # strafing gunner turns away from its target as it moves), and the
  # screenshot pair shows it.
  cmd npc threats
  # (Each count read again until it holds: 1 s, then 3 s at most.)
  for _ in $(seq 1 10); do
    [ "$(since | grep -cE 'threats: npc [0-9]+ top player [0-9]+ ')" -lt 3 ] || break
    sleep 0.1
  done
  [ "$(since | grep -cE 'threats: npc [0-9]+ top player [0-9]+ ')" -ge 3 ] || fail "both gangers do not hold the partner's puppet as their top threat"
  for _ in $(seq 1 30); do
    [ "$(psince | grep -oE 'shots: npc [0-9]+.s shot at us fired from its proxy' | sort -u | wc -l)" -lt 2 ] || break
    sleep 0.1
  done
  [ "$(psince | grep -oE 'shots: npc [0-9]+.s shot at us fired from its proxy' | sort -u | wc -l)" -ge 2 ] || fail "not both copies fired at the partner's own V"
  cmd npc threats facing
  pcmd npc threats facing
  expect 'threats: facing done, ' 12
  expect_partner 'threats: facing done, ' 12
  note "facing, ours: $(since | grep -E 'threats: facing' | tail -3 | sed 's/.*threats: //' | tr '\n' '|')"
  note "facing, partner's: $(psince | grep -E 'threats: facing' | tail -3 | sed 's/.*threats: //' | tr '\n' '|')"
  cmd npc threats look
  pcmd npc threats look
  pause 1 # settle: the screenshots show each V turned to its nearest hostile
  shotpair pair-combat-guns
  # (b) The hits land: its health drops.
  expect_partner 'shots: npc [0-9]+.s shot hit our V' 20
  pquery after health points
  expect_changed "$before" "$after" down
  # Up again: a V with another player near goes down instead of dying
  # (revive.md, god mode or not).
  cmd npc hostile clear
  pcmd revive fresh
  pcmd god heal
  # (A V down twice is out, and an out V wakes at a clinic: back here.)
  pat "$(spot test-field | awk '{ print $1 + 7, $2, $3, $4 }')"
  pause 3 # settle: the partner's revive and heal taken, its puppet at its spot on ours, before its health is read; no line shows them
  # ---- (2) the same in melee ----
  pquery before health points
  mark
  pmark
  cmd npc threats spawn puppets side Character.rcr_sixthstreet_hooligan_melee1_knife_wa
  expect 'threats: 2 hostiles .*by player [0-9]+.s puppet' 10
  expect "npc hostile: combat target player [0-9]+'s puppet" 20
  # As they close in (two knife hits put a V down): both games, one moment;
  # on ours they are hostile to our V's copy, as they are to its puppet there:
  # by the owner's word on its attitude (NpcAttitude, #517), or, before that
  # word, when the proxy targets our V.
  expect_partner '(attitudes: proxy [0-9]+ to our V 2 \(its owner.s word\)|npc anims: proxy [0-9]+ fights our V on its owner.s game: hostile to our V here too)' 15
  cmd npc threats facing
  pcmd npc threats facing
  expect 'threats: facing done, ' 12
  expect_partner 'threats: facing done, ' 12
  note "facing, ours: $(since | grep -E 'threats: facing' | tail -3 | sed 's/.*threats: //' | tr '\n' '|')"
  note "facing, partner's: $(psince | grep -E 'threats: facing' | tail -3 | sed 's/.*threats: //' | tr '\n' '|')"
  cmd npc threats look
  pcmd npc threats look
  shotpair pair-combat-melee
  expect_partner 'combat: npc hit applied to our V: [0-9.]+ damage' 30
  pquery after health points
  expect_changed "$before" "$after" down
  cmd npc hostile clear
  pcmd revive fresh
  pcmd god heal
  # (A V down twice is out, and an out V wakes at a clinic: back here.)
  pat "$(spot test-field | awk '{ print $1 + 7, $2, $3, $4 }')"
  pause 3 # settle: the partner's revive and heal taken before the reverse; no line shows them
fi
# ---- (3) the reverse: the partner's game runs its gangers (regions), on our V ----
# A guest's new NPC inside the host's region is held back (regions.md, the
# overlap): the partner 80 m off, alone in its region, spawns two gangers
# (12 m ahead of its V, hostile to the puppets only); they stay its own
# when our V then comes 4 m from it.
cmd god off
pat "$(spot test-field | awk '{ print $1 + 80, $2, $3, $4 }')"
pause 3 # settle: the partner alone in its own region 80 m off (regions.md) before it spawns; no line shows it
pmark
pcmd npc hostile puppets
pcmd npc hostile puppets
expect_partner 'npc hostile: .* spawning \(true\)' 10
pause 3 # settle: the partner's gangers its own (spawned, known to the session) before our V comes near; no line shows it
at "$(spot test-field | awk '{ print $1 + 84, $2, $3, $4 }')"
query before health points
mark
expect_partner "npc hostile: combat target player [0-9]+'s puppet" 20
# They take cover first, and fire from it (9 s, 2026-11-28; up to 66 m off).
expect 'shots: npc [0-9]+.s shot at us fired from its proxy' 45
# (c) The same V on both games: its gangers hold our puppet their top
# threat there (the one that stands clear: both spawn on one spot); their
# copies fire at our V here, the shot ours to decide.
# (Their combat target, said above, is the owner's proof: its threats
# report counts NPCs within 60 m of its own V only, and they run from it.)
pcmd npc threats
expect_partner 'threats: puppets weighed as .* NPC\(s\) we run with hostile threats' 13
note "partner's threats: $(psince | grep -E 'threats: (npc|puppets)' | tail -2 | sed 's/.*threats: //' | tr '\n' '|')"
# (Both spawn on one spot, 12 m ahead of the partner's V: one stands in
# the other's line, and only the first may fire at all.)
[ "$(since | grep -oE 'shots: npc [0-9]+.s shot at us fired from its proxy' | sort -u | wc -l)" -ge 1 ] || fail "no copy fired at our V"
expect_partner "shots: npc [0-9]+'s shots at player [0-9]+ are fired and decided on their game" 5
cmd npc threats facing
pcmd npc threats facing
expect 'threats: facing done, ' 12
expect_partner 'threats: facing done, ' 12
note "facing, ours: $(since | grep -E 'threats: facing' | tail -3 | sed 's/.*threats: //' | tr '\n' '|')"
note "facing, partner's: $(psince | grep -E 'threats: facing' | tail -3 | sed 's/.*threats: //' | tr '\n' '|')"
cmd npc threats look
pcmd npc threats look
pause 1 # settle: the screenshots show each V turned to its nearest hostile
shotpair pair-combat-reverse
expect 'shots: npc [0-9]+.s shot hit our V' 20
query after health points
expect_changed "$before" "$after" down
cmd god on
pcmd npc hostile clear
cmd revive fresh
cmd god heal
pause 2 # settle: the partner's gangers cleared and our V healed before god off; no line shows the clear
cmd god off
pcmd god off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
