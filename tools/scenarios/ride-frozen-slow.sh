# our V rides in a partner's car at 2.5 m/s whose driver's game freezes 1.5 s every 8 s: the copy brakes and goes on with its car, never put back
# shellcheck shell=bash disable=SC2034,SC1091 # (read by the scenario it sources)
# A freeze of a driver at 2 to 8 m/s put its car back up to 4.7 m on the
# partner's screen (rc-041d, vehicle-freeze's first head): too little for the
# eye at the 8 m/s of ride-frozen, a car going backwards at a walk.
# To look at, from the seat: the car never goes back.
DRIVE_SPEED=2.5
source tools/scenarios/ride-frozen.sh
