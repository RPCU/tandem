# Two games, whom enemies fight: a neutral ganger of the host's world the guest shoots first turns on the guest; hostiles between both Vs: the one our V shoots turns on it, the rest keep the partner (the counts of each V as their top threat)
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# The rest of the aggro check: pair-combat-target (a guest alone, the host's
# gangers on it and the reverse), pair-police (stars on a guest),
# pair-turret (a sentry), pair-devices-camera.
allow_fallback "hit shown by twitch"
ensure host
partner_join
pat "$(spot test-field | awk '{ print $1 + 7, $2, $3, $4 }')"
pause 3 # settle: the partner's puppet at its new spot on ours before the hooligan spawns; no line shows it
# ---- a guest that attacks first ----
mark
pmark
# A 6th Street hooligan: neutral to both Vs at the test field (a Tyger Claw
# there fights our V on sight, 2026-11-28).
cmd npc spawn 1 Character.rcr_sixthstreet_hooligan_melee1_knife_wa
expect 'npc spawn: 1 gangers ahead' 5
pause 5 # settle: the hooligan must not start a fight in this window (the check below)
# Not in combat with anyone before the shot.
cmd npc threats
# Its report answered (all of it written with its first line) before it is read.
expect 'threats: puppets weighed as .* NPC\(s\) we run with hostile threats' 12
synced
since | has -E 'threats: npc [0-9]+ top ' && fail "the hooligan fights before anyone attacks it"
# A gun in the partner's V's hands, the one the pilot's `equip weapon` draws
# again (the last used): its save's was a melee weapon, three swings 7 m
# from the hooligan that never provoked it (2026-12-01).
pcmd test give Items.Preset_Lexington_Default
expect_partner 'test give: Items.Preset_Lexington_Default given \(.*\), drawn' 10
pause 5 # settle: a weapon's first draw plays its long equip animation, no shot fires in it (the first shot 3.5 to 4.5 s after the give; three triggers within 4.2 s of it fired none, 04:39 and 06:50 2026-12-06)
mkdir -p "$out"
pgame pilot run tools/pilot/routines/shoot-nearest.pilot >"$out/pilot-partner.log" 2>&1 || note "partner pilot: $(tail -2 "$out/pilot-partner.log" | tr '\n' ' ')"
await_report 18 'threats: npc [0-9]+ top player [0-9]+ ' npc threats
# Our V, 13 m from it, is drawn in too (npcs.md, "Whom a provoked gang
# fights"): hostile, so it may weigh our V as well; the guest it was turned
# on by has to be one it fights (the report above).
note "$(since | grep -E 'threats: npc ' | tail -2 | sed 's/.*threats: //' | tr '\n' '|')"
cmd npc hostile clear
# The hooligan gone too ("npc hostile clear" leaves "npc spawn" bodies):
# fighting on 5.9 m from our V, it was our pilot's nearest hostile, struck
# instead of the hostiles 12 m off, and no hostile ever had our V as a
# threat (8f153088, 2026-12-06).
cmd npc spawn clear
expect 'npc spawn clear: [0-9]+ test body\(ies\) deleted' 5
pcmd revive fresh
# A gun in our V's hands, the one the pilot's `equip weapon` draws again
# (the last used): the save's last weapon was a melee one, its swings
# 5 m short of the hooligan (8f153088, 2026-12-06).
cmd test give Items.Preset_Lexington_Default
expect 'test give: Items.Preset_Lexington_Default given \(.*\), drawn' 10
pause 5 # settle: the hooligan cleared, the partner up and our gun's long first equip played before the hostiles (a draw's first shot 3.5 to 4.5 s after the give, as the partner's above)
# ---- both Vs present: the targets shared ----
# Vanilla's threat (its regular threat calculation, research
# §13.202) is the same sum for each V: distance, height, the current
# target's hysteresis, damage taken from it, visibility, cover. Two Vs that
# stand still are no reason to change target: in b32 every hostile kept the
# partner's V, its first (injected) target, 48 reports of 48. Our V fires at
# one: the damage term turns that one on our V, the rest keep the partner.
# (Hit, never down: three gangers no shot kills, on it for 36 s. All four
# passes kept from 2026-12-21 and 22 ended with our game "not playing".)
cmd god immortal
mark
cmd npc hostile
cmd npc hostile
cmd npc hostile
expect 'npc hostile: .* spawning \(true\)' 10
pause 2 # settle: the hostiles spawned before they are made immortal (no line before their first report)
cmd npc hostile immortal
expect 'npc hostile immortal: [1-9]' 5
pause 3 # settle: the measured 36 s start once the hostiles have engaged (time-based)
mkdir -p "$out"
$game pilot run tools/pilot/routines/shoot-hostile.pilot >"$out/pilot-ours.log" 2>&1 &
shooting=$!
for _ in $(seq 1 12); do
  cmd npc threats
  pause 3 # settle: the reports' pace over the 36 s measured (time-based)
done
wait "$shooting" || note "our pilot: $(grep -E 'FAIL|WARN' "$out/pilot-ours.log" | tail -2 | tr '\n' ' ')"
ours=$(since | grep -cE 'threats: npc [0-9]+ top our V' || true)
theirs=$(since | grep -cE 'threats: npc [0-9]+ top player [0-9]+ ' || true)
note "over 36 s, their top threat: our V $ours times, the partner's V $theirs times"
[ "$ours" -gt 0 ] && [ "$theirs" -gt 0 ] || fail "the hostiles did not share their targets (our V $ours, the partner's $theirs)"
cmd npc hostile clear
cmd revive fresh
cmd god heal
cmd god off
pcmd revive fresh
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
