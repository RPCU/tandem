# A standing car sent into the traffic by the engine's own command, twice with its useKinematic on and twice off: does it hop onto the lane, or drive there?
# shellcheck shell=bash disable=SC2317,SC2154
# One game, no partner. A car handed over standing hops 4 m as it joins its
# lane (traffic.md, "A standing one waits for the way ahead"). The command
# is sent as we send it (useKinematic on, the Delamain cab's) and with it
# off; the log says the longest hop of each in one frame. To compare, not to
# pass: with it off, a hop under 0.5 m and a car that goes 10 m or more is
# the mend. To look at: the car drives off, or jumps and drives off.
ensure host
cmd god on
cmd police off
at jumps-street
pause 5 # settle: the raised road's traffic behind our V
for mode in on off on off; do
  mark
  cmd street join "$mode" -906 1907.55 62.9 -90
  expect 'street join probe: useKinematic (true|false), sent from .* an AI component true' 15
  shot "lane-join-$mode"
  expect 'street join probe: useKinematic (true|false): longest hop' 15
  note "$(since | grep -oE 'street join probe: useKinematic (true|false): .*' | tail -1)"
done
happened 4 'standing cars sent into the traffic'
cmd god off
reject 'watchdog: game thread silent'
