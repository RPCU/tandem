# Hosting with real saves: a guest's game ends before it answers a trade, our game saves and is started again, and the trade is said again to that guest, once
# shellcheck shell=bash disable=SC2317,SC2154
# docs/architecture/trade.md, "Another evening". Saves as trade-autosave
# does, on a test instance only: its saves are copied aside first
# (saves.before-evening) and put back on every way out, as pair-pillion-save
# does, or every later start of that instance would load this trade; a copy a
# killed run left is put back first.
case "$instance:$dir" in
main:*) fail "this scenario saves: on an instance only (two-instances.md)" ;;
*/tandem-instances/*) ;;
*) fail "not an instance's game: $dir" ;;
esac
prefix="$(dirname "$dir")/compatdata/pfx/drive_c/users/steamuser/Saved Games/CD Projekt Red"
saves="$prefix/Cyberpunk 2077"
kept="$prefix/saves.before-evening"
# saves_back: the copy in its place, whole; the test's own saves go only then.
# (The game stopped first: it writes there.) Nothing kept: nothing to do.
saves_back() {
  remote "[ -d '$kept' ]" || return 0
  $game stop >/dev/null || true
  remote "mv '$saves' '$kept.done' && mv '$kept' '$saves' && rm -rf '$kept.done'" || {
    echo "  the instance's saves were not put back: they are in $kept"
    return 1
  }
  echo "  the instance's saves are as they were"
}
saves_back || fail "the copy a run before left could not be put back"
# (The harness's own trap goes with it: tools/scenario.sh.)
trap 'saves_back || true; phase_report; early_stop; mirrors_stop; relay_stop' EXIT
remote "rm -rf '$kept.part' && [ -d '$saves' ] && cp -aT '$saves' '$kept.part' && mv '$kept.part' '$kept'" ||
  fail "the instance's saves could not be copied aside ($saves)"
ensure host saves=on
mark
here="$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')"
peer join "$here":27450 --mode front --body male --trade-offer --trade-accept --trade-silent
expect 'joined \(player [0-9]+' 30
expect 'trade: .* asks us to trade' 40
query money money
cmd trade accept
expect 'trade: table open with' 10
cmd trade money 100
cmd trade agree
expect 'trade: we agree to the table' 10
expect_peer 'trade: applied with player [0-9]+: gave 0 stacks and 0 eddies, took 0 stacks and 100 eddies' 30
# It never answers: our side is held, and ours again as it goes.
query held money
expect_changed "$money" "$held" -100
reject 'trade: applied with'
pkill -x tandem-peer
expect 'trade: what we held for the table is ours again: 0 stacks and 100 eddies' 30
query paid money
expect_changed "$money" "$paid" same
expect 'trade: a guest has yet to answer a trade: kept with our save' 10
expect 'trade: a save of the game holds the trade' 90
reject 'trade: every trade answered'
$game stop >/dev/null
# The next evening: that autosave, the newest, is what the game starts on.
mark
ensure host saves=on
expect 'trade: our save holds trades a guest has yet to answer: 1 at the table' 180
query later money
expect_changed "$paid" "$later" same
mark
peer join "$here":27450 --mode front --body male --trade-settles
expect 'joined \(player [0-9]+' 30
expect_peer 'trade: applied with player [0-9]+: gave 0 stacks and 0 eddies, took 0 stacks and 100 eddies' 30
# Our side goes now, once, and we are told.
expect 'trade: the trade with .* that was cut off goes on: 0 stacks and 100 eddies' 10
expect 'trade: applied with .*: gave 0 stacks and 100 eddies, took 0 stacks and 0 eddies' 10
expect 'coop notice: .*\[Trade-DoneLate\]' 5
expect 'trade: every trade answered: none kept with our save' 10
happened "$(since | grep -c 'trade: every trade answered' || true)" 'trade settled another evening'
query after money
expect_changed "$later" "$after" -100
reject 'watchdog: game thread silent'
# Saving is on for this run alone, and its saves with it.
saves_back || fail "the instance's saves were not put back"
