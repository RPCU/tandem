# With real saves: a join from in game writes the join's save, the trip home gives our V its gains and saves them, the record is applied by that save's word, and loading again gives nothing twice: eddies, a carry shard and a permanent food used in the session, an upgraded weapon and a new one with parts
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instances a and c), before the shard and the food
# docs/architecture/progression.md, "Save progression". The one hostworld
# scenario that saves (saves = on, on a test instance, never the player's
# game): the join's save carries the session's stamp, the save after the
# gains says it took it, and the record is applied only at that save's
# word. It leaves two saves, 777 eddies, a carry shard, a health food and a
# handgun more on the instance's V. After the last load the shard's effect must not come
# again (`used for good: a carry shard's effect` says each time it does).
# Unattended: every check is read from the log and the files.
ensure host host_world=on saves=on
game_ip=$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')
here=$(ip -4 -o route get "$game_ip" | awk '{ for (i = 1; i < NF; i++) if ($i == "src") print $(i + 1) }')
files="'$dir/red4ext/plugins/tandem/'"
cmd coop leave
expect 'coop: left the session' 10
# An entry of our story whose people stand near us waits until they stream out.
allow_fallback "host entry"
peer host --mode front --body male
mark
cmd coop join "$here:27450"
expect 'host world: saving our own world before the join' 10
expect 'in the session as player [0-9]+' 60
expect 'home: in the host.s world; our V.s record begins' 30
query stamps vitem stamps
expect_value "$stamps" '~' '^[1-9][0-9]+ [0-9]+$'
query money_before money
query cash vitem cash 777
query carry_before vitem carry
query foods_before vitem foods
query used vitem use carry
expect_value "$used" = used
expect 'used for good: 1 carry shard' 10
query used vitem use health
expect_value "$used" = used
expect 'used for good: 1 health food' 10
query carry_in vitem carry
query foods_in vitem foods
expect_changed "$carry_before" "$carry_in" +2
expect_value "$foods_in" != "$foods_before"
# Items (hostworld-leave's: VRecordTest.reds), through the game's own save.
query change vitem change
expect_value "$change" '~' '^[0-9]+ [0-9]+ [0-9]+ [0-9]+ [0-9]+$'
read -r old_num old_seed new_num new_seed _ <<<"$change"
# The requests handled, then the record's 5 s write with its items' state.
pause 14
query old_in vitem state "$old_num" "$old_seed"
query new_in vitem state "$new_num" "$new_seed"
expect_value "$old_in" '~' 'upgraded [1-9]'
expect_value "$new_in" '~' 'upgraded 2'
query money_in money
expect_changed "$money_before" "$money_in" +777
happened "$(since | grep -cE 'used for good: 1 (carry shard|health food)' || true)" 'things used in the host'"'"'s world'
# The host goes: home by the join's save, the gains given, then saved.
mark
pkill -x tandem-peer
expect 'session ended' 60
expect 'save: home: loading our own save' 30
expect 'home: a co-op record of our V waits on disk' 120
expect 'home: our V.s gains given' 60
expect 'home: saving our V with its co-op gains \(quick save\)' 60
expect 'home: a save holds our V.s co-op gains: the record is applied' 60
expect 'home: our V.s co-op gains are given and saved' 10
query money_back money
expect_value "$money_back" = "$money_in"
query carry_back vitem carry
expect_value "$carry_back" = "$carry_in"
query foods_back vitem foods
expect_value "$foods_back" = "$foods_in"
query stamps vitem stamps
expect_value "$stamps" '~' '^0 [1-9][0-9]+$'
# That save loaded again: it holds them, nothing is given twice, no record left.
mark
cmd test reload
expect 'campaign: a world loaded' 120
expect 'playing' 60
pause 12
query money_again money
expect_value "$money_again" = "$money_in"
query carry_again vitem carry
expect_value "$carry_again" = "$carry_in"
query foods_again vitem foods
expect_value "$foods_again" = "$foods_in"
query old_again vitem state "$old_num" "$old_seed"
query new_again vitem state "$new_num" "$new_seed"
expect_value "$old_again" = "$old_in"
expect_value "$new_again" = "$new_in"
reject 'used for good: '
reject 'home: our V.s gains given'
reject 'home: the co-op record on disk is not this V'
count=$(remote "ls ${files} | grep -c '^vrecord-'" || true)
expect_value "${count%$'\r'}" = "0"
reject 'watchdog: game thread silent'
# The co-op menu's choice lasts for the game's run: a fresh one next.
$game stop >/dev/null
