# A partner gets out of their car just as our game seats their puppet again, once: it stands free on foot, its movement controller back
# shellcheck shell=bash disable=SC2317,SC2154
# seat-exit-in-wait with a single `vehicle reseat` a round, as a player meets
# it (that one asks every 50 ms, which leaves more of the engine's mounts
# and unmounts on their way).
RESEATS=one
source tools/scenarios/seat-exit-in-wait.sh
