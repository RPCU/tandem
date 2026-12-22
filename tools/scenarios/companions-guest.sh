# As the host, our V's follower sees the guest's puppet as an ally, and takes on the NPC the guest fights: the companion's rally for a guest
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# combat-coverage.md ("Companions and allies": a puppet has V's attitudes,
# so a companion never targets it; an NPC a guest hits becomes a threat to
# every companion hostile to it, TandemReactions.RallyCompanions). The
# follower is a test NPC made our V's (test follower: the game's own
# AIFollowerRole), made hostile to the foe as a companion is to our V's
# enemies; the foe is hostile to the puppets only, not to our V, so our V
# is in no fight of its own. The mock guest hits only the foe.
# To look at: the follower turning on the foe the guest fights.
ensure host
foe=Character.kab_tyger_claws_biker1_ranged1_saratoga_ma
cmd god on
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female --hit-npcs 3 --hit-record "$foe" --strike poise
expect 'joined \(player [0-9]+' 20
expect 'puppet [0-9]+: controller handed to the engine' 40
# The follower: a 6th Street ganger 6 m ahead, made our V's.
cmd npc spawn 1 Character.rcr_sixthstreet_hooligan_melee1_knife_wa
expect 'npc spawn: 1 gangers ahead' 10
pause 4 # settle: the ganger in the world before it is made a follower (no line shows it)
cmd test follower
expect 'test follower: npc [0-9]+ \(Character\.rcr_sixthstreet_hooligan_melee1_knife_wa\) follows our V \(its follower role set\)' 10
mark
await_report 12 "test follower: npc [0-9]+ \\(Character\\.rcr_sixthstreet_hooligan_melee1_knife_wa\\) companion true, to our V friendly, to player [0-9]+'s puppet (friendly|neutral), combat target none" test follower report
# The foe 12 m ahead, hostile to the puppets only.
cmd npc hostile puppets
expect 'npc hostile: .* spawning \(true\)' 10
expect 'npc hostile: now hostile' 13
cmd test follower foe
expect 'test follower: 1 follower\(s\) hostile to 1 other test NPC\(s\)' 10
# The guest hits the foe: our companion takes it on.
expect_peer 'hit npc [0-9]+ \(poise\)' 30
expect 'reactions: companion [0-9]+ takes on [0-9]+, who fights player [0-9]+.s V' 15
pause 4 # settle: the companion must not turn on the guest's puppet in this window
mark
cmd test follower report
expect "test follower: npc [0-9]+ \\(Character\\.rcr_sixthstreet_hooligan_melee1_knife_wa\\) companion true, to our V friendly, to player [0-9]+'s puppet (friendly|neutral), combat target npc [0-9]+ \\(Character\\.kab_tyger_claws_biker1_ranged1_saratoga_ma\\)" 10
shot companions-guest
# Never the guest: not hostile to its puppet, never its target.
reject "test follower: .* to player [0-9]+'s puppet hostile"
reject "test follower: .* combat target player"
pkill -x tandem-peer
cmd npc hostile clear
cmd god off
reject 'watchdog: game thread silent'
