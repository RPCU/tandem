# Our own switch of the game's communities and spawners, over and over where their people stand near our V: each time they come or are coming, switched off; the game goes on, and they are gone
# shellcheck shell=bash disable=SC2317,SC2154
# spends the game: people of other quests were switched on.
# docs/research/engine/story.md §13.191: Codeware's switch crashed 2 runs of
# 5 with people out, 2 to 3 s after it. Ours queues it as the quest nodes do.
# SOAK_N times a place (8), SOAK_ROUNDS rounds of the places (1): 40 or more
# in some 10 minutes; for the release SOAK_ROUNDS=8, 300 and more, over an
# hour, unattended. No crash in 300 bounds it near 1 % a switch at 95 %.
ensure join quest_freeze=on
cmd god on
n=${SOAK_N:-8} rounds=${SOAK_ROUNDS:-1} total=0 with=0 near=0
kab_03='$/03_night_city/c_watson/kabuki/loc_ma_wat_kab_03_prefabHCXKLOA/loc_ma_wat_kab_03_openworld_prefabK752YKQ/ma_gang_watch_com'
# PLACE | PEOPLE: a spot 25 to 40 m from them (their area's node in the
# archives; the ground by task re:ground), the spawner's car from further off.
# The border's civilians are not among them: they came once in 8 (2026-12-27).
places="-844.00 1903.00 35.66|c $kab_03
-1154.00 1948.00 20.21|c #ma_wat_kab_12_com
-1306.00 1591.00 18.19|c #ma_wat_lch_14_com_enemies
-1306.00 1591.00 18.19|c #ma_wat_lch_14_com_civilians
737.00 -2108.00 126.18|c #07_NPC_CommunityArea
kabuki-barman|s #ma_wat_kab_09_car"
for ((round = 1; round <= rounds; round++)); do
  while IFS='|' read -r where people <&3; do
    at "$where"
    mark
    cmd story own soak "$n $people"
    expect 'own: soak over \(' $((n * 40 + 30))
    line=$(since | grep -aoE 'own: soak over .*' | tail -1)
    note "round $round, $where: $line"
    reject 'own: soak over \(could not'
    did=$(grep -oE '[0-9]+ switched off' <<<"$line" | awk '{ print $1 }')
    out=$(grep -oE '[0-9]+ with bodies' <<<"$line" | awk '{ print $1 }')
    close=$(grep -oE '[0-9]+ of them under' <<<"$line" | awk '{ print $1 }')
    total=$((total + ${did:-0})) with=$((with + ${out:-0})) near=$((near + ${close:-0}))
    reject 'watchdog: game thread silent'
  done 3<<<"$places"
done
note "$total switched off, $with of them with people standing, $near of those under 50 m"
happened "$with" "switches off with people standing"
all=$((n * rounds * 6))
expect_value "$total" = "$all"
# The engine still answers after the last (the old crash came 2 to 3 s on).
pause 6 # settle
query alive health
note "our V's health at the end: $alive"
mark
cmd test reload
expect 'campaign: a world loaded' 120
expect 'playing' 60
