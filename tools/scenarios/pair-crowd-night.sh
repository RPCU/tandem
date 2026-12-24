# At night in the rain: two games 12 m apart across a crowded street, each V facing the other, after a co-op time skip to 23 h: every person and car drawn within 30 m of either V is on both screens; one drawn on one game only for 2 s or more fails it
# shellcheck shell=bash disable=SC2317,SC2154,SC2034,SC1091 # (read by the scenario it sources)
# needs two games
# The first trailer's conditions (0.4.0, kabuki-east-road at night in the
# rain): the partner joins beside our V there, our V asks the co-op time
# skip to 23 h (each game's crowd and street spawn anew after it, perhaps
# not at the same moment) and the rain is set as a mod would; then
# pair-crowd-same's lists from right after the skip: the arrival, the
# partner's move NIGHT_APART m ahead listed through, LISTS more facing
# each other. A local variant (2026-12-23) set the session up first and
# took our V there alone: its first 8 lists had the Vs 227 m apart, not
# linked (each game's people its own), and failed on nothing.
# To look at: the same passers-by and cars on both screens, at night.
ensure host
at "${WHERE:-kabuki-east-road}"
partner_join
cmd police off
expect 'police: off for the test' 5
pcmd police off
# The game's clock (seconds): the last time our game shared it ("world:
# shared time N s" on a change or a jump), run on since at 8 game seconds
# a second.
clock_now() {
  {
    run_lines | grep -a 'world: shared time' | tail -1
    remote "date '+%F %T'"
  } |
    awk 'NR == 1 { at = substr($1, 2) " " substr($2, 1, 8); for (i = 1; i <= NF; i++) if ($i == "time") t = $(i + 1) }
      NR == 2 { now = $0 }
      END { cmd = "date -d \"" at "\" +%s"; cmd | getline a; close(cmd); cmd = "date -d \"" now "\" +%s"; cmd | getline n; close(cmd); printf "%d\n", t + (n - a) * 8 }'
}
# The whole hours from game time SECONDS to within the hour before HOUR.
hours_to() { awk -v h="$1" -v t="$2" 'BEGIN { d = (h * 3600 - t % 86400 + 86400) % 86400; printf "%d\n", int(d / 3600) }'; }
hours=$(hours_to "${NIGHT_HOUR:-23}" "$(clock_now)")
mark
pmark
if [ "$hours" -gt 0 ] && [ "$hours" -lt 22 ]; then
  cmd skip ask "$hours"
  expect 'activities: asked to skip [0-9]+ -> [0-9]+ s' 5
  expect_partner 'activities: player 1 asks to skip' 10
  pcmd skip accept
  expect 'activities: time skip [0-9]+ of player 1 ended: applied' 20
  expect_partner 'activities: time skip [0-9]+ of player 1 ended: applied' 20
fi
reached=$(since | grep -oE 'activities: asked to skip [0-9]+ -> [0-9]+ s' | tail -1 | grep -oE '[0-9]+ s$' | grep -oE '^[0-9]+' || true)
[ -z "$reached" ] || note "the clock after the skip: $(((reached % 86400) / 3600)) h $(((reached % 3600) / 60)) min"
cmd weather mod "${NIGHT_WEATHER:-24h_weather_rain}"
expect 'weather mod: .* set as a mod would \((true|false)\)' 5
# The rest is pair-crowd-same's, its lists from now: the skip's respawn
# and the partner's blend to our weather are the arrival.
crowd_ready=1
APART=${NIGHT_APART:-12}
source tools/scenarios/pair-crowd-same.sh
