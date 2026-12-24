# The trailer's shots share this (tools/showcase/shots.txt): sourced by
# each shot, itself sourced by tools/scenario.sh (TANDEM_SCENARIO_DIR), so
# the scenario helpers are at hand (ensure, partner_join, at, pat, pwalk,
# take_car, cmd, pcmd, expect, pause).
# shellcheck shell=bash disable=SC2154,SC2034
take=${SHOWCASE_TAKE:-1}
recording=()

# The session every shot starts from: our game hosts as Nova, the partner
# joins as Rook (the test roles' names are not shown); scene_test on both
# so no shot restarts a game for its keys. Both immortal (a take is not
# lost to a stray shot), the police kept out; the hour by the co-op time
# skip: SHOWCASE_HOUR (o'clock, from wherever the clock is), else
# SHOWCASE_SKIP hours on (3).
showcase_session() {
  ensure host name=Nova scene_test=on
  # (SHOWCASE_PARTNER_KEYS: the call's shots ask Rook's consent to a link,
  # link=ask, so that Nova's call rings on its phone.)
  PARTNER_KEYS="name=Rook scene_test=on${SHOWCASE_PARTNER_KEYS:+ $SHOWCASE_PARTNER_KEYS}"
  partner_join
  cmd god on
  pcmd god on
  cmd police off
  expect 'police: off for the test' 5
  pcmd police off
  if [ -n "${SHOWCASE_HOUR:-}" ]; then
    # The clock runs on between shots (a test reset keeps it, the game's
    # hour passes 8 times faster than ours): skipped to the hour wanted
    # from where it is, estimated from the last time the world was shared,
    # then read off the skip and put right once if it missed.
    local hours
    hours=$(hours_to "$SHOWCASE_HOUR" "$(clock_now)")
    if [ "$hours" -gt 0 ] && [ "$hours" -lt 22 ]; then
      showcase_skip "$hours"
    fi
    local reached
    reached=$(since | grep -oE 'activities: asked to skip [0-9]+ -> [0-9]+ s' | tail -1 | grep -oE '[0-9]+ s$' | grep -oE '^[0-9]+')
    if [ -n "$reached" ]; then
      hours=$(hours_to "$SHOWCASE_HOUR" "$reached")
      note "the clock after the skip: $(((reached % 86400) / 3600)) h $(((reached % 3600) / 60)) min"
      # Over an hour before the hour wanted, or over 2 h past it: once more.
      if [ "$hours" -gt 0 ] && [ "$hours" -lt 22 ]; then
        showcase_skip "$hours"
      fi
    fi
  elif [ "${SHOWCASE_SKIP:-3}" != 0 ]; then
    showcase_skip "${SHOWCASE_SKIP:-3}"
  fi
  # A day shot's sky: a weather of the game's list, as a mod would set it;
  # the partner blends to ours over 10 s (pair-world). False when the sky
  # is that already (a test reset keeps the weather).
  if [ -n "${SHOWCASE_WEATHER:-}" ]; then
    cmd weather mod "$SHOWCASE_WEATHER"
    expect 'weather mod: .* set as a mod would \((true|false)\)' 5
    pause 12
  fi
}

# showcase_skip HOURS: the co-op time skip, asked by Nova, taken by Rook.
# shellcheck disable=SC2329 # (called by showcase_session)
showcase_skip() {
  mark
  pmark
  cmd skip ask "$1"
  expect 'activities: asked to skip [0-9]+ -> [0-9]+ s' 5
  expect_partner 'activities: player 1 asks to skip' 10
  pcmd skip accept
  expect 'activities: time skip [0-9]+ of player 1 ended: applied' 20
  pause 30 # settle: the skip's loading screen and the partner's 10 s blend to our weather (pair-world)
}

# The game's clock now (seconds), as our game last shared it ("world:
# shared time N s", World.reds) and run on since at 8 game seconds a
# second (minutes off if the game paused since; the skip's own line says).
clock_now() {
  remote "cd '$dir'; f=\$(ls -t red4ext/logs/tandem-*.log | head -1); grep -a 'world: shared time' \"\$f\" | tail -1; date '+%F %T'" |
    awk 'NR == 1 { at = substr($1, 2) " " substr($2, 1, 8); for (i = 1; i <= NF; i++) if ($i == "time") t = $(i + 1) }
      NR == 2 { now = $0 }
      END { cmd = "date -d \"" at "\" +%s"; cmd | getline a; close(cmd); cmd = "date -d \"" now "\" +%s"; cmd | getline n; close(cmd); printf "%d\n", t + (n - a) * 8 }'
}

