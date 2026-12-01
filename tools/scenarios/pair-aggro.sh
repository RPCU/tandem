# Two games, whom enemies fight: a neutral ganger of the host's world the guest shoots first turns on the guest, not on the host; hostiles between both Vs share their targets over a fight (the counts of each V as their top threat)
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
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
since | grep -qE 'threats: npc [0-9]+ top ' && fail "the hooligan fights before anyone attacks it"
# A gun in the partner's V's hands, the one the pilot's `equip weapon` draws
# again (the last used): its save's was a melee weapon, three swings 7 m
# from the hooligan that never provoked it (2026-12-01).
pcmd test give Items.Preset_Lexington_Default
expect_partner 'test give: Items.Preset_Lexington_Default given \(.*\), drawn' 10
mkdir -p "$out"
pgame pilot run tools/pilot/routines/shoot-nearest.pilot >"$out/pilot-partner.log" 2>&1 || note "partner pilot: $(tail -2 "$out/pilot-partner.log" | tr '\n' ' ')"
await_report 18 'threats: npc [0-9]+ top player [0-9]+ ' npc threats
since | grep -E 'threats: npc [0-9]+ top our V' && fail "the ganger the guest shot fights our V"
note "$(since | grep -E 'threats: npc ' | tail -2 | sed 's/.*threats: //' | tr '\n' '|')"
cmd npc hostile clear
pcmd revive fresh
pause 3 # settle: the hooligan cleared and the partner up before the hostiles; no line shows the clear
# ---- both Vs present: the targets shared ----
mark
cmd npc hostile
cmd npc hostile
cmd npc hostile
expect 'npc hostile: .* spawning \(true\)' 10
pause 5 # settle: the measured 36 s start once the hostiles have engaged (time-based)
for _ in $(seq 1 12); do
  cmd npc threats
  pause 3 # settle: the reports' pace over the 36 s measured (time-based)
done
ours=$(since | grep -cE 'threats: npc [0-9]+ top our V' || true)
theirs=$(since | grep -cE 'threats: npc [0-9]+ top player [0-9]+ ' || true)
note "over 36 s, their top threat: our V $ours times, the partner's V $theirs times"
[ "$ours" -gt 0 ] && [ "$theirs" -gt 0 ] || fail "the hostiles did not share their targets (our V $ours, the partner's $theirs)"
cmd npc hostile clear
cmd revive fresh
pcmd revive fresh
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
