# Soak: the game hosts a simulated guest (PERSONA, default chaos: bad timing, leaving, vanishing, a lossy link; SEED; MINUTES, default 10): the game's world answers every request by its rules, nothing the referee rejects, and its log's watches quiet (records, controllers, cars twice, crash dumps)
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# Its watches: tools/soak-watch.py. For an instance that stands empty (T24):
# `touch` the file it names and it ends within some 20 s, with its verdict
# for the minutes it had.
ensure host
# The guest's V lines voiced on its puppet: mock ids, in no scene's
# screenplay, so their clips are not played on its face (fpp-poses.md,
# "V's face").
allow_fallback 'v lipsync'
# A conversation listened in waits on its owner's choice: its picks are
# read, not its options, an engine limit (the game's one choice widget:
# scene-replay.md §14).
allow_fallback 'listen hub'
# (The simulated player goes down at times and sends no body pose.)
allow_fallback 'downed pose'
# The chaos guest vanishes without a goodbye on purpose; while its region is
# held (a boss of its world fighting) its game runs our area, and a touch on
# a prop there in the seconds before its link times out is asked of a game
# that is gone: put back after 2 s, the designed path for a silent owner
# (2026-12-22: four, all asked after it vanished). The registry keeps no
# times, so this cannot be limited to its absence.
allow_fallback 'prop put back'
# Our V takes its hits but never goes down: unattended, it went down with
# the guest's and the lost session's death screen paused this world for
# the rest of the soak (2026-12-05; the death screen: revive-lost).
cmd god immortal
give_way=$cache/soak.stop
rm -f "$give_way"
note "to end it early, with its verdict: touch $give_way"
began_there=$(remote 'date +%s')
# watches: the log's own, a line each, and the dumps the game wrote since.
watches() {
  local bad=0 dumps
  synced
  mkdir -p "$out"
  since >"$out/soak.log"
  tools/soak-watch.py "$out/soak.log" >"$out/watches.txt" || bad=1
  sed 's/^/  watch: /' "$out/watches.txt"
  dumps=$($game crash-dumps "$began_there" </dev/null) || dumps='its dumps could not be read'
  if [ -n "$dumps" ]; then bad=1; fi
  echo "  watch: $([ -n "$dumps" ] && echo "FAIL dumps: $dumps" || echo 'ok   dumps: none')"
  return "$bad"
}
game_ip=$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')
peer sim --role join "$game_ip:27450" --persona "${PERSONA:-chaos}" --seed "${SEED:-1}" --minutes "${MINUTES:-10}"
expect_peer 'sim: in the session as player [0-9]+' 30
expect 'joined \(player [0-9]+' 30
soaked=$SECONDS length=$((${MINUTES:-10} * 60 - 30)) next=60 asked=''
while ((SECONDS - soaked < length)); do
  if [ -e "$give_way" ]; then
    asked=1
    break
  fi
  # Each minute two lists of the cars, 5 s apart: one twice on the way out
  # is no double.
  if ((SECONDS - soaked >= next)); then
    next=$((next + 60))
    for _ in 1 2; do
      $game cmd street list >/dev/null || {
        watches || true
        fail "command not taken after $(((SECONDS - soaked) / 60)) min: street list"
      }
      pause 5 # settle: between the two lists, and the wait's own step
    done
  else
    pause 2 # settle: the soak itself, looked at every 2 s
  fi
done
note "soaked $(((SECONDS - soaked) / 60)) of ${MINUTES:-10} min${asked:+, asked to give way}"
happened "$((SECONDS - soaked))" 'seconds played beside the simulated game'
[ -z "$asked" ] || pkill -x tandem-peer || true
# Where the guest's prop words went, for the log: the rests the plugin heard
# (late, or the record's already) against those our script put, and the
# host's refusals line (2026-12-22: 23 of 40 rests never put).
cmd props
reject 'watchdog: game thread silent'
reject 'consistency: puppet of player'
reject_peer 'sim-check: '
expect_peer 'sim summary: .* 0 violation\(s\)' 90
# (Off only now: off before the wait, with its fight still on, our V went
# down at 1 % and died 29 s later, two games' logs of 2026-12-22; the passes
# too ended "not playing".)
cmd god heal
cmd god off
rm -f "$give_way"
watches || fail "a watch of the log: $(grep -m1 '^FAIL' "$out/watches.txt" || echo 'a crash dump')"
