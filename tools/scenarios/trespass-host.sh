# As host: a guest's V crossing into a security area of ours is told to its security system as ours would be (its guards assess it, one that sees it raises the alarm), never our V
# shellcheck shell=bash disable=SC2317,SC2154
# Where: TRESPASS_AT (a fixture or "X Y Z"), else the restricted area of
# Watson's minor activity ma_wat_kab_03, where its sector places the area
# entity (2.50 sectors, `task re:sectors -- nodes --near -786 1941 120
# --class SecurityArea`, 2026-12-20): whether that point is inside its
# trigger is for the game to say (the log line below).
# To look at: the guards turning to the puppet, the area's alarm.
ensure host
cmd god on
at "${TRESPASS_AT:--845.29 1897.20 35.51}"
# The mock stands in front of our V (--mode front): it crosses in with us.
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female
expect 'joined \(player [0-9]+' 20
expect 'trespass: player [0-9]+ entered security area [^ ]+ \(type [0-9]+\): ' 40
shot trespass-host
cmd where
expect 'where: ' 5
reject 'watchdog: game thread silent'
