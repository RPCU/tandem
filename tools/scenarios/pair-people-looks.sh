# Two games in one crowded street, by day: each passer-by is drawn in the same clothes and colours on both screens (the variant of its look its owner's game rolled)
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# (npcs.md "The same clothes".) Read: every copy asked for in its owner's
# variant was built in it, on both games. To look at: pair-people-looks-1 to -4
# (and -partner), the two Vs side by side looking down the same street: the
# same people in the same colours. WHERE: a fixture (default kabuki-east-road).
ensure host
cmd weather mod 24h_weather_sunny
at "${WHERE:-kabuki-east-road}"
read -r x y z yaw <<<"$(spot "${WHERE:-kabuki-east-road}")"
partner_join
mark
pmark
# A metre to our V's right, facing the same way.
pat "$(awk -v x="$x" -v a="$yaw" 'BEGIN { print x + cos(a * atan2(0, -1) / 180) }') $(awk -v y="$y" -v a="$yaw" 'BEGIN { print y + sin(a * atan2(0, -1) / 180) }') $z $yaw"
pause 15 # settle: the partner's street given up for ours, and walkers come
for n in 1 2 3 4; do
  shotpair "pair-people-looks-$n"
  pause 5 # settle: other passers-by
done
cmd npc list
pcmd npc list
cmd look variants
pcmd look variants
expect 'look variants: [0-9]+ bodies built, [0-9]+ copies asked' 5
expect_partner 'look variants: [0-9]+ bodies built, [1-9][0-9]* copies asked' 5
reject 'look variants: .* copies asked in their owner.s, [1-9]'
reject_partner 'look variants: .* copies asked in their owner.s, [1-9]'
reject 'engine: .*look variants off'
reject_partner 'engine: .*look variants off'
happened "$(psince | grep -acE 'look variants: entity [0-9a-f]+ asked in')" "copies asked for in their owner's variant on the partner's game"
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
