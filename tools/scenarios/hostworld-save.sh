# As a guest in the host's world, a save mid-session keeps our V alone: its record written whole at once (no save of the host's world); killed and started again, our own save loads as before the join and the V the save kept is given to it
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-20 (sweep, instance c)
# docs/architecture/progression.md, "A guest's save in a session". The save
# a guest asks for in the host's world (the quick save key, the pause menu's
# Save or Quick save; here `cmd save`, the same ask, TandemProgress.AskSave)
# is its V's record, whole and now: the join's save stays its own world's,
# never written over with the host's. Read back from its file (the session's
# own vrecord-<stamp>.txt, the only one: the harness removed the rest) at once,
# then the game killed (as hostworld-crash): its save loads with every fact
# as before the join, and the eddies and XP earned in the session before the
# save are given to that V. Unattended: every check is read from the log.
ensure join host_world=on
# An entry of our story whose people stand near us waits until they stream out.
allow_fallback "host entry"
mark
world_fact lock watson_prolog_lock
world_fact dogtown ep1_side_content
flip() { if [ "${1:-0}" = 0 ]; then echo 1; else echo 0; fi; }
wlock=$(flip "$lock")
wdogtown=$(flip "$dogtown")
peer host --mode front --body male --host-world "watson_prolog_lock=$wlock,ep1_side_content=$wdogtown"
expect 'in the session as player' 30
expect 'home: in the host.s world; our V.s record begins' 20
expect 'host world: the host.s world applies here now' 20
pause 3
world_fact now_lock watson_prolog_lock
world_fact now_dogtown ep1_side_content
expect_value "$now_lock" = "$wlock"
expect_value "$now_dogtown" = "$wdogtown"
# The session's gains before the save: XP and eddies.
query kinds vitem kinds
expect_value "$kinds" '~' '^[A-Za-z]+( [A-Za-z]+){0,2}$'
# shellcheck disable=SC2086 # (kinds: words)
query xp_before vitem xp $kinds
query money_before money
# shellcheck disable=SC2086 # (kinds: words)
query earned vitem earn 20000 $kinds
query cash vitem cash 777
pause 2 # the development system's requests handled
# shellcheck disable=SC2086 # (kinds: words)
query xp_in vitem xp $kinds
query money_in money
read -r -a xps_before <<<"$xp_before"
read -r -a xps_in <<<"$xp_in"
for i in "${!xps_before[@]}"; do expect_changed "${xps_before[$i]}" "${xps_in[$i]:-}" up; done
expect_changed "$money_before" "$money_in" +777
# The save: our V's record, never a save of this world.
mark
cmd save
expect 'save: asked as a guest: character' 10
expect "save: guest: our V is saved \(its record written whole, money $money_in\)" 10
expect 'coop notice: Your V is saved: .*\[Saves-GuestCharacter\]' 5
saved=$(remote "cat '$dir/red4ext/plugins/tandem/'vrecord-*.txt | grep '^now money '" || true)
expect_value "${saved%$'\r'}" = "now money $money_in"
reject 'save: back from co-op: quick save asked'
reject 'home: saving our V'
reject 'save: guest: our V.s record could not be written'
# The game killed at once: nothing of the host's world on disk.
$game stop >/dev/null
pkill -x tandem-peer
ensure join host_world=on
expect 'home: a co-op record of our V waits on disk' 120
expect 'home: our V.s co-op gains are given and saved' 120
# shellcheck disable=SC2086 # (kinds: words)
query xp_back vitem xp $kinds
query money_back money
expect_value "$money_back" = "$money_in"
expect_value "$xp_back" = "$xp_in"
world_fact back_lock watson_prolog_lock
world_fact back_dogtown ep1_side_content
expect_value "$back_lock" = "$lock"
expect_value "$back_dogtown" = "$dogtown"
reject 'home: the co-op record on disk is not this V'
reject 'watchdog: game thread silent'
# Our V as our save has it again for the next scenario: a test game never
# saves, so the gains given at home live only in memory.
mark
cmd test reload
expect 'campaign: a world loaded' 120
expect 'playing' 60 # (till here it ends in a loading screen: a crash in it would pass)