# The whole hours a skip takes from game time SECONDS to within the hour
# before HOUR o'clock (0 when there already, 22 or 23 when up to 2 h past).
hours_to() { awk -v h="$1" -v t="$2" 'BEGIN { d = (h * 3600 - t % 86400 + 86400) % 86400; printf "%d\n", int(d / 3600) }'; }

# The instance a side runs on.
instance_of() { if [ "$1" = partner ]; then echo "$partner"; else echo "${TANDEM_INSTANCE:-a}"; fi; }

# notice_age GAMEDIR: the seconds since that game last said a degradation
# to its player (a fallback's first time, a state off: "Co-op fell back: …"
# on screen for 10 s, Degraded.reds), 999 when never.
notice_age() {
  remote "cd '$1'; f=\$(ls -t red4ext/logs/tandem-*.log | head -1); grep -aE 'degraded: (fallback [a-z ]+: |.* is off)' \"\$f\" | tail -1 | cut -c2-20; date '+%F %T'" |
    awk 'NR == 1 && NF == 2 { at = $0 } NR == 2 { now = $0 }
      END { if (at == "" || now == "") { print 999; exit } cmd = "date -d \"" at "\" +%s"; cmd | getline a; close(cmd); cmd = "date -d \"" now "\" +%s"; cmd | getline n; close(cmd); print n - a }'
}
# screen_clear ours|partner...: no co-op notice on those screens: waits out
# the 10 s of the last one said (a film shows no notice; the notice itself
# is right, the fallback registered: degradations.md).
screen_clear() {
  local side age dir_of wait_for=0
  for side in "$@"; do
    dir_of=$dir
    [ "$side" != partner ] || dir_of=$pdir
    age=$(notice_age "$dir_of")
    if [ "$age" -lt 11 ] && [ $((11 - age)) -gt "$wait_for" ]; then
      wait_for=$((11 - age))
    fi
  done
  if [ "$wait_for" -gt 0 ]; then
    note "a co-op notice on screen: $wait_for s more before the recording"
    pause "$wait_for"
  fi
}

# rec_start ours|partner...: these games' pictures and sounds recorded,
# each into SHOT-TAKE-SIDE (once no co-op notice shows on them).
rec_start() {
  local side
  screen_clear "$@"
  for side in "$@"; do
    tools/showcase/record.sh start "$(instance_of "$side")" "$name-$take-$side" || fail "no recording on $side's game"
    recording+=("$side")
  done
}

# rec_stop: every recording of this shot closed and copied here
# (.cache/showcase/clips/SHOT-TAKE-SIDE.mkv).
rec_stop() {
  local side
  for side in "${recording[@]}"; do
    tools/showcase/record.sh stop "$(instance_of "$side")" || true
    tools/showcase/record.sh fetch "$(instance_of "$side")" "$name-$take-$side" || fail "the $side clip did not come back"
  done
  recording=()
}
# A shot that fails mid-take leaves no recorder running on the game machine.
trap 'for s in "${recording[@]}"; do tools/showcase/record.sh stop "$(instance_of "$s")" >/dev/null 2>&1 || true; done; mirrors_stop; relay_stop' EXIT

# pilot_bg ours|partner FILE: a routine of the shot's own (written under
# $out) run by that game's pilot in the background; $! its pid.
pilot_file() {
  mkdir -p "$out"
  cat >"$out/$1.pilot"
  echo "$out/$1.pilot"
}
pilot_bg() {
  if [ "$1" = partner ]; then
    pgame pilot run "$2" >"$out/pilot-partner-$(basename "$2" .pilot).log" 2>&1 &
  else
    $game pilot run "$2" >"$out/pilot-$(basename "$2" .pilot).log" 2>&1 &
  fi
}

