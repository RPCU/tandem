# Two games: our V (the host) distracts a vending machine while the partner's V is away; the partner comes back while it glitches: its copy streams in glitching, shows the glitch's look, is marked "Hacked by" there, and ends with ours
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# needs two games
# devices.md, "A device's quickhack, on every copy" (State): the host's
# word on a copy not in that world, then its look when it streams in.
# Where: DEVICES_AT, else a vending machine 2 to 30 m from V (find_spot).
# To look at: the machine glitching on the partner's screen as it comes
# back, its mark in our colour on the partner's minimap.
ensure host
at_device DEVICES_AT vending 2 30
partner_join
cmd device near vending
expect 'devices: nearest vending [0-9a-f]+ [A-Za-z]+ at ' 10
device=$(since | grep -oE 'nearest vending [0-9a-f]+' | tail -1 | cut -d' ' -f3)
note "the machine: $device"
# A machine with no power takes no quickhack (this one had none in the save,
# 2026-12-26): powered, whole and on first.
cmd device mend vending
cmd device on vending
expect 'devices: on [0-9a-f]+ [A-Za-z]+ at ' 10
device=$(since | grep -oE 'devices: on [0-9a-f]+' | tail -1 | cut -d' ' -f3)
await_value lit '~' '^on, ' 12 device "$device" state
query place device "$device" where
expect_value "$place" '~' '^-?[0-9.]+ -?[0-9.]+ -?[0-9.]+$'
read -r x y z <<<"$place"
# The partner 400 m off: the machine leaves its world.
pmark
pcmd teleport "$(awk -v x="$x" 'BEGIN { print x + 400.0 }')" "$y" "$z"
# Out of its world: its copy has no body there (where: none).
await_pvalue pgone = none 22 device "$device" where
mark
pmark
# 30 s, not its own 13: the partner's way back is a loading screen of 7 to
# 11 s, and its copy streamed in 4 s after it (2026-12-25: 0.8 s before the
# 13 s were over). On 2026-12-26 they were over 3.5 s after a slower load:
# nothing glitching was left to show.
cmd device hack distract "$device" 30
expect "devices: $device [A-Za-z]+ hacked by our V \\(distraction, [0-9.]+ s\\): told" 10
# Back while it glitches.
pat "$(awk -v x="$x" 'BEGIN { print x + 4.0 }') $y $z"
# Its copy streams in first (the partner's world was still paused behind
# the teleport's loading screen when its state was asked, 2026-11-29).
expect_partner "devices: $device [A-Za-z]+ came into our world (glitching: its look again|as the session's: [a-z]+, [a-z+]*glitching)" 20
query ours device "$device" state
expect_value "$ours" '~' 'glitching'
pquery theirs device "$device" state
expect_value "$theirs" '~' 'glitching'
expect_partner "devices: $device [A-Za-z]+ marked: hacked by player [0-9]+" 10
shotpair pair-device-distract-streamed
# Ended on ours: the partner's ends with our word.
for _ in $(seq 1 20); do
  pquery pend device "$device" state
  if ! grep -q glitching <<<"$pend"; then break; fi
  sleep 2 # settle: asked every 2 s while it still glitches (no "not" in await_value)
done
if grep -q glitching <<<"$pend"; then fail "the partner's copy still glitches: $pend"; fi
expect_partner "devices: $device [A-Za-z]+ unmarked \\(player [0-9]+'s hack\\)" 10
reject_partner "devices: $device [A-Za-z]+ changed here \\(.*\\): asked of the host"
reject_partner "devices: $device [A-Za-z]+ will not become"
reject 'watchdog: game thread silent'
