# Two games, a probe (story-coop.md, plan 11): a quest's "unseen" condition against a guest's detection. A quest tells "unseen" by a combat state (research story.md §13.396): our V's (isPlayer, the default) or a named NPC's. The partner (a guest) shoots a neutral NPC of our world (the host's): its combat state and our V's, as our game holds them, are recorded
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# A probe: it fails only when a state cannot be read; what it measured is
# its notes (calm or combat, each), for the research section's tag.
allow_fallback "hit shown by twitch"
ensure host
partner_join
pat "$(spot test-field | awk '{ print $1 + 7, $2, $3, $4 }')"
pause 3 # settle: the partner's puppet at its new spot on ours before the hooligan spawns; no line shows it
mark
pmark
# A 6th Street hooligan: neutral to both Vs at the test field (pair-aggro).
cmd npc spawn 1 Character.rcr_sixthstreet_hooligan_melee1_knife_wa
expect 'npc spawn: 1 gangers ahead' 5
pause 5 # settle: the hooligan stands, nobody fights; no line shows it
query before combat
[ -n "$before" ] || fail "our V's combat state was not answered"
note "our V before: $before"
pcmd test give Items.Preset_Lexington_Default
expect_partner 'test give: Items.Preset_Lexington_Default given \(.*\), drawn' 10
pause 5 # settle: a weapon's first draw plays its long equip animation, no shot fires in it (pair-aggro)
mkdir -p "$out"
pgame pilot run tools/pilot/routines/shoot-nearest.pilot >"$out/pilot-partner.log" 2>&1 || note "partner pilot: $(tail -2 "$out/pilot-partner.log" | tr '\n' ' ')"
await_report 18 'threats: npc [0-9]+ top player [0-9]+ ' npc threats
npc=$(since | sed -n 's/.*threats: npc \([0-9]*\) top player [0-9]* .*/\1/p' | tail -1)
[ -n "$npc" ] || fail "the NPC the partner shot is not in our threats' report"
query fought npc "$npc" combat
[ -n "$fought" ] || fail "the NPC's combat state was not answered"
query after combat
[ -n "$after" ] || fail "our V's combat state was not answered"
# The measurement: a named NPC's condition fires on the guest's detection
# when it reads combat; one on our V only when our V reads combat too.
note "the NPC the guest shot: $fought; our V (7 m off, not seen): $after"
cmd npc spawn clear
expect 'npc spawn clear: [0-9]+ test body\(ies\) deleted' 5
