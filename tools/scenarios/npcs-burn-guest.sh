# As a guest of a replayed host whose NPC's incendiary grenade hits our V once: the fire it leaves on our V goes on taking health after the blast, as it does alone, and ends
# shellcheck shell=bash disable=SC2317,SC2154
# The mock host's NPC names the game's own grenade
# (Attacks.IncendiaryGrenade), whose record sets who it hits on fire. The
# ticks have our proxy of that NPC as their instigator.
ensure join
# Never down: what is read is the health the ticks take.
cmd god immortal
expect 'god immortal: immortal true' 5
cmd god heal
expect 'god heal: health full' 10
query before health points
mark
host_world recordings/npcs.rec --mode idle --body female --hit-you 25 --hit-you-kind fire
expect 'in the session as player' 30
expect_peer 'npc [0-9]+ hit player [0-9]+ for 30 physical \(fire\)' 40
expect 'combat: npc hit applied to our V: [0-9.]+ damage, health [0-9.]+ -> [0-9.]+' 10
# Our V's health right after the blast, then the lowest it had while it burns.
query blast health
pause 10 # settle: time-based: the fire's ticks, over before the next grenade
query burnt health low
note "health $before points, then $blast % after the blast, $burnt % at the lowest while it burnt; ticks dropped: $(since | grep -acE "own hit dropped .*: on our V" || true), taken: $(since | grep -acE "npc [0-9]+'s effect on our V ticks" || true)"
expect_value "$burnt" '<' "$blast"
expect "combat: npc [0-9]+'s effect on our V ticks: [0-9.]+ damage" 5
reject 'combat: attack .* unknown here'
cmd god off
reject 'watchdog: game thread silent'
