# As a guest in the host's world, an NCPD activity our own game finishes apart is noted with its reward; home by our own save, it is done there (its facts, its pin) and its reward is not paid again
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instance a)
# spends the game: the record applied at home changed our V (its money); a
# test reload loads the save without it, and the next run's session record
# was "not this V's" (`v record held`, 2026-12-21): restarted after it.
# docs/architecture/quest-carryover.md, "A guest's own content at home".
# Our nearest open NCPD pin is the one our own game finishes while apart
# from the host (ours lead): `story own finish` does what its phase does
# (its pin done the engine's way, its facts, a reward), the open world's
# next check sees it as ours, the reward is matched to it. The host goes:
# our own save loads (the join's, where it is open again), the record is
# given, and the pass at home sets it done the game's own way: its pin
# done, its facts set. The same reward again at home is held back.
# Unattended: every check is read from the log.
ensure join host_world=on
# An entry of our story whose people stand near us waits until they stream out.
allow_fallback "host entry"
mark
cmd story activity "open"
expect 'openworld: activity [0-9]+ phase [1-3] at .* \(open\)' 10
open=$(since | grep -oE 'openworld: activity [0-9]+ phase [1-3] at .* \(open\)' | tail -1)
marker=$(awk '{ print $3 }' <<<"$open")
note "our own open activity: $marker"
peer host --mode front --body male
expect 'in the session as player' 30
expect 'home: in the host.s world; our V.s record begins' 20
# Apart: our world leads here, our activities run.
mark
cmd quest apart
expect 'openworld: our NCPD activities run: ours lead here' 10
pause 4 # a check sees it open while ours lead
mark
cmd story own finish "$marker"
expect "own: test: activity $marker \(.*\) finished: pin true" 10
# The game's log lines end in a CR: the last fact would carry it into its query.
facts=$(since | grep -oE "own: test: activity $marker .* facts [^ ]+" | tail -1 | awk '{ print $NF }' | tr -d '\r')
expect "own: activity $marker done by our own game apart from the host" 10
expect "own: reward [0-9]+ of our own content $marker noted" 20
pause 6 # the record's 5 s write carries the ledger
# The host goes: home by our own save, where it is open again.
mark
pkill -x tandem-peer
expect 'session ended' 60
expect 'home: a co-op record of our V waits on disk' 120
# The record's ledger gives the piece back (a key of 2^31 or more read as 0
# lost it, 2026-12-06).
expect 'ledger: [0-9]+ words from the save: .* [1-9][0-9]* own content' 60
expect 'home: our V.s gains given' 60
expect "own: activity .* stands at home: [0-9]+ fact\(s\) set, quest set done (true|false), pin set done true" 90
cmd story activity "$marker"
expect "openworld: activity $marker phase 0 at " 10
# Its people, which our save has out (the join's was made with it open): sent
# away, once none of them stands in our world.
people=$(since | grep -oE "own: the people of activity [^:]+: [0-9]+" | tail -1 | grep -oE '[0-9]+$' || true)
happened "${people:-0}" "communities and spawners of the activity"
expect 'own: [0-9]+ community\(ies\) and spawner\(s\) of activities done in co-op sent away, 0 still to see to' 60
if [ "${facts:-none}" != none ]; then
  for fact in ${facts//|/ }; do
    world_fact now "$fact"
    expect_value "$now" = 1
  done
fi
# Its reward again, a moment after it was made to stand: not paid.
mark
cmd story own reward
expect 'reward: .* was earned in co-op: not paid again' 10
reject 'own content partly done'
reject 'watchdog: game thread silent'
# Our world as our save has it again for the next scenario (a test game
# never saves).
mark
cmd test reload
expect 'campaign: a world loaded' 120
expect 'playing' 60 # (till here it ends in a loading screen: a crash in it would pass)
