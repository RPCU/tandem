# Two games: the partner, joined at kabuki-market deep inside our region, holds its own crowd back there for minutes (its managers running, their spawns held, its crowd cars taken out by their managers), then crosses out of our region and back again and again, and never crashes
# shellcheck shell=bash disable=SC2317
# save: crowd
# needs two games
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# The 2026-11-29 crash (vehicles.md §13.192): the partner of pair-glass at
# kabuki-market died in the crowd's walk 150 ms after its crowd spawners
# went off, a teleport just before: a manager switched off kept an agent
# whose entity was freed. Where: kabuki-market (a busy street) and AWAY
# (default drake-ave, 510 m off: out of our region); HOLD seconds deep
# inside (default 180), CROSSINGS round trips (default 6).
# To look at: the partner's own traffic leaves kabuki-market and does not
# come back while it is there; nothing pops in or out in front of it.
# (Not recorded: it measures the frame.)
ensure host run_record=off
# shellcheck disable=SC2034 # (read by partner_join)
PARTNER_KEYS=run_record=off
at kabuki-market
# The partner arrives beside our V there (its own teleport right after the
# arrival never settled: 2026-11-29); its log read from its join on.
partner_join
# Deep in our region: the partner's crowd is held and what was there of its
# traffic is held back and taken out.
expect_partner 'npcs: guest, own crowd off \(inside player [0-9]+.s region\)' 40
expect_partner 'crowd spawners: off \([0-9]+ managers, parked cars\)' 10
await_preport 30 'overlap: street: area another game.s, [0-9]+ crowd vehicle\(s\) of our own held back' overlap
await_preport 10 'crowd spawners: wanted off \(held by us\), [0-9]+ managers, 0 switched off, their spawns held' overlap
# Held for minutes, asked every 30 s (a partner that died answers nothing).
start=$SECONDS
while ((SECONDS - start < ${HOLD:-180})); do
  pause 30
  await_preport 10 'crowd spawners: wanted off \(held by us\), [0-9]+ managers, 0 switched off' overlap
done
note "$(psince | grep -oE 'crowd agents: [0-9]+ marked' | tail -1)"
await_preport 10 'crowd agents: [1-9][0-9]* marked' overlap
shotpair pair-crowd-crossings-held
# Out of our region and back, each a teleport (the pool lets the far bodies
# go then) and a switch of the partner's spawners.
# Back at kabuki-market from 510 m off, the game puts the partner where it
# can stand, 16 to 27 m from the fixture (2026-11-29): any settle counts,
# deep in our region either way.
pat_any() {
  local where from
  where=$(spot "$1") || fail "no fixture '$1'"
  from=$(psettled_lines)
  pcmd teleport "$where"
  await_settled partner "$from" "" "" "" 60 >/dev/null || fail "the partner's V did not settle after its teleport to $1 within 60 s"
}
for i in $(seq 1 "${CROSSINGS:-6}"); do
  pmark
  pat "${AWAY:-drake-ave}"
  expect_partner 'crowd spawners: on again \(our street\)' 30
  pause 10
  pmark
  pat_any kabuki-market
  expect_partner 'crowd spawners: off \([0-9]+ managers, parked cars\)' 30
  pause 20
  await_preport 10 'crowd spawners: wanted off \(held by us\), [0-9]+ managers, 0 switched off' overlap
  note "crossing $i: $(psince | grep -oE 'crowd agents: [0-9]+ marked' | tail -1)"
done
shotpair pair-crowd-crossings-back
reject_partner 'watchdog: game thread silent'
reject 'watchdog: game thread silent'
