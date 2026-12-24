# As a guest in the host's world: what our V gains for good comes home with it, once: cyberware capacity, carry shards (never a booster's share), the permanent foods
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-20 (sweep, instance c), before the carry shards and the foods
# docs/architecture/progression.md, "Save progression" (the boosts: the V's
# own stats the game raises by a saved modifier, set last, by what they
# lack). Before: a shard used in a session was gone at home, its capacity
# with it. A test game never saves (saves = off). Unattended: every check
# is read from the log.
ensure join host_world=on
# Our V as our save has it (hostworld-crash).
mark
cmd test reload
expect 'campaign: a world loaded' 120
expect 'playing' 60
# An entry of our story whose people stand near us waits until they stream out.
allow_fallback "host entry"
mark
peer host --mode front --body male
expect 'in the session as player' 30
expect 'home: in the host.s world; our V.s record begins' 20
query capacity_before vitem capacity
query shard vitem shard 6
expect_value "$shard" = given
# Carry capacity: two shards, by their own effect, and a booster on over the
# leave: only the shards come home. A permanent food of each kind, eaten.
query carry_before vitem carry
query foods_before vitem foods
uses=0 # of things that change our V, in the host's world
query used vitem use carry
expect_value "$used" = used
uses=$((uses + 1))
expect 'used for good: a carry shard.s effect on our V' 5
query used vitem use carry
expect_value "$used" = used
uses=$((uses + 1))
expect 'used for good: 1 carry shard, 2 since this V.s record or load' 5
query carry_in vitem carry
expect_changed "$carry_before" "$carry_in" +4
for food in health stamina memory; do
  query used vitem use "$food"
  expect_value "$used" = used
  uses=$((uses + 1))
  expect "used for good: 1 $food food" 10
done
query foods_in vitem foods
query used vitem use booster
expect_value "$used" = used
uses=$((uses + 1))
happened "$uses" 'things used in the host'"'"'s world'
# The record's 5 s write.
pause 8
query capacity_in vitem capacity
expect_changed "$capacity_before" "$capacity_in" +6
note "carry capacity with the booster on: $(since | grep -oE 'vitem carry = .*' | tail -1); foods before: $foods_before, eaten: $foods_in"
mark
pkill -x tandem-peer
expect 'session ended' 60
expect 'save: home: loading our own save' 30
expect 'home: our V.s gains, round [0-9]+: .* 1 boosts' 60
expect 'home: our V.s gains and items are as the session left them' 30
expect 'home: our V.s co-op gains are given and saved' 60
query capacity_back vitem capacity
expect_value "$capacity_back" = "$capacity_in"
query carry_back vitem carry
expect_value "$carry_back" = "$carry_in"
query foods_back vitem foods
expect_value "$foods_back" = "$foods_in"
reject 'home: [0-9]+ step\(s\) of the session.s gains could not be made'
reject 'watchdog: game thread silent'
# Our V as our save has it again for the next scenario (hostworld-leave).
mark
cmd test reload
expect 'campaign: a world loaded' 120
expect 'playing' 60 # (till here it ends in a loading screen: a crash in it would pass)
