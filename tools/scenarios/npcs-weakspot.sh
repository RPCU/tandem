# As a guest: our fire on a weak spot of a host NPC's proxy breaks it on our screen and goes to the NPC's owner, whose real weak spot takes the same share (a boss's phases move on its game)
# shellcheck shell=bash disable=SC2317
# WEAKSPOT_RECORD: a character with weak spots (default the Animals' boss, her
# tank on her back; its proxy, brain off, stands 20 m off). WEAKSPOT_SIDE:
# the side of the body the spot is on (behind, front).
# The hits are real bullets of the gun V draws (`npc weakspot shot`, one at
# each open weak spot: a built hit has no hit shapes and took nothing of
# one), from 3 m on the spot's side: until 2026-12-24 they came from 23 m
# and before the q113 Smasher, and stopped in his body ("combat: hit on
# proxy", which passes nothing here). The gun: V's last or first ranged
# weapon, else the game's stand-in pistol (a save whose last weapon was no
# gun drew none, 2026-11-21).
# To look at: V behind the boss, tracers going to the tank, which shows its
# damage.
side=${WEAKSPOT_SIDE:-behind}
ensure join
peer host --mode region --region-far 20 --region-walk-at -1 --region-npcs 1 \
  --region-record "${WEAKSPOT_RECORD:-Character.q110_animals_boss}" --region-immortal said
expect 'in the session as player' 30
expect 'regions: linked with player 1' 30
expect 'puppet [0-9]+: controller handed to the engine' 30
pause 3 # settle: the proxy's weak spots open (no line shows it)
cmd npc weakspot draw
expect 'npc weakspot: our V (draws its weapon|holds [^ ]+)' 5
cmd npc weakspot "$side"
expect 'npc weakspot: our V 3 m (behind|before) [0-9]+, its spots: .* up,' 5
pause 4 # settle: our V landed, the drawn gun attached (no line shows it; held would show a melee one too)
cmd npc weakspot shot
expect 'npc weakspot: a shot of [^ ]+ at each of [1-9][0-9]* open weak spots of [0-9]+ ' 10
note "$(await 'npc weakspot: our V 3 m ' 1 | sed 's/.*npc weakspot: //')"
expect 'combat: our hit took [0-9.]*[1-9][0-9.]*% of weak spot [0-9]+ \([^)]+\) of proxy [0-9]+, for its owner' 5
# (Its share rounded: one bullet is under 1 % of hers.)
expect_peer "player [0-9]+'s fire took [0-9]+% of weak spot [0-9]+ \(0x[0-9a-f]+\) of npc [0-9]+" 10
cmd npc weakspot shot
cmd npc weakspot shot
pause 2 # settle: the screenshot shows the last shots
shot npcs-weakspot
reject 'watchdog: game thread silent'
