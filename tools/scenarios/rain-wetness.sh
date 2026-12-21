# As a guest, the host's rain wetness: the mock host's wet streets (moisture 0.9, puddles 0.8 under a clear sky) are ours at its next word, and dry from there at our own weather's pace
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# parity.md row 17, world.md "Rain": the game's own weather system read (its
# parity dump's world line), not only a log line of ours.
# To look at: wet streets and puddles though the sky is clear.
ensure join
host_world recordings/npcs.rec --mode idle --body female --weather 24h_weather_sunny --rain-wetness 0.9,0.8
expect 'in the session as player' 30
expect 'world: rain wetness to the host.s \(moisture [0-9.]+ -> 0.90, puddles [0-9.]+ -> 0.80\)' 30
cmd parity
expect 'parity world: time ' 10
puddles=$(since | grep -oE 'parity world: .* puddles [0-9.]+' | tail -1 | grep -oE '[0-9.]+$')
note "our puddles: $puddles (the host's 0.8)"
awk -v p="$puddles" 'BEGIN { exit !(p > 0.6) }' || fail "our puddles $puddles, the host's 0.8"
shot rain-wetness
reject 'engine: .*rain wetness off'
reject 'watchdog: game thread silent'
