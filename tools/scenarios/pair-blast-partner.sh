# Two games: a frag grenade our V throws goes off at the partner's feet: how far their body goes on our game and their V on theirs; the body stays ours
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# With pair-car-partner, compared with the ragdoll on and off. Friendly fire is on:
# the blast hurts them (a test NPC's grenade is told to nobody: it takes no health,
# 2026-12-28). Thrown as pair-friendly-fire-rest throws it, in game 2026-12-27: 1.5 m
# off them, 197 of damage.
# To look at: pair-blast-partner (and -partner), just after the blast.
ensure host
at test-field
partner_join
expect_partner "outcomes: the host's rules: friendly fire on" 20
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
cmd god immortal
pcmd god immortal
mkdir -p "$out"
read -r x y z _ <<<"$(spot test-field)"
item=Items.GrenadeFragRegular
cmd test gadget "$item"
expect "test gadget: $item on the gadget button, in the bag true, the button restricted false" 10
pause 1 # settle: the game upgrades what it was given
hit=''
for aim in 4.5 3.8 5.2; do
  at test-field
  pat "$(awk -v x="$x" -v y="$y" -v z="$z" 'BEGIN { print x, y + 6, z, 180 }')"
  pcmd god heal
  cmd test gadget ready "$item"
  expect 'test gadget: ready: .* on the button, its attack frag_explosion, [1-9]' 5
  awk -v look="act look $x $(awk -v y="$y" -v m="$aim" 'BEGIN { print y + m }') $z 3" '/^ *# LOOK$/ { print look; next } { print }' \
    tools/pilot/routines/throw-gadget.pilot >"$out/blast.pilot"
  mark
  pmark
  cmd touch probe 14 puppet 0
  pcmd touch probe 14 v 0
  $game pilot run "$out/blast.pilot" --keys rb=mouse2 >"$out/pilot-blast.log" 2>&1 ||
    note "the pilot: $(grep -E 'FAIL|WARN' "$out/pilot-blast.log" | tail -2 | tr '\n' ' ')"
  shotpair pair-blast-partner
  expect "touch probe: player [0-9]+'s body: " 25
  expect_partner 'touch probe: our V: ' 15
  synced
  note "aimed $aim m ahead: $(since | grep -aoE 'our grenade [0-9]+ went off .*' | tail -1)"
  # (Thrown into a body it only knocks it, a hit of 5 by another attack.)
  hit=$(since | grep -aE "outcomes: our hit \(type 3\) on player [0-9]+'s puppet: .*sent to their game" | grep -avF '<TDBID:EB73C8BE:1A>' | tail -1)
  [ -z "$hit" ] || break
done
[ -n "$hit" ] || fail 'staging: the blast hurt nobody'
happened 1 'blast at the partner'
note "the blast: ${hit#*outcomes: }"
note "on our game: $(since | grep -aoE "touch probe: player [0-9]+'s body: .*" | tail -1)"
note "on theirs: $(psince | grep -aoE 'touch probe: our V: .*' | tail -1)"
since | grep -aE "puppet [0-9]+: controller detached|player [0-9]+: our controller (gone|back)|player [0-9]+: on foot, its body frozen|own hit on [0-9]+ left to their game \(type 0\)" |
  tail -6 | while read -r line; do note "$line"; done
reject "puppet $pid: controller detached"
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
cmd god off
pcmd god off
