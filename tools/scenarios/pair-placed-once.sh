# Two games: the partner travels to a corner our V already stands at: every person the world posts there (guards, a gang's three, a vendor) is on its screen once, never twice nor missing for 2 s, from its arrival on
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# Each game has its own copy of a placed person; ours are the shared ones,
# the partner's give way to them one for one (twins::StandsFor, regions.md
# §3, Twins). The simulated block (sim.md) found them twice for up to 20 s
# where the partner had just travelled to, and nobody at a post 90 to 100 m
# from our V. Both games' `npc placed` every second or so (scripts only: any
# DLL with that command), tools/placed-once.py on each (placed-ours.txt,
# placed-partner.txt here). Then our V leaves (AWAY, 500 m off): the
# partner's own copies are back, nobody missing beside it. WHERE: a fixture
# (default kabuki-market).
# To look at: the corner as the partner's loading screen ends.
ensure host
at "${WHERE:-kabuki-market}"
partner_join
pat "${AWAY:-drake-ave}"
pause 15 # settle: the partner's world lets the corner go (no line says when)
mark
pmark
# lists N: both games' placed people, N times.
lists() {
  local _
  for _ in $(seq 1 "$1"); do
    cmd npc list
    cmd npc placed
    pcmd npc list
    pcmd npc placed
    pause 1
  done
}
from=$(psettled_lines)
pcmd teleport "$(spot "${WHERE:-kabuki-market}")"
lists 20
await_settled partner "$from" "" "" "" 60 >/dev/null || fail "the partner's V did not settle within 60 s"
lists 15
shotpair pair-placed-once-met
at "${AWAY:-drake-ave}"
lists 20
shotpair pair-placed-once-alone
synced
psynced
mkdir -p "$out"
since >"$out/ours-lists.log"
psince >"$out/partner-lists.log"
for who in ours partner; do
  status=0
  python3 tools/placed-once.py "$out/$who-lists.log" --near 30 --persist 2 --min-lists 40 >"$out/placed-$who.txt" 2>&1 || status=$?
  sed "s/^/  $who: /" "$out/placed-$who.txt" | grep -E 'lasting|==' || true
  [ "$status" = 0 ] || fail "$who: $(grep -m1 -E '^(  lasting|== fewer)' "$out/placed-$who.txt" | sed -E 's/^(  lasting: |== )//')"
done
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
