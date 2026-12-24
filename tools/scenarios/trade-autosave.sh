# Hosting with real saves: after a trade of eddies alone our game asks for one autosave of its own, it is written, and no second one is asked for
# shellcheck shell=bash disable=SC2317,SC2154
# docs/architecture/trade.md, "What stays open". Test games never save
# (saves = off), so no other trade scenario sees this. On a test instance
# only, in its own prefix, never the player's game: it leaves one autosave
# there, 100 eddies poorer, the newest one, which the next start loads.
case "$instance:$dir" in
main:*) fail "this scenario saves: on an instance only (two-instances.md)" ;;
*/tandem-instances/*) ;;
*) fail "not an instance's game: $dir" ;;
esac
saves="$(dirname "$dir")/compatdata/pfx/drive_c/users/steamuser/Saved Games/CD Projekt Red/Cyberpunk 2077"
remote "[ -d '$saves' ]" || fail "no save folder: $saves"
ensure host saves=on
mark
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body male --trade-offer --trade-accept
expect 'joined \(player [0-9]+' 30
expect 'trade: .* asks us to trade' 40
query money money
cmd trade accept
expect 'trade: table open with' 10
cmd trade money 100
cmd trade agree
expect 'trade: applied with .*: gave 0 stacks and 100 eddies, took 0 stacks and 0 eddies' 30
query paid money
expect_changed "$money" "$paid" -100
traded=$(remote "date +%s")
# 10 s after the trade at the earliest, then once the game's locks allow it;
# asked for as its shops do (written at once), after 20 s as its quests do.
expect 'trade: the game.s own autosave asked for' 90
expect 'trade: a save of the game holds the trade' 90
note "$(since | grep -aoE 'trade: (the game.s own autosave asked for|no autosave written .*|a save of the game holds the trade)' | tr '\n' ';')"
# The save itself: an autosave's slot, and none of the player's own.
new=$(remote "find '$saves' -name sav.dat -newermt '@$traded' -printf '%T@ %s %P\n' | sort -rn")
note "saves written since the trade: $(tr '\n' ';' <<<"${new:-none}")"
expect_value "${new:-none}" '~' ' AutoSave-[0-9]+/sav\.dat'
others=$(grep -vE ' AutoSave-[0-9]+/' <<<"$new" || true)
expect_value "${others:-none}" = none
pause 15 # settle: one asked for again would be within seconds
at_most 1 'trade: the game.s own autosave asked for'
happened "$(since | grep -c 'trade: applied with ' || true)" 'trade of eddies applied'
reject 'trade: no autosave asked for'
reject 'keeps a trade in no save yet'
reject 'trade: no autosave written'
reject 'watchdog: game thread silent'
# Saving is on for this run alone.
$game stop >/dev/null
