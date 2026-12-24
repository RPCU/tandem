# Two games: the partner's pose stream reaches ours at the rate its distance gives (netcode.hpp PoseIntervalUs: every frame to 80 m, 15 Hz to 200 m, 5 Hz to 400 m), its puppet drawn from it near and far
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# The rate: the poses our game heard from the partner, from two of the net
# thread's 10 s lines (log = debug) at each distance.
ensure host
partner_join
player=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
rate() {
  mark
  pause 23 # settle: time-based: two of the net thread's 10 s lines in the count
  since | grep -E "  player $player: .* [0-9]+ poses" | tail -2 |
    awk '{ match($0, /\[[0-9-]+ ([0-9:.]+)\]/, t); split(t[1], h, ":"); s = h[1] * 3600 + h[2] * 60 + h[3]
           match($0, /([0-9]+) poses/, p); n[NR] = p[1]; at[NR] = s }
         END { if (NR < 2 || at[2] <= at[1]) print 0; else printf "%.1f", (n[2] - n[1]) / (at[2] - at[1]) }'
}
# 40.6 m south of it, where V settled 31 times (40 m east, V came down 9.6 m
# lower; the distance held all the same, 41 m).
pat "-924.03 1839.92 36.39 0"
pause 3 # settle: the new distance's pose rate in force before it is counted
rate_40=$(rate)
shotpair proof-pose-40
# Farther on ground known to stand on (the test field +150 m east was in
# the air: the partner never settled there, b32): the journal's
# #q003_mp_sit_storm_drain, 135 m off (15 Hz band), then the kabuki-market
# fixture, 278 m off (5 Hz band).
pat "-814.31 1969.18 30.37 0"
pause 3 # settle: the new distance's pose rate in force before it is counted
rate_150=$(rate)
pat kabuki-market
pause 3 # settle: the new distance's pose rate in force before it is counted
rate_300=$(rate)
note "the partner's poses heard: 40 m $rate_40/s, 135 m $rate_150/s, 278 m $rate_300/s"
expect_value "$rate_40" '>=' 15
expect_value "$rate_150" '>=' 10
expect_value "$rate_150" '<=' 20
expect_value "$rate_300" '>=' 3
expect_value "$rate_300" '<=' 8
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
