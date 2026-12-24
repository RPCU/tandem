# our V rides in a partner's car at 2.5 m/s over a link that loses 0.2 to 1 s of states at a time: the copy eases back each time, never put
# shellcheck shell=bash disable=SC2034,SC1091 # (read by the scenario it sources)
# States lost 0.3 to 1.2 s at 2 to 8 m/s made the car jump up to 5.62 m (88
# of 168 cases on recorded drives, rc-041c; one on 0.4.0, #1167).
# To look at, from the seat: the car never jumps.
DRIVE_SPEED=2.5
source tools/scenarios/ride-lossy.sh
