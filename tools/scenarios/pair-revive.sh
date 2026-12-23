# Two games, a revive each way: the host's V goes down (no death screen) and the partner's V revives it with the game's hold, then the partner's V goes down and the host's revives it; after each, both games say the same of both Vs (the downed one up from the health floor, its puppet there and up on the other game, the reviver up) and nothing took a lesser path
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# regression: passed in game 2026-12-23 (instances a and c)
# revive.md: a V down while another is up waits to be revived; the reviver
# holds 10 s (`revive hold`, the hold without a key, as revive-game); the
# downed one gets up at 40 %. Until this, revives ran only against the mock
# player (revive-peer, revive-game, prompts-revive): here both sides are
# games, each its own state machine, puppet and HUD.
# To look at: pair-revive-host-down and pair-revive-partner-down (both
# screens at once, the downed V lying on the reviver's screen, the world
# kept on the downed one's), pair-revive-host-up and -partner-up.
ensure host
partner_join
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
note "the partner is player $pid"
# Each game keeps its V from dying while the other is up.
expect 'revive: another player is here: our V goes down instead of dying' 20
expect_partner 'revive: another player is here: our V goes down instead of dying' 20
# An earlier scenario's revive must not make a fall here an "out" (300 s
# cooldown), on either game.
cmd revive fresh
expect 'revive fresh: no recent revive' 5
pcmd revive fresh
expect_partner 'revive fresh: no recent revive' 5
pat "$(spot test-field | awk '{ print $1 + 2, $2, $3, $4 }')"
pause 3 # settle: the partner's puppet at its spot on ours before the fall; no line shows it

# down_and_revived DOWNED: DOWNED (ours | partner) goes down, the other
# revives it, both games read after.
down_and_revived() {
  local downed=$1 tag=$2 before after down up
  mark
  pmark
  if [ "$downed" = ours ]; then
    query before restrictions
    cmd revive down
    expect 'revive: our V is down \(revivable\)' 10
    expect 'revive: downed view: the world stays on screen' 5
    query down health
    # The partner sees our V down, its puppet there.
    expect_partner 'revive: [^ ]+ is down' 10
    pcmd revive report
    expect_partner 'revive report: [^ ]+ life 1, .*puppet true' 5
    pause 2 # settle: the downed pose on the partner's screen before the screenshots
    shotpair "pair-revive-$tag-down"
    # The partner's V revives ours: the game's hold, kneeling.
    pcmd revive hold
    expect_partner 'revive: reviving [^ ]+ \(test hold\)' 5
    expect_partner 'revive: our V kneels at the revive' 5
    expect 'revive: [^ ]+ is reviving us' 10
    expect_partner 'revive: we revived [^ ]+' 15
    expect 'revive: revived by [^ ]+' 10
    expect 'revive: our V is up at 40 %' 15
    expect_partner 'revive: our V stands up from the revive' 5
    expect_partner 'revive: [^ ]+ is up' 10
    # Ours: what the death put on taken off again, up from the floor, past
    # its death state, no death screen.
    expect 'revive: what our death put on taken off: ' 5
    query after restrictions
    expect_value "$after" = "$before"
    query up health
    expect_changed "$down" "$up" up
    expect_value "$up" '>=' 35
    expect 'revive: up: the state machine is past its death state' 10
    reject 'our V dies: death screen'
  else
    pquery before restrictions
    pcmd revive down
    expect_partner 'revive: our V is down \(revivable\)' 10
    expect_partner 'revive: downed view: the world stays on screen' 5
    pquery down health
    expect 'revive: [^ ]+ is down' 10
    cmd revive report
    expect 'revive report: [^ ]+ life 1, .*puppet true' 5
    pause 2 # settle: the downed pose on our screen before the screenshots
    shotpair "pair-revive-$tag-down"
    cmd revive hold
    expect 'revive: reviving [^ ]+ \(test hold\)' 5
    expect 'revive: our V kneels at the revive' 5
    expect_partner 'revive: [^ ]+ is reviving us' 10
    expect 'revive: we revived [^ ]+' 15
    expect_partner 'revive: revived by [^ ]+' 10
    expect_partner 'revive: our V is up at 40 %' 15
    expect 'revive: our V stands up from the revive' 5
    expect 'revive: [^ ]+ is up' 10
    expect_partner 'revive: what our death put on taken off: ' 5
    pquery after restrictions
    expect_value "$after" = "$before"
    pquery up health
    expect_changed "$down" "$up" up
    expect_value "$up" '>=' 35
    expect_partner 'revive: up: the state machine is past its death state' 10
    reject_partner 'our V dies: death screen'
  fi
  # Both games, both Vs: up, each puppet there and up on the other game.
  mark
  pmark
  cmd revive report
  expect 'revive report: our V life 0' 5
  expect 'revive report: [^ ]+ life 0, .*puppet true' 5
  pcmd revive report
  expect_partner 'revive report: our V life 0' 5
  expect_partner 'revive report: [^ ]+ life 0, .*puppet true' 5
  query health health
  expect_value "$health" '>' 0
  pquery phealth health
  expect_value "$phealth" '>' 0
  pause 2 # settle: the stand-up animation over before the screenshots
  shotpair "pair-revive-$tag-up"
}

down_and_revived ours host
down_and_revived partner partner
reject 'stopped reviving'
reject_partner 'stopped reviving'
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