# A spot DIST m ahead of SPOT and SIDE m to its right (forward is
# (-sin yaw, cos yaw)), with yaw YAW: "x y z yaw".
offset() {
  spot "$1" | awk -v f="$2" -v s="$3" -v w="${4:-}" '{
    r = $4 * atan2(1, 1) / 45; fx = -sin(r); fy = cos(r)
    printf "%.2f %.2f %.2f %s\n", $1 + f * fx + s * fy, $2 + f * fy - s * fx, $3, (w == "" ? $4 : w)
  }'
}
# The yaw from A to B ("x y ..." each): the yaw that faces B from A.
yaw_to() { awk -v a="$1" -v b="$2" 'BEGIN { split(a, p, " "); split(b, q, " "); printf "%.0f\n", atan2(-(q[1] - p[1]), q[2] - p[2]) * 45 / atan2(1, 1) }'; }

# phone_call: Nova calls Rook as a player does, the phone's contacts list,
# Rook's row, Call; Rook's phone rings (the game's incoming call) and Rook
# answers; the call's choices up on both games (pair-phone-choices). Each
# beat held long enough to read. Needs Rook on link=ask (the call rings
# only on a game that asks).
phone_call() {
  # The link the join made: off on both, so that the call asks again.
  cmd comms unlink Rook
  pcmd comms unlink Nova
  pause 3 # settle: the unlink reaches both games before the call (no line when the link was off already)
  mark
  pmark
  cmd phone open
  expect 'phone: the contacts list shows 1 player\(s\) first' 10
  pause 2 # the list on screen, Rook first
  cmd phone pick Rook
  expect "phone: Rook's actions: Call \\| " 10
  pause 2 # Rook's row: Call, Trade, Join, Ask to join, optics
  cmd phone pick Call
  expect 'phone: Rook: Call chosen' 5
  expect_partner 'holocall: ringing from .*: the phone.s own call' 20
  pause 3 # Rook's phone rings: the game's incoming call with Nova's name
  pcmd comms accept
  expect_partner 'holocall: on the call with .*: the phone.s own call' 5
  expect 'choice: a call.s choices shown \(5 options\)' 15
  expect_partner 'choice: a call.s choices shown \(5 options\)' 15
  pause 3 # the call's choices on both screens
}

# (a142: staging teleports made again until they hold)
# shellcheck source=/dev/null
source tools/showcase/shots/hold.sh
# (a142, the coordinator 00:1x) Rook put beside our car first and its world
# loaded, only then "vehicle ride" (from 233 m away Rook's game loaded ~6 s
# while ours drew it standing through the roof: gunprobe 75); then until
# our game draws it seated (its right hand under 1 m in the report).
ride_near() {
  local p x y z w hz=''
  query p position
  read -r x y z w <<<"$p"
  pat "$(awk -v x="$x" -v y="$y" -v z="$z" -v w="$w" 'BEGIN { a = w * atan2(1, 1) / 45; printf "%.2f %.2f %.2f %.1f", x + 3 * cos(a), y + 3 * sin(a), z + 0.3, w + 90 }')"
  await_pvalue pworld = running 20 world
  pause 2
  pcmd vehicle ride
  expect_partner "vehicle ride: in player 1's car, seat seat_front_right" 10
  for _ in $(seq 1 12); do
    pause 1
    mark
    cmd puppet hands 2 >/dev/null 2>&1 || true
    pause 1
    hz=$(since | grep -aoE 'puppet hands: player 2: hand R \([-0-9.]+, [-0-9.]+, [-0-9.]+\)' | tail -1 | grep -oE '[-0-9.]+\)$' | tr -d ')')
    [ -n "$hz" ] && awk -v z="$hz" 'BEGIN { exit !(z < 1.0) }' && break
  done
  note "ride_near: the partner's hand at z ${hz:-?} on our game"
}

# ease STICK X Y SECS: a pilot's stick moved as a hand moves it: eased in
# and out over SECS (never one speed), a slight overshoot taken back at its
# end. Prints routine lines (for a pilot_file's here-document).
ease() {
  awk -v st="$1" -v x="$2" -v y="$3" -v s="$4" 'BEGIN {
    split("0.25 0.6 0.95 1 0.7 0.3", f, " ")
    for (i = 1; i <= 6; i++) printf "stick %s %.2f %.2f %.2f\n", st, x * f[i], y * f[i], s / 6
    printf "stick %s %.2f %.2f 0.12\nstick %s 0 0\n", st, -0.18 * x, -0.18 * y, st
  }'
}
