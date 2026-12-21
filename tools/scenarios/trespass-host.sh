# As host: a guest's V crossing into a security area of ours is told to its security system as ours would be (its guards assess it, one that sees it raises the alarm), never our V
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# Where: TRESPASS_AT (a fixture or "X Y Z"), else the first of two placed
# security areas whose trigger counts our V (2.50 sectors, `task re:sectors
# -- nodes --near -845 1897 120 --class SecurityArea`, 2026-12-20): the
# restricted area of Watson's minor activity ma_wat_kab_03 (a quest's
# sector: there only while its quest streams it; no trespass line at all
# there, 2026-12-20), then the area of the combat encounter ce_wat_kab_11
# (an exterior sector, always streamed). Whether a spot is inside a trigger
# is for the game to say: `trespass: our V entered security area` (debug).
# To look at: the guards turning to the puppet, the area's alarm.
ensure host
cmd god on
# The mock stands in front of our V (--mode front): it crosses in with us.
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female
expect 'joined \(player [0-9]+' 20
inside=''
for where in ${TRESPASS_AT:+"$TRESPASS_AT"} '-845.29 1897.20 35.51' '-907.84 1923.25 35.65'; do
  at "$where"
  if await 'trespass: our V entered security area [^ ]+ \(type [1-9]' 10 >/dev/null; then
    inside=$where
    break
  fi
  note "no security area counts our V at $where"
done
[ -n "$inside" ] || fail "no security area counted our V at any spot (none streamed there, or its trigger elsewhere)"
# The area's trigger's verdict on the puppet beside our V, every 2 s (debug).
expect 'trespass: security area [^ ]+ counts player [0-9]+.s puppet: ' 30
expect 'trespass: player [0-9]+ entered security area [^ ]+ \(type [0-9]+\): ' 40
shot trespass-host
cmd where
expect 'where: ' 5
reject 'watchdog: game thread silent'
