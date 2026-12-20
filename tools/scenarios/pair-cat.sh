# Two games: the host's apartment cat (Nibbles, a quest NPC of mq000's interactions phase) is shared as any NPC: the partner beside us in H10 sees it where ours is (parity.md row 24)
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# Where: CAT_AT (a fixture or "X Y Z [YAW]", default h10, V's apartment).
# Needs a host save whose V has adopted the cat (mq000): without one there
# is no cat and the scenario says so and stops. A partner whose own save
# has the cat sees two (activities.md, "open: two cats in H10"): the
# spawned comparison then lists its own cat, a known difference.
# To look at (the two screenshots): one cat, where ours is, on both screens.
ensure host
at "${CAT_AT:-h10}"
partner_join
query here position
read -r x y z yaw <<<"$here"
pat "$x $y $z $yaw"
pause 8 # the cat's proxy wakes on the partner's game
mark
cmd parity 30
expect 'parity: end' 20
# The cat: an NPC whose record or look names it (the records table names
# only tandem's own records: a look of nibbles, or the class of an animal).
since | grep -aiE 'parity entity: .*(nibbles|cat)' >/dev/null ||
  fail "no cat within 30 m of our V in H10 (the host's save has not adopted it?)"
compare spawned
reject 'watchdog: game thread silent'
