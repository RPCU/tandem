#!/usr/bin/env bash
# In-game scenarios: repeatable tests of the real game against the mock
# player, each a few steps with checks on what the game logs.
#
#   tools/scenario.sh list          the scenarios (tools/scenarios/*.sh)
#   tools/scenario.sh NAME...       run these, in order
#   tools/scenario.sh all           run every one, in tools/sweep.sh's order
#                                   (a sweep: tools/sweep.sh, with results)
#
# Every scenario starts from one known state: the mock player of the one
# before is stopped and its session's end waited for (teardown), what test
# reset cannot undo is repaired ("harness:" lines: repair), then
# tools/game.sh test-reset (V on foot, up, healed, at the test field, the
# tests' leftovers gone); a game that is not "ready" fails the scenario. A
# game started by `ensure` is reset too.
#
# A scenario is a bash file of steps:
#   ensure host|join [KEY=VALUE...]  the game runs this build in this role,
#                          with these extra tandem.ini keys (restarts
#                          only when needed: tools/game.sh ensure)
#   peer ARGS...           (re)start the mock player
#   peer2 ARGS...          a second mock player beside the first (more than
#                          two players; its log .cache/peer2.log; an
#                          instance's .cache/instances/NAME/peer2.log)
#   relay_here             a relay of the harness's own (tandem-relay serve,
#                          open to any host) on this machine, at its address
#                          on the route to the game machine, the game's port
#                          + 10: $RELAY (HOST:PORT), stopped with the
#                          scenario. RELAY given names another relay to use
#                          as it is (relay.rpcu.io: release.md); one naming
#                          this machine where nothing listens gets ours there
#   play NAME ARGS...      the mock player joins and replays a real V's play,
#                          recordings/play/NAME.tplay (tools/game.sh
#                          fetch-play), our V first teleported beside where it
#                          starts; without that file, it joins with ARGS (a
#                          synthetic --mode) instead. $played says which (1, 0)
#   host_world REPLAY ARGS...  the mock host the game (a guest) joins: a real
#                          host's recorded session, recordings/session/$SESSION
#                          .tsession (default city; tandem-peer join --record-
#                          session), our V first teleported beside its host's
#                          start, else the NPC recording REPLAY (- for none); the
#                          scenario's own ARGS on top. $sessioned says which
#   cmd TEXT               a tandem command in the game
#   at NAME|"X Y Z [YAW]"  our V teleported to a named spot (fixture:
#                          tools/scenarios/fixtures.txt) and settled there;
#                          spot NAME prints its X Y Z YAW, fixtures the names
#   find_spot KIND MIN MAX our V MIN to MAX m from a device of KIND, found in
#                          game ($found, $found_device, $found_class);
#                          at_device VAR KIND MIN MAX: at $VAR when set
#   pilot ROUTINE [FLAGS]  the test pilot plays ROUTINE on our real V
#                          (tools/pilot/routines/ROUTINE.pilot, through
#                          tools/game.sh pilot run): it walks, drives, fights
#                          while the mock player plays the other side; the
#                          scenario fails when the routine does. A scenario
#                          that uses it says "# needs the pilot" (all leaves
#                          those out unless PILOT=1)
#   expect REGEX [SECS]    a game log line since the scenario began (default
#                          30 s); fails at once if the watchdog reports a
#                          silent game thread
#   expect_from FILE LINE REGEX [SECS]  the same since an earlier mark
#                          ($mark_file $mark_line saved then): a line said
#                          before at re-marked past a loading screen
#   expect_peer REGEX [SECS]  the same in the mock player's log
#   expect_peer2 REGEX [SECS] the same in the second mock player's log
#   reject REGEX           no such game log line so far
#   reject_peer REGEX      no such mock player log line so far
#   query VAR WHAT [ARGS]  the game's own state (test query: health, item
#                          RECORD, money, fact NAME, journal PATH, position,
#                          mounted [player N|puppet], npc ID health) into VAR
#   expect_value V OP W    V = != ~ (ERE) < <= > >= W
#   expect_changed A B HOW B against A: down, up, same, changed, N, +N, -N
#   pause SECS             let time pass (still watching for a stall)
#   staged                 what the scenario needed is there (each V where it
#                          should be, the target in view…): a failure before it
#                          is "staging failed", one after it the test's. Not
#                          said: only a failure inside a staging helper
#                          (ensure, partner_join, at, pat, moved, find_spot,
#                          take_car, pwalk, stands…) is staging's
#   stands ours|partner "X Y Z [YAW]" [METRES] [DEGREES]  that V stands there
#                          now, asked of its game (2 m, 30 degrees)
#   shot NAME              a screenshot kept with the results
#   note TEXT              a line in the report
#   expect_degraded ID     the game runs without ID on purpose here (a state
#                          of docs/architecture/degradations.md: tandem.ini
#                          switched a path off): it must be in the game's
#                          registry at the end
#   allow_fallback ID      ID may be in it (a fallback this scenario takes on
#                          purpose, or cannot rule out), and the game may
#                          tell the mock player so
#   expect_story_lost      the guest's story may not be put back at the
#                          session's end (leave_checks: any other scenario
#                          fails on it)
# With TANDEM_USE_SAVES=1 only (off: no such line is read, every scenario
# starts as it always did):
# the save it starts from ("# save: NAME [fresh]" in its header; the partner's:
# "# partner save: NAME [fresh]"; tools/saves.sh, saves-library.md): loaded in
# the running game unless that game plays it already; fresh: loaded again for
# this scenario (what a load alone forgets: a network once scanned). The test
# reset still runs, then our V goes to the save's own place. A save that is not
# in the library here is said ("harness: save NAME is not here: …") and the
# scenario runs from the instance's own, staged as before. Without the line:
# the instance's own save, loaded back if another was there.
# A game this scenario changes past what a test reset puts back ("# spends
# the game" in its header): restarted by the next ensure; tools/sweep.sh
# runs it last in its group.
# Two real games ("# needs two games" on line 3; tools/sweep.sh leaves them
# out unless TANDEM_PARTNER names the other game, an instance of
# tools/instance.sh, two-instances.md "Scenarios on two games"): our game
# hosts, the partner joins it over the game machine's loopback, on its own
# port (TANDEM_PARTNER_PORT, default its own: tools/instance.sh port).
#   partner_join           the partner runs this build with co-op off, leaves
#                          any session, is reset (test reset) and joins ours
#   pcmd TEXT              a tandem command in the partner game
#   scene_info [partner] PATH  a scene's resource loaded and held on our game
#                          (or the partner's) before story scene play: the
#                          scene classifier reads it from the loader
#   pat NAME|"X Y Z [YAW]" the partner's V teleported there and settled
#                          (at, pat: a landing over 3 m lower than asked fails;
#                          `at SPOT lower`: where the ground is not known)
#   pmark                  the partner's log marked (expect_partner reads on)
#   expect_partner REGEX [SECS], reject_partner REGEX: its log since its mark
#   pquery VAR WHAT [ARGS] the partner's own state (test query)
#   compare CATEGORY [ENTITY]  both games' parity dumps at one moment
#                          (tools/world-compare.py --instances): no
#                          difference in CATEGORY (devices, glass, world,
#                          street: traffic lights…), for devices only that
#                          entity's (hex) when named; street needs a light
#                          both games know
#   pshot NAME             the partner's screenshot kept with the results
#                          (NAME-partner.png), as shot is ours
#   boss_fight RECORD NAME a boss fight on both games (bosses.md): RECORD
#                          (a Character record, kind:K or name:S, as `boss
#                          spawn` takes it) hostile 15 m ahead of our V, the
#                          partner beside it; its proxy, both boss bars,
#                          whom it attacks, the partner's hits on it, a weak
#                          spot broken here, its phase and its death on both,
#                          screenshot pairs NAME-*
#   At the end the partner too has run no hook beside its script tick and
#   nothing degraded the scenario did not declare; it leaves our session.
# Every scenario also rejects the mock player's `referee:` lines: the game
# broke a protocol or authority rule (docs/architecture/sim.md), and the game
# log's `threads: hook NAME ran beside the script tick` lines (the thread
# probe, docs/architecture/testing.md).
# And no silent fallback (docs/architecture/degradations.md): at its end the
# game's registry (tools/game.sh degraded) holds no state and no fallback the
# scenario did not declare, and the game told the mock player of none
# (`degraded: player N's game runs without: …` in its log).
# And the game still plays at the end, unless the scenario itself stops it or
# leaves to the main menu: one that died after the last line awaited passed.
# A failed check stops the scenario and keeps the evidence under
# .cache/scenarios/NAME-TIME/: the game's log since the start, the mock
# player's log, a screenshot and, when the game thread went silent, every
# thread's backtrace (tools/game.sh bt).
#
# The game restarts only when the build or the role changed (scripts
# are hot-reloaded: RedHotTools is installed on anya). Never run this while
# someone plays (AGENTS.md).
#
# Each run says where its seconds went ("time: …", kept in
# ~/.cache/tandem/run-times.tsv) and the list ends with the tested share: the
# test's own seconds over all of them (testing.md, "Where the minutes go").
# A run that failed before its test says "  STAGING FAILED (N s)" instead of
# "  FAILED (N s)" (`run` status 4): not passed all the same.
#
# TANDEM_GO_ON=1: a check of the test that does not hold (expect, reject,
# expect_value…) is written down as "MISS n", with both games' logs and
# pictures (miss-n*), and the scenario goes on; it fails at its end with all
# of them ("FAIL: n check(s) did not hold, the rest ran: …"). `soft CHECK…` in
# a scenario does so for one check in every run. What stays a stop: miss.
#
# TANDEM_INSTANCE=NAME runs them on instance NAME of tools/instance.sh
# (tools/game.sh): its folder and port, the mock players' logs in
# .cache/instances/NAME/, evidence in .cache/scenarios/NAME-TIME-on-NAME/. A
# scenario's ADDRESS:27450 for the mock player becomes this game's port; its
# `pkill` stops only the mock players started for this game (tools/peers.sh).
# shellcheck disable=SC2029,SC2034 # (SC2034: $played, $peer_log are read by the scenarios it sources)
set -euo pipefail
cd "$(dirname "$0")/.."

game=tools/game.sh
host=${GAME_HOST:-anya}
# Which game: instance, dir, port, cache (the local folder of its mock
# players' logs).
instance='' dir='' port='' cache='' run_log='' cmd_fn=''
where=$($game where) || exit 2
eval "$where"
export GAME_DIR=$dir
peer_log=$cache/peer.log
suffix=''
[ "$instance" = main ] || suffix=-on-$instance

# One connection for every call, as tools/game.sh's (TANDEM_SSH_MUX=0: off).
ssh_mux=()
if [ "${TANDEM_SSH_MUX:-1}" != 0 ] && mkdir -p "$HOME/.cache/tandem"; then
  ssh_mux=(-o ControlMaster=auto -o "ControlPath=$HOME/.cache/tandem/ssh-%C" -o ControlPersist=300)
fi
remote() { ssh "${ssh_mux[@]}" "$host" "$@"; }
# `… | has ARGS`: grep -q ARGS that reads its input to the end. Under
# pipefail, `since | grep -q` whose first match lies more than a pipe's
# buffer (64 KiB) before the end returns 141 (the writer dies of SIGPIPE),
# and a poll read the match as none (travel, three-players, b29).
has() { grep -q "$@" && {
  cat >/dev/null
  return 0
}; }
# fresh_vrecord: no co-op record of our V on disk (vrecord*.txt, the trip
# home's), on our game and the partner's; run removes it before every
# scenario. One an earlier scenario left (a guest in the host's world
# that failed mid-session, before its trip home), its baseline taken after
# that game's gains, meets the next start's save, which never had them, and
# is held: `v record held` in an unrelated scenario (revive-peer after
# own-hustle-home failed, instance c, 2026-12-06). Test reset reads the
# record again (TestReset.reds), so one a load already took waits no more.
# (find, not rm with two globs: the game machine's shell is zsh, where one
# that matches nothing cancels the command, and no .bak left every record.)
# The partner's only for a scenario that plays it ("# needs two games"): a
# sweep names the partner for every scenario of ours while it runs its own
# mock ones, and hostworld-crash-facts' record on c, left by its kill for
# the restart to give, went with our revive-game's start on a (2026-12-22).
fresh_vrecord() {
  remote "find '$dir/red4ext/plugins/tandem' -maxdepth 1 -name 'vrecord*.txt*' -delete" || true
  if [ -z "$partner" ] || ! grep -q '^# needs two games' "$1"; then return 0; fi
  remote "find '$pdir/red4ext/plugins/tandem' -maxdepth 1 -name 'vrecord*.txt*' -delete" || true
}
# (In the background: exec, so that $! is ssh itself and a kill stops it.)
remote_exec() { exec ssh "${ssh_mux[@]}" "$host" "$@"; }

# This game's mock players: tools/peers.sh. Scenarios stop them with
# pkill -x tandem-peer (or -f a pattern): only those this harness started for
# this game, by process id, with pkill's exit status.
# shellcheck source=tools/peers.sh disable=SC1091 # (checked by itself)
source tools/peers.sh
pkill() {
  local pids
  pids=$(own_peers "$@")
  [ -n "$pids" ] || return 1
  # shellcheck disable=SC2086 # a list of pids
  kill $pids
}
peers_running() { [ -n "$(own_peers -x tandem-peer)" ]; }

# The game's log, streamed: every check reads the log since the mark. Asked
# of the game machine, each read was an ssh round trip carrying the whole
# log since the mark, twice a second per check; instead one `tail -F` per
# log (over the shared connection, from the mark on) copies its lines here
# as the game writes them ($cache/mirror/), and the checks read that copy
# every 0.1 s: they answer as soon as a line comes. Only complete lines are
# read (one still being written waits for the next read). Before a check
# that a line did not come (reject, at_most, the end's checks), before a
# count a later read compares with (query's earlier answers) and before the
# evidence, the copy catches up with the game machine's line count
# (mirror_sync). Its stream gone or behind: read on the game machine, as
# before.
# The game's log rotates at 10 MB: PATH is a new, short file then, what it
# held PATH's .1.log. A place in the log is its line's number over all these
# files, from the one PATH was when first looked at (log_origin, its inode):
# the stream, the reads without it and every mark count so. Counted in the
# new file alone, a mark set after a rotation pointed at old lines of the
# stream's copy, and one of those answered the next check.
declare -A mirror_pid=() mirror_base=() mirror_out=() log_origin=()
mirror_dir=$cache/mirror
# For the remote shell: log_files PATH INODE names those files, oldest first;
# log_span: INODE, their lines, the lines before the newest one.
# shellcheck disable=SC2016 # (expanded there)
log_fn='log_files() { find "$(dirname "$1")" -maxdepth 1 \( -name "$(basename "$1")" -o -name "$(basename "$1" .log).[0-9]*.log" \) -printf "%T@ %i %p\n" | sort -n | sed "s/^[^ ]* //" | sed -n "/^$2 /,\$p" | sed "s/^[^ ]* //"; }; log_span() { local o t=0 b=0 n f; o=${2:-$(stat -c %i "$1")}; log_files "$1" "$o" | { while IFS= read -r f; do n=$(wc -l <"$f"); b=$t; t=$((t + n)); done; echo "$o $t $b"; }; }; '
# log_look PATH: $log_lines and $log_before as they are now.
log_lines=0 log_before=0
log_look() {
  local origin
  read -r origin log_lines log_before < <(remote "$log_fn log_span '$1' '${log_origin[$1]:-}'") || return 1
  [ -n "${log_before:-}" ] || return 1
  log_origin[$1]=$origin
}
# log_rest PATH FROM: its lines after line FROM, read on the game machine.
log_rest() {
  if [ -n "${log_origin[$1]:-}" ]; then
    remote "$log_fn log_files '$1' '${log_origin[$1]}' | tr '\n' '\0' | xargs -0 cat | tail -n +$(($2 + 1))"
  else
    remote "tail -n +$(($2 + 1)) '$1'"
  fi
}
# mirror PATH FROM: PATH (on the game machine) streamed from its line FROM+1
# (from the newest file's first, when FROM is in an older one).
mirror() {
  local path=$1 from=$2 pid=${mirror_pid[$1]:-}
  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null && [ "${mirror_base[$path]}" -le "$from" ]; then return 0; fi
  [ -z "$pid" ] || kill "$pid" 2>/dev/null || true
  [ -z "${mirror_out[$path]:-}" ] || rm -f "${mirror_out[$path]}"
  log_look "$path" || return 0
  ((from >= log_before)) || from=$log_before
  mkdir -p "$mirror_dir"
  mirror_out[$path]=$mirror_dir/$(printf '%s' "$path" | md5sum | cut -c1-12)-$from-$$.log
  # (A scenario is stopped at 900 s: the stream ends by then on its own too.)
  remote_exec "exec timeout ${MIRROR_MAX:-1200} tail -s 0.1 -n +$((from - log_before + 1)) -F '$path' 2>/dev/null" </dev/null >"${mirror_out[$path]}" 2>/dev/null &
  mirror_pid[$path]=$! mirror_base[$path]=$from
}
# log_at PATH: $log_lines, all there are so far.
log_at() {
  if mirror_alive "$1"; then mirror_sync "$1"; fi
  if mirror_alive "$1"; then
    log_lines=$((mirror_base[$1] + $(wc -l <"${mirror_out[$1]}")))
  else
    log_look "$1" || fail "the game's log cannot be read: $1"
  fi
}
mirror_alive() { [ -n "${mirror_pid[$1]:-}" ] && kill -0 "${mirror_pid[$1]}" 2>/dev/null; }
# mirrored PATH FROM: its complete lines after line FROM; status 1 (nothing
# printed) when no stream holds them.
mirrored() {
  local path=$1 from=$2 n
  mirror_alive "$path" && [ "${mirror_base[$path]}" -le "$from" ] || return 1
  n=$(wc -l <"${mirror_out[$path]}")
  from=$((from - mirror_base[$path]))
  ((n > from)) || return 0
  sed -n "$((from + 1)),${n}p" "${mirror_out[$path]}"
}
# mirror_sync PATH: the copy holds every line the game machine has (3 s at
# most; else its stream is dropped and reads go to the game machine).
mirror_sync() {
  local path=$1 i
  mirror_alive "$path" || return 0
  log_look "$path" || return 0
  for i in $(seq 1 30); do
    (($(wc -l <"${mirror_out[$path]}") + mirror_base[$path] >= log_lines)) && return 0
    sleep 0.1
  done
  echo "  harness: the log's stream of $path is behind: read on the game machine"
  kill "${mirror_pid[$path]}" 2>/dev/null || true
  unset "mirror_pid[$path]"
}
mirrors_stop() {
  local path
  for path in "${!mirror_pid[@]}"; do kill "${mirror_pid[$path]}" 2>/dev/null || true; done
  for path in "${!mirror_out[@]}"; do rm -f "${mirror_out[$path]}"; done
  return 0
}
# A check's poll: 0.1 s on the streamed copy, 0.5 s when it reads the game
# machine.
nap() { if mirror_alive "$1"; then sleep 0.1; else sleep 0.5; fi; }

# The game log's lines since the mark (its file and line count at the start).
mark_file='' mark_line=0 referee_from=0 peer_mark=0
mark() {
  mark_file=$(remote "cd '$dir'; ls -t red4ext/logs/tandem-*.log | head -1")
  log_at "$dir/$mark_file"
  mark_line=$log_lines
  peer_mark=$(wc -l <"$peer_log" 2>/dev/null || echo 0)
  mirror "$dir/$mark_file" "$mark_line"
}
# (Not the test reset's own lines: "test reset: ready (on foot, …)" would
# answer a scenario's 'on foot'.)
since() {
  { mirrored "$dir/$mark_file" "$mark_line" || log_rest "$dir/$mark_file" "$mark_line"; } |
    { grep -av '] \[script\] test reset: ' || true; }
}
# run_lines [partner]: the game's whole log since it started, its rotated
# files too, whatever the mark: only for what a game says once a run (its
# start, a root the freeze names once). An earlier scenario's line answers.
run_lines() {
  local of=$dir
  [ "${1:-}" != partner ] || of=$pdir
  remote "$run_log cd '$of'; run_log"
}
synced() { mirror_sync "$dir/$mark_file"; }

# ---- where a run's seconds go ----
# One clock over the phases of a run (testing.md, "Where the minutes go"):
# before (the last one's end, repairs), reset, start (ensure), join
# (partner_join), staging (the helpers that bring V, its car and its target
# in place), test (everything else), end (the checks after the scenario).
# The outermost helper names the phase; `staged` ends the staging.
phase_now='' phase_from=0 phase_depth=0 phase_test=''
declare -A phase_ms=()
now_ms() {
  local t=${EPOCHREALTIME/[.,]/}
  echo $((t / 1000))
}
phase() { # NAME: the seconds since the last call go to the phase that ends
  local at
  at=$(now_ms)
  [ -z "$phase_now" ] || phase_ms[$phase_now]=$((${phase_ms[$phase_now]:-0} + at - phase_from))
  phase_now=$1 phase_from=$at
}
in_phase() { # NAME COMMAND…: COMMAND's seconds are NAME's
  local _ph_status=0 _ph_was=$phase_now _ph_name=$1
  shift
  if ((phase_depth > 0)) || [ -z "$phase_now" ]; then
    "$@"
    return
  fi
  phase "$_ph_name"
  phase_depth=1
  # (Not `|| …`: errexit would be off in all of COMMAND.)
  "$@"
  _ph_status=$?
  phase_depth=0
  phase "$_ph_was"
  return "$_ph_status"
}
staged() {
  phase_test=1
  echo "  staged: from here on, the test"
}
# A failure now is the staging's: inside a helper of it, or before `staged`
# in a scenario that says it. Never a start's, a reset's or a join's: our mod
# does those too, and one that fails now and then must be seen (a sweep runs
# a staging failure once more).
# (Said in the file it sources too: seat-exit-one-reseat's "not decided" was
# a failure, 2026-12-24.)
says_staged() {
  local from
  grep -qE '^ *staged *(#.*)?$' "$1" && return 0
  from=$(sed -nE 's/^[[:space:]]*(source|\.) (tools\/scenarios\/[^ ]+).*/\2/p' "$1" | head -1)
  [ -n "$from" ] && [ -f "$from" ] && says_staged "$from"
}
in_staging() {
  [ -z "$phase_test" ] || return 1
  case $phase_now in
  staging) true ;;
  test) says_staged "${scenario_file:-/dev/null}" ;;
  *) false ;;
  esac
}
phase_report() { # the run's "time:" line (its trap: a failure's too)
  local p line=''
  [ -n "$phase_now" ] || return 0
  phase ''
  for p in before reset start join staging test end; do
    line+="$p $(((${phase_ms[$p]:-0} + 500) / 1000)), "
  done
  echo "  time: ${line%, } s"
  mkdir -p "$cache"
  for p in before reset start join staging test end; do printf '%s ' "${phase_ms[$p]:-0}"; done >"$cache/phases"
}

out=''
# keep_dead COMMAND WHO PREFIX: a game that takes no command keeps what it
# left before anything stops it (tools/game.sh crash-evidence: the process,
# its threads' CPU and stacks, a screenshot, the engine's dumps, the kernel's
# log). Nothing for one that answers.
keep_dead() {
  local said at
  said=$($1 crash-evidence </dev/null 2>/dev/null) || return 0
  while IFS= read -r at; do echo "  $2 is silent: $at"; done <<<"$said"
  at=$(sed -n 's/^crash-evidence: //p' <<<"$said")
  echo "$at" >>"$out/crash-evidence.txt"
  cp "$at/bt.txt" "$out/$3bt.txt" 2>/dev/null || true
}
# miss MESSAGE [PATTERN]: a check that did not hold. It ends the scenario, as
# fail does, unless the run goes on (TANDEM_GO_ON=1, or `soft CHECK…` for one
# check): then the miss is written down, both games' logs and pictures kept,
# and the scenario fails at its end with the list of all of them. (Round 1,
# 2026-12-24: five of eight stops were a wrong expectation, and hid what came
# after.) Hard all the same: a miss of the staging, one without which the
# rest means nothing (no session, no body), a game that takes no command,
# and the ninth.
# happened N WHAT: the occasion the scenario judges came, N times ("4 nodes
# that differed", "17 shots fired at it"), said in its result and the
# sweep's. None is no verdict, never a pass: a run passed on 0 switched,
# another on a blocked view (2026-12-24). The occasion, never the effect:
# whether our mod switched them is an expect of its own, and a failure; 0
# "nodes switched" here would call that fault the staging's.
no_verdict=''
happened() {
  [[ ${1:-} =~ ^[0-9]+$ ]] && [ -n "${2:-}" ] || fail "happened N WHAT: got '${1:-}' '${2:-}'"
  if [ "$1" = 0 ]; then
    no_verdict=1
    fail "no verdict, nothing happened to judge: 0 $2"
  fi
  mkdir -p "$out"
  echo "$1 $2" >>"$out/happened.txt"
  echo "  HAPPENED: $1 $2"
}
happened_said() { [ ! -s "$out/happened.txt" ] || paste -sd';' "$out/happened.txt" | sed 's/;/; /g'; }
# (`happened` in the scenario's file or the one it sources.)
says_happened() {
  local from
  grep -qE '^ *happened ' "$1" && return 0
  from=$(sed -nE 's/^[[:space:]]*(source|\.) (tools\/scenarios\/[^ ]+).*/\2/p' "$1" | head -1)
  [ -n "$from" ] && [ -f "$from" ] && says_happened "$from"
}
go_on=${TANDEM_GO_ON:-0}
hard_miss='joined|in the session|hosting|world loaded|playing|controller (attached|handed)'
soft() {
  local go_on=1
  "$@"
}
missed() { if [ -s "$out/misses.txt" ]; then wc -l <"$out/misses.txt"; else echo 0; fi; }
miss() {
  local n
  if [ "$go_on" != 1 ] || in_staging || [ "$phase_now" != test ] || has -E "$hard_miss" <<<"${2:-}"; then
    fail "$1"
  fi
  if $game crash-evidence </dev/null >/dev/null 2>&1; then fail "$1"; fi
  if [ -n "${partnered:-}" ] && pgame crash-evidence </dev/null >/dev/null 2>&1; then fail "$1"; fi
  mkdir -p "$out"
  n=$(($(missed) + 1))
  tr '\n\t' '  ' <<<"$1" | cut -c1-240 >>"$out/misses.txt"
  echo "  MISS $n: $1"
  since >"$out/miss-$n.log" 2>/dev/null || true
  $game shot "miss-$n" >/dev/null 2>&1 && cp "$cache/shots/miss-$n.png" "$out/" || true
  if [ -n "${partnered:-}" ]; then
    psince >"$out/miss-$n-partner.log" 2>/dev/null || true
    n=$(pgame shot "miss-$n-partner" 2>/dev/null) && cp "$n" "$out/" || true
  fi
  [ "$(missed)" -lt 9 ] || fail 'the ninth check that did not hold: stopped here'
}
# misses_end: the scenario ran to its end; it passes only without a miss.
misses_end() {
  local n
  n=$(missed)
  [ "$n" -gt 0 ] || return 0
  fail "$n check(s) did not hold, the rest ran: $(paste -sd'|' "$out/misses.txt" | sed 's/|/ | /g')"
}
# judge_logs OURS [PARTNER]: what a player saw go wrong in them, whatever the
# scenario was about (tools/run-judge.py). It says so ("  JUDGE: …", counted
# in a sweep's summary); the scenario's verdict stays its own.
judge_logs() {
  local logs=("$1")
  [ ! -s "${2:-}" ] || logs+=("$2")
  timeout 60 python3 tools/run-judge.py --brief "${logs[@]}" 2>/dev/null | sed -n 's/^FAIL /  JUDGE: /p' || true
}
# judge_pass: a scenario that held its checks; the logs are kept only when the
# judge has something to say.
judge_pass() {
  local said slices=$cache/judge
  mkdir -p "$slices" && rm -f "$slices"/*.log
  since >"$slices/game.log" 2>/dev/null || true
  [ -z "${partnered:-}" ] || psince >"$slices/partner.log" 2>/dev/null || true
  said=$(judge_logs "$slices/game.log" "$slices/partner.log")
  [ -n "$said" ] || return 0
  mkdir -p "$out" && cp "$slices"/*.log "$out/"
  echo "$said"
  echo "  JUDGE: the logs: $out"
}
fail() {
  local _staging=''
  ! in_staging || _staging=1
  # (Not when a check missed before: a miss outweighs a missing count.)
  [ -z "$no_verdict" ] || [ "$(missed)" -gt 0 ] || _staging=1
  # (What missed before a hard stop, in its line: the sweep reads that.)
  if [ "$(missed)" -gt 0 ] && [[ $1 != *'did not hold'* ]]; then
    echo "  FAIL: $1 (and $(missed) check(s) before it did not hold: $(paste -sd'|' "$out/misses.txt" | sed 's/|/ | /g' | cut -c1-400))"
  else
    echo "  FAIL: $1"
  fi
  mkdir -p "$out"
  synced >/dev/null 2>&1 || true
  [ -z "${partnered:-}" ] || psynced >/dev/null 2>&1 || true
  since >"$out/game.log" 2>/dev/null || true
  tail -n +$((peer_mark + 1)) "$peer_log" >"$out/peer.log" 2>/dev/null || true
  [ -z "${partnered:-}" ] || psince >"$out/partner.log" 2>/dev/null || true
  [ -z "$piloted" ] || cp "$cache/pilot.log" "$out/pilot.log" 2>/dev/null || true
  keep_dead "$game" 'our game' ''
  [ -z "${partnered:-}" ] || keep_dead pgame "the partner's game" partner-
  $game shot "scenario-fail" >/dev/null 2>&1 && cp "$cache/shots/scenario-fail.png" "$out/" || true
  # The stall report (plugin/src/stall.hpp): the net thread stopped too, so
  # no watchdog line came; its stacks are in it.
  remote "cat '$dir/red4ext/plugins/tandem/stall.log'" >"$out/stall.log" 2>/dev/null || true
  [ -s "$out/stall.log" ] || rm -f "$out/stall.log"
  if grep -q 'watchdog: game thread silent' "$out/game.log" 2>/dev/null ||
    { [ -f "$out/stall.log" ] && ! tail -1 "$out/stall.log" | has ' is back after '; }; then
    [ -s "$out/bt.txt" ] || { $game bt >/dev/null 2>&1 && cp "$cache/re/bt.txt" "$out/bt.txt"; } || true
    echo "  the game thread stopped: backtraces in $out/bt.txt"
  fi
  judge_logs "$out/game.log" "$out/partner.log"
  echo "  evidence: $out"
  # Ends the scenario (it runs in a subshell of its own); 4: before its test.
  [ -z "$_staging" ] || exit 4
  exit 1
}

# The game thread is stalled when its last watchdog line since the mark is
# "silent" and has stayed so for 45 s: a loading screen (fast travel, a
# death and reload, a dive) silences it for a while and "back" follows.
stall_since=''
stalled() {
  if [ "$(since | grep -o 'watchdog: game thread [a-z]*' | tail -1)" != 'watchdog: game thread silent' ]; then
    stall_since=''
    return 1
  fi
  [ -n "$stall_since" ] || stall_since=$SECONDS
  ((SECONDS - stall_since >= 45))
}

# shellcheck disable=SC2329 # (ensure_game, below)
ensure() {
  local output status=0
  case " $* " in *" host_world=on "*) own_world_ours=0 ;; esac
  output=$($game ensure "$@" 2>&1) || status=$?
  while IFS= read -r line; do echo "  $line"; done <<<"$output"
  if grep -q 'redscript compile errors' <<<"$output"; then
    echo "  ABORT: the scripts do not compile, every scenario would fail"
    exit 3
  fi
  [ "$status" = 0 ] || fail "the game is not running this build as $1"
  # A fresh start: everything in the new log belongs to this scenario. Else
  # the mark before the test reset stays: what the reset has the game say
  # again (a session's rules, comms, our level, the HUD's layout) is the
  # scenario's to read.
  if grep -q '^launched' <<<"$output"; then
    mark
    mark_line=0
    mirror "$dir/$mark_file" 0
  elif [ -z "$mark_file" ]; then
    mark
  fi
  # The test reset ensure ran (at a start or not) may teleport V to the
  # test field through a loading screen whose "silent" line comes 5 s after
  # (coop on instance b, 2026-11-22): wait it out. The scenario still reads
  # from its mark (the session's first lines are its to read): only the
  # hang check starts after it (boot_line).
  local teleport since_t silent back start=$SECONDS
  teleport=$(remote "cd '$dir'; grep -n 'elsewhere: a teleport' '$mark_file' | tail -1 | cut -d: -f1")
  if [ -n "$teleport" ]; then
    while ((SECONDS - start < 30)); do
      since_t=$(remote "cd '$dir'; tail -n +$teleport '$mark_file'")
      silent=$(grep -cE 'watchdog: game thread (silent|paused)' <<<"$since_t" || true)
      back=$(grep -c 'watchdog: game thread back' <<<"$since_t" || true)
      if ((silent > 0 && back >= silent)) || ((silent == 0 && SECONDS - start >= 8)); then
        break
      fi
      sleep 1
    done
    log_at "$dir/$mark_file"
    boot_line=$log_lines
  fi
  # At the scenario's first ensure, the game running its build: alone.
  [ -n "$alone_checked" ] || {
    alone_checked=1
    alone
  }
}
# A recording a mock player replays (--replay FILE, --play-session FILE) is
# not in git: missing here, it is linked from the machine's shared copy
# (~/.cache/tandem/recordings/NAME), else the scenario fails. A mock host
# that replays nothing gives the game no NPC and no recorded player
# (presence-npc-voices waited for a puppet that never came, 2026-11-28).
# recording_fits FILE: this build's mock player reads all it needs of it. One of
# another build played in part: the scenario failed later for a wrong reason, or
# passed on nothing (npcs.rec under protocol 57, 2026-12-27). It fails here, and
# names the recording and what records it (tools/scenarios/recordings.txt).
recording_fits() {
  local said maker
  said=$(timeout 20 build/linux/peer/tandem-peer recording-check "$1" 2>/dev/null </dev/null | grep -m1 ' is of another build: ' || true)
  [ -n "$said" ] || return 0
  maker=$(awk -v f="$(basename "$1")" '$1 == f { $1 = ""; sub(/^ /, ""); print }' tools/scenarios/recordings.txt)
  case ${maker:-by hand} in
  'by hand') said+=' by hand (docs/architecture/recordings.md)' ;;
  *) said+=" with scenario $maker" ;;
  esac
  fail "$said"
}
recordings_here() {
  local shared=${XDG_CACHE_HOME:-$HOME/.cache}/tandem/recordings want=0 arg
  for arg in "$@"; do
    if [ "$want" = 1 ] && [ ! -f "$arg" ] && [ "$arg" != - ]; then
      if [ -f "$shared/$(basename "$arg")" ]; then
        mkdir -p "$(dirname "$arg")"
        ln -sf "$shared/$(basename "$arg")" "$arg"
        echo "  harness: $arg linked from $shared"
      else
        fail "no $arg here (recordings are not in git): copy it to $shared/$(basename "$arg") (recordings.md)"
      fi
    fi
    if [ "$want" = 1 ] && [ "$arg" != - ]; then recording_fits "$arg"; fi
    want=0
    case $arg in --replay | --play-session) want=1 ;; esac
  done
}
# Golden traces (TANDEM_GOLDEN=1: docs/architecture/recordings.md, "Golden
# traces"): each mock player's endpoint and the game's, kept on a pass in
# ~/.cache/tandem/golden/NAME/ (tools/golden.py keep) for tools/sweep.sh's
# replay-proven skip.
golden_n=0
golden_trace() { # (in this shell: its count goes on)
  golden_n=$((golden_n + 1))
  golden_file=$golden_tmp/peer-$golden_n.ttrace
}
# The run record (recordings.md, "The run record"): what the games wrote of
# this scenario's sessions, copied and noted after its verdict is said, in
# the background (one copy at a time; the next scenario's reset is longer):
# whatever becomes of it, the verdict stands. Its seconds and any trouble go
# to $cache/run-record.log, whose last line the next scenario shows.
# TANDEM_RUNS=0: neither that nor the mock players' traces (the games write
# theirs all the same: tandem.ini run_record).
runs_dir=${TANDEM_RUNS_DIR:-$HOME/.cache/tandem/runs}
runs_on() { [ "${TANDEM_RUNS:-1}" != 0 ] && [ "${TANDEM_GOLDEN:-0}" = 0 ]; }
runs_copy() { # NAME pass|fail START_MS END_MS PEERS-DIR
  local games=("$instance") free start=$SECONDS line
  free=$(df -Pk "$HOME" | awk 'NR == 2 { print int($4 / 1048576) }')
  if [ "${free:-0}" -lt 15 ]; then
    echo "run record: $1 not copied, $free GB free here"
    return 0
  fi
  timeout 60 "$game" fetch-runs "$runs_dir/sessions/$instance" "$(($3 / 1000))" ||
    echo "run record: $1: no copy from $instance"
  if [ -n "$partner" ] && grep -q '^# needs two games' "${TANDEM_SCENARIO_DIR:-tools/scenarios}/$1.sh"; then
    games+=("$partner")
    # (pgame's own environment: timeout runs no function.)
    GAME_DIR=$pdir TANDEM_INSTANCE=$partner TANDEM_GAME_PORT=$pport timeout 60 "$game" \
      fetch-runs "$runs_dir/sessions/$partner" "$(($3 / 1000))" ||
      echo "run record: $1: no copy from $partner"
  fi
  line=$(python3 tools/run-record.py note "$1" "$2" "$3" "$4" --peers "$5" "${games[@]}") ||
    line="run record: $1 not noted"
  echo "$line, $((SECONDS - start)) s"
}
runs_keep() { # NAME pass|fail START_MS: returns at once
  local end peers
  end=$(remote 'date +%s%3N' 2>/dev/null) && [ -n "$3" ] && [ -n "$end" ] || return 0
  mkdir -p "$runs_dir" "$cache"
  # The mock players' traces out of the way of this scenario's next run (one
  # still playing writes on in the moved file).
  peers=$golden_tmp-$3
  mv "$golden_tmp" "$peers" || return 0
  (
    set +e
    exec 9>"$runs_dir/.lock"
    flock -w 300 9 && runs_copy "$1" "$2" "$3" "$end" "$peers"
    rm -rf "$peers"
  ) </dev/null >>"$cache/run-record.log" 2>&1 &
  disown
}
# The mock player is of the deployed DLL's build, or the run says nothing: a
# mock of an older commit lacks the messages and flags the scenario reads
# (0.3.0 mocks beside 0.4.1's DLL in six trees, 2026-12-24). Refused, as the
# staging's failure, when core or vendor differs between the two commits, or
# peer does and the mock's is not the later one; a commit this repository
# does not know is refused too. A mock whose peer is this tree's own fits: CI
# builds the two of one head on sibling commits (d5dd319f0, 2026-12-26). (Not
# on any difference: a commit of scripts or docs changes the name alone.) A scenario that wants another build's mock
# says "# mock of another build".
build_re='[0-9]+\.[0-9]+\.[0-9]+(\+[0-9A-Za-z]+)?'
mock_build() { # the build's name in the binary (1.4 GB: read once, then kept)
  local bin=build/linux/peer/tandem-peer kept=$cache/mock-build now name
  now=$(stat -Lc '%s %Y' "$bin" 2>/dev/null) || return 0
  if [ "$(sed -n 1p "$kept" 2>/dev/null)" != "$now" ]; then
    name=$(LC_ALL=C grep -aoE -m1 '[0-9]+\.[0-9]+\.[0-9]+\+[0-9a-f]{7}' "$bin" | sed -n 1p || true)
    mkdir -p "$cache"
    printf '%s\n%s\n' "$now" "$name" >"$kept"
  fi
  sed -n 2p "$kept"
}
mock_checked=''
mock_fits() {
  [ -z "$mock_checked" ] || return 0
  mock_checked=1
  ! grep -q '^# mock of another build' "${scenario_file:-/dev/null}" || return 0
  local dll mock why='' d m
  # (The newest log that says it: a log moved on at 10 MB starts without.)
  dll=$(remote "cd '$dir'; for f in \$(ls -t red4ext/logs/tandem-*.log 2>/dev/null); do grep -m1 ' loaded (protocol' \"\$f\" && break; done" |
    sed -nE "s/.*\] tandem ($build_re) loaded \(protocol.*/\1/p" | sed -n 1p || true)
  mock=$(mock_build)
  [ "$mock" != "$dll" ] || [ -z "$dll" ] || return 0
  d=${dll#*+} m=${mock#*+}
  if [ -z "$dll" ]; then
    why="the game's log names no build"
  elif [ -z "$mock" ]; then
    why='the mock names no build'
  elif ! git cat-file -e "$d^{commit}" 2>/dev/null || ! git cat-file -e "$m^{commit}" 2>/dev/null; then
    why='a commit not known here'
  elif ! git diff --quiet "$d" "$m" -- core vendor; then
    why='core or vendor differs between them'
  elif ! git diff --quiet "$d" "$m" -- peer && ! git merge-base --is-ancestor "$d" "$m" &&
    ! git diff --quiet "$m" HEAD -- peer; then
    why="peer differs and the mock's is not the later one"
  fi
  if [ -z "$why" ]; then
    echo "  mock player $mock, DLL $dll: the same core"
    return 0
  fi
  phase staging
  phase_test=''
  fail "the mock player is tandem ${mock:-of no name}, the deployed DLL ${dll:-of no name}: $why (build or copy the DLL's tandem-peer)"
}
peer() {
  mock_fits
  recordings_here "$@"
  if [ "${TANDEM_GOLDEN:-0}" != 0 ] || runs_on; then
    golden_trace
    TANDEM_GOLDEN_TRACE=$golden_file $game peer "$@" | sed 's/^/  /'
  else
    $game peer "$@" | sed 's/^/  /'
  fi
  peer_mark=0 referee_from=0
}
# The relay scenarios' relay (relay_here, above): built here from relay/
# (go build: the Go cache makes it a second's work), its log
# $out/relay.log. Nothing outside the harness to start first: a RELAY
# naming this machine where none ran (b29-b32) failed coop-code and
# coop-host-id on every sweep.
# relay_here [FLAGS]: tandem-relay serve's own, after the harness's.
relay_pid=''
relay_here() {
  local anya_ip here_ip relay_port bin=build/linux/relay/tandem-relay i
  anya_ip=$(getent ahostsv4 "$host" | awk 'NR == 1 { print $1 }')
  here_ip=$(ip -4 -o route get "$anya_ip" | awk '{ for (i = 1; i < NF; i++) if ($i == "src") print $(i + 1) }')
  [ -n "$here_ip" ] || fail "no address of this machine on the route to $host"
  if [[ -n ${RELAY:-} ]]; then
    case ${RELAY%:*} in
    "$here_ip" | 127.0.0.1 | localhost) ;;
    *)
      note "relay: $RELAY (RELAY, not the harness's own)"
      return 0
      ;;
    esac
    relay_port=${RELAY##*:}
    if ss -Huln "sport = :$relay_port" | has .; then
      note "relay: $RELAY (RELAY, already running here)"
      return 0
    fi
  else
    relay_port=$((game_port + 10))
  fi
  command -v go >/dev/null || fail "no go here to build the harness's relay (devenv shell: task scenario)"
  mkdir -p "$(dirname "$bin")" "$out"
  (cd relay && go build -o "../$bin" ./cmd/tandem-relay) || fail "the relay did not build (go build ./cmd/tandem-relay)"
  nohup "$bin" serve --udp ":$relay_port" --http 127.0.0.1:0 --readers 1 --host-tokens= \
    --allow-any-host --expect-public-clients=false --drain-timeout 0s "$@" >"$out/relay.log" 2>&1 &
  relay_pid=$!
  for i in $(seq 1 50); do
    grep -q '"msg":"relay up"' "$out/relay.log" && break
    kill -0 "$relay_pid" 2>/dev/null || fail "the harness's relay did not start: $(tail -1 "$out/relay.log")"
    sleep 0.1
  done
  grep -q '"msg":"relay up"' "$out/relay.log" || fail "the harness's relay did not say it was up within 5 s"
  RELAY=$here_ip:$relay_port
  echo "  relay: the harness's own on $RELAY ($out/relay.log)"
}
relay_stop() {
  [ -z "$relay_pid" ] || kill "$relay_pid" 2>/dev/null || true
  relay_pid=''
}
peer2() {
  local args=("$@") i
  mock_fits
  recordings_here "$@"
  mkdir -p "$cache"
  # This game's port, as tools/game.sh peer gives the first.
  if [ "$port" != 27450 ]; then
    for i in "${!args[@]}"; do args[i]=${args[i]/%:27450/:$port}; done
    [ "${args[0]:-}" != host ] || [[ " ${args[*]} " == *' --port '* ]] || args+=(--port "$port")
  fi
  if [ "${TANDEM_GOLDEN:-0}" != 0 ] || runs_on; then
    golden_trace
    args+=(--trace "$golden_file")
  fi
  nohup build/linux/peer/tandem-peer "${args[@]}" >"$cache/peer2.log" 2>&1 &
  peer_started $!
  echo "  second mock player: ${args[*]} ($cache/peer2.log)"
}
# The scenarios name the Steam game's port (27450); on an instance the game
# hosts on its own (game.sh's port: TANDEM_GAME_PORT, default the
# instance's, tools/instance.sh port), which the mock player's arguments
# already follow: the game's lines and commands too.
game_port=$port
# since | picked "coop pick …": the last such pick did something: the menu
# closed, or went to another page than the one it was taken on. (That one is
# the last page said, or the one the menu closed with, "closed (page X)",
# and comes back on. Neither in these lines: the first page after the pick
# may be the same one built again, so it says nothing.)
picked() {
  awk -v want="] command: $1" '
    index($0, want) { taken = 1; done = 0; next }
    match($0, /main menu closed \(page [a-z]+/) { if (taken) done = 1; else page = substr($0, RSTART + 23, RLENGTH - 23); next }
    match($0, /main menu page [a-z]+:/) {
      now = substr($0, RSTART + 15, RLENGTH - 16)
      if (taken && page != "" && now != page) done = 1
      page = now
    }
    END { exit !(taken && done) }'
}
cmd() {
  local text="$*"
  text=${text//27450/$game_port}
  $game cmd "$text" >/dev/null && return 0
  # On the main menu (menu_up), 2.51 closes the menu for its title screen
  # a moment after it first shows, its page kept (Coop.reds OnUninitialize,
  # "coop: main menu closed"; coop-arrive-load 2026-12-16): the menu is
  # brought up again (its page restored). The command waits in the plugin,
  # first in, first out: it has run by the time menu_up's own is taken. Sent
  # again only for a pick that did nothing (one taken while the menu reads
  # its saves loads nothing: coop-campaign-open), once they are read: a
  # second one would pick on the page the first one opened.
  if [ -n "$on_menu" ]; then
    note "the title screen came back over the main menu: the command waits for it, after a Space"
    menu_up
    case $text in 'coop pick '*) ;; *) return 0 ;; esac
    pause 3 # settle: the menu's saves read again
    synced
    if since | picked "$text"; then return 0; fi
    note "the pick did nothing (the menu was reading its saves): once more"
    $game cmd "$text" >/dev/null && return 0
  fi
  fail "command not taken: $text"
}
# The pilot's own log (each step, its checks, the pad's safety) is kept in
# $cache/pilot.log (.cache/pilot.log) and goes with a failure's evidence.
piloted=''
pilot() {
  local status=0
  piloted=1
  mkdir -p "$cache"
  echo "  pilot: $*"
  $game pilot run "$@" >"$cache/pilot.log" 2>&1 || status=$?
  grep -E 'WARN|PASS|FAIL|SAVE' "$cache/pilot.log" | sed 's/^/  /' || true
  [ "$status" = 0 ] || fail "the pilot's routine $1 did not pass ($cache/pilot.log)"
}
# world_runs ours|partner: after a test reset, the game's world runs: not
# paused (`world`) and its sim time goes on (`world sim`, two looks 1 s
# apart), 15 s at most. A guest's sim time stood still after
# pair-listen-guest with its tick running and its reset "ready": the next
# two joins never said "playing" and never arrived (2026-12-22).
world_runs() {
  local q=query who='the game' state='' t1='' t2='' start=$SECONDS
  [ "$1" = ours ] || {
    q=pquery
    who='the partner game'
  }
  while :; do
    $q state world
    $q t1 world sim
    sleep 1
    $q t2 world sim
    [ "$state" = running ] && awk -v a="$t1" -v b="$t2" 'BEGIN { exit !(b - a > 0.5) }' && return 0
    ((SECONDS - start < 15)) || break
  done
  fail "$who's world stands still after its test reset (world $state, sim time $t1 s then $t2 s a second later): an earlier scenario left it so"
}
reset() {
  local result status=0 silent back
  silent=$(watchdog_lines 'silent|paused')
  back=$(watchdog_lines back)
  result=$($game test-reset 2>&1) || status=$?
  echo "  ${result:-test reset: no answer}"
  # Our V dead (its car blew up under it as the last scenario ended,
  # wheels-host, 2026-12-06): only a new load brings it back, as repair
  # has it: the game is stopped, the scenario's ensure starts it again.
  if [[ $result == *'test reset: failed (our V is dead'* ]]; then
    echo "  harness: our V is dead on the death screen: the game is stopped, ensure starts it again"
    $game stop >/dev/null 2>&1 || true
    return 0
  fi
  [ "$status" = 0 ] || fail "the game is not in its test state"
  # The reset's teleport to the test field from far away goes through a
  # loading screen (the watchdog's "silent" line, which scenarios reject):
  # mark after it (comms-objective on instance b, 2026-11-22). Its "ready"
  # comes after 1.5 s of standing still with the world running (no gap
  # between ticks, TestReset.reds): any loading screen is over and its
  # watchdog lines said (5 s into it, then "back"). (Was 7 s more after a
  # teleport from elsewhere, for the watchdog to speak.)
  synced
  past_loading "$silent" "$back"
  world_runs ours
}
sessioned=0
host_world() {
  local replay=$1 file=recordings/session/${SESSION:-city}.tsession beside
  shift
  if [ ! -f "$file" ]; then
    echo "  no $file: the synthetic host"
    sessioned=0
    if [ "$replay" = - ]; then peer host "$@"; else peer host --replay "$replay" "$@"; fi
    return
  fi
  recording_fits "$file"
  beside=$(build/linux/peer/tandem-peer play-info "$file" | sed -n 's/^beside: //p')
  [ -n "$beside" ] || fail "$file holds no state of its host"
  echo "  hosting the recorded session $file"
  settle_from=$(settled_lines)
  cmd "$beside"
  # The world around that spot streams in before the recording plays (was
  # a fixed 5 s): our V settled there (TestReset.reds).
  await_settled ours "$settle_from" '' '' '' 90 >/dev/null || fail "our V did not settle beside the recorded host within 90 s"
  sessioned=1
  peer host --play-session "$file" "$@"
}
# at_most N REGEX: no more than N such game log lines so far.
at_most() {
  local count
  synced
  count=$(since | grep -cE "$2" || true)
  if [ "$count" -le "$1" ]; then
    echo "  ok, $count (at most $1): $2"
  else
    miss "$count lines (more than $1): $2"
  fi
}
played=0
play() {
  local name=$1 file=recordings/play/$1.tplay address beside
  shift
  address=$(getent ahostsv4 "$host" | awk 'NR == 1 { print $1 }')
  # (A new tree has none: the machine's shared copy, as recordings_here.)
  local shared=${XDG_CACHE_HOME:-$HOME/.cache}/tandem/recordings/$name.tplay
  if [ ! -f "$file" ] && [ -f "$shared" ]; then
    mkdir -p "$(dirname "$file")"
    ln -sf "$shared" "$file"
    echo "  harness: $file linked from ${shared%/*}"
  fi
  if [ ! -f "$file" ]; then
    echo "  no $file (tools/game.sh fetch-play $name): synthetic motion"
    played=0
    peer join "$address:$port" "$@"
    return
  fi
  recording_fits "$file"
  beside=$(build/linux/peer/tandem-peer play-info "$file" | sed -n 's/^beside: //p')
  [ -n "$beside" ] || fail "$file holds no state of its V"
  echo "  replaying $file"
  settle_from=$(settled_lines)
  cmd "$beside"
  # A far teleport loads the world around V before the replay walks it
  # (was a fixed 5 s): our V settled there (TestReset.reds).
  await_settled ours "$settle_from" '' '' '' 90 >/dev/null || fail "our V did not settle where the replay starts within 90 s"
  played=1
  peer join "$address:$port" --play "$file" "$@"
}
note() { echo "  $*"; }
# Named spots in the world (tools/scenarios/fixtures.txt, testing.md
# "Fixtures"). `spot NAME` prints its "X Y Z YAW" ("X Y Z [YAW]" given as
# it is passes through: a scenario's *_AT variable may hold either);
# `fixtures` the names. `at NAME|"X Y Z [YAW]"` teleports our V there and
# waits until it stands there: a far teleport goes through a loading screen
# (up to 30 s), so its position is asked every 1.5 s until it is within 4 m of
# the spot, then 3 s more for the world around it to stream in. A loading
# screen silences the game thread (the watchdog's "silent" line, which the
# scenarios reject): when one came, the log is marked after it.
# `moved COMMAND…` is `cmd` for a game command that teleports our V itself
# (`ledger goto`, `vendor goto`: up to 200 m, out of a basement): the same
# wait and mark (`ledger goto` went 99.5 m up from Viktor's clinic, the game
# thread silent for 19.9 s, and ledger-guest's last reject tripped on it,
# 2026-11-21). What the command logged may be before the mark: ask again.
# The scenarios resolve the game machine's name with getent: a lookup that
# comes back empty for a moment left the mock player with no address ("join
# needs an address", 2026-11-21). Tried again, 10 s at most.
getent() {
  local i out
  for i in 1 2 3 4 5 6 7 8 9 10; do
    out=$(command getent "$@") && [ -n "$out" ] && {
      echo "$out"
      return 0
    }
    sleep 1
  done
  return 2
}
# The watchdog's lines so far (silent or paused, back), and the loading screen that
# came since those counts, waited out and the log marked after it.
watchdog_lines() { since | grep -cE "watchdog: game thread ($1)" || true; }
# Its callers come here once our V has settled (the game's "teleport:
# settled" line or the reset's "ready": standing still with the world
# running, so past any loading screen). One on the way said so (the
# watchdog's "silent" or "paused" line, 5 s into it): the log is marked
# past its "back" line (said as the ticks come back, before the settling),
# which scenarios would take for a hang. (Was: a poll every 2 s for "back",
# then 5 s more for the streaming, which the settling now waits for.)
past_loading() {
  [ "$(watchdog_lines 'silent|paused')" != "$1" ] || return 0
  local waited=$SECONDS
  while [ "$(watchdog_lines back)" = "$2" ] && ((SECONDS - waited < 90)); do
    nap "$dir/$mark_file"
  done
  echo "  (a loading screen on the way: the log marked after it)"
  # Right after its last "back" line, not at the log's end: what the game
  # said once its ticks came back is the scenario's to read (the test
  # reset's "levels: our V is level N", said again a second after, was
  # marked away and levels-host failed, 2026-12-06).
  local back_at
  back_at=$({ mirrored "$dir/$mark_file" "$mark_line" ||
    log_rest "$dir/$mark_file" "$mark_line"; } |
    grep -anE 'watchdog: game thread back' | tail -1 | cut -d: -f1 || true)
  if [ -n "$back_at" ]; then
    mark_line=$((mark_line + back_at))
    peer_mark=$(wc -l <"$peer_log" 2>/dev/null || echo 0)
  else
    mark
  fi
}
# The game's "teleport: settled at X Y Z after N s" lines (TestReset.reds):
# our V stood still 1 s over 4 ticks or more with no gap after a move. How many
# there are since the mark (caught up first), and await_settled ours|partner
# FROM X Y Z SECS [first]: the first after the FROM-th within 4 m of X Y on
# the ground below or above Z, within 40 m (any, with X empty), printed;
# status 1 when none came within SECS. With `first` (at, pat: right after
# their own teleport) the first line after the FROM-th decides: status 3
# (that line printed) when it came elsewhere, the teleport did not hold (a
# spot under the pavement or in a wall: our V fell, the game put it back
# where it stood, and it never came after: 12 first lines elsewhere in the
# scenarios' evidence, none followed by one at the spot, 2026-12-06; was
# the whole 45 or 60 s waited). Lower than settle_below (3 m) under Z is
# elsewhere: a V under the map passed for one that stood there (arasaka-park,
# asked 7.60, settled at -9.24; of 316 landings kept, 3 were over 3 m lower).
# `at SPOT lower`, `pat SPOT lower`: 40 m, for a spot whose ground is not
# known (a fixture's x+600 at its z: 28 m down, b29).
settle_below=3
# under Z LINE: " (N m under the Z asked)" when that landing is that low.
under() {
  awk -v z="$1" -v line="$2" 'BEGIN { split(line, w, " "); if (z - w[3] > 3) printf " (%.1f m under the %s asked)", z - w[3], z }'
}
settled_lines() {
  synced
  since | grep -cF 'teleport: settled at ' || true
}
# settled_before ours|partner FROM: the settled lines logged before our
# teleport command's own line ("teleport: (X, Y, Z) yaw W"), or FROM when
# that line is not in the log within 5 s. A move before the command (the
# test reset's to its field) settles late: its line, logged between the
# count and the command, was taken for the teleport's first one elsewhere
# (parity-reach 2026-12-22: "did not hold, settled at" the field's spot,
# 0.27 s before the teleport to niwaki-plaza).
settled_before() {
  local who=$1 from=$2 start=$SECONDS n log
  local count='/teleport: settled at /{s++} /\[script\] teleport: \(/{f=s; seen=1} END{print seen ? f + 0 : ""}'
  while ((SECONDS - start < 5)); do
    if [ "$who" = ours ]; then
      synced
      log=$(since)
    else
      psynced
      log=$(psince)
    fi
    n=$(awk "$count" <<<"$log")
    if [ -n "$n" ] && ((n >= from)); then
      echo "$n"
      return 0
    fi
    sleep 0.2
  done
  echo "$from"
}
psettled_lines() {
  psynced
  psince | grep -cF 'teleport: settled at ' || true
}
await_settled() {
  local who=$1 from=$2 x=$3 y=$4 z=$5 secs=$6 first=${7:-} start=$SECONDS line path=$dir/$mark_file
  [ "$who" = ours ] || path=$pdir/$pmark_file
  while ((SECONDS - start < secs)); do
    if [ "$who" = ours ]; then line=$(since); else line=$(psince); fi
    line=$(grep -F 'teleport: settled at ' <<<"$line" | tail -n +$((from + 1)) | awk -v x="$x" -v y="$y" -v z="$z" -v first="$first" -v below="${settle_below:-3}" '{
      for (i = 1; i < NF; i++) if ($i == "at") { dx = $(i + 1) - x; dy = $(i + 2) - y; dz = $(i + 3) - z; break }
      if (x == "" || (dx * dx + dy * dy < 16 && dz >= -below && dz < 40)) { print "there " $0; exit }
      if (first != "") { print "elsewhere " $0; exit } }')
    if [ -n "$line" ]; then
      echo "${line#* }" | tr -d '\r'
      [ "${line%% *}" = there ] || return 3
      return 0
    fi
    # (Status 2: the game thread silent; the caller fails, out of this
    # command substitution.)
    if [ "$who" = ours ] && stalled; then return 2; fi
    nap "$path"
  done
  return 1
}
moved() {
  local silent back from
  silent=$(watchdog_lines 'silent|paused')
  back=$(watchdog_lines back)
  from=$(settled_lines)
  cmd "$@"
  # The settle watch armed after it (a goto that does not move our V makes
  # no jump to arm it): its line once our V stands still there, through a
  # loading screen too. (Was a fixed 7 s for the watchdog to speak.)
  query _armed settle
  await_settled ours "$from" '' '' '' 90 >/dev/null || fail "our V did not settle within 90 s of: $*"
  past_loading "$silent" "$back"
}
fixture_file=tools/scenarios/fixtures.txt
spot() {
  if [[ $1 =~ ^-?[0-9.]+\ +-?[0-9.]+\ +-?[0-9.]+ ]]; then
    echo "$1"
    return 0
  fi
  awk -v n="$1" '$1 == n { print $2, $3, $4, $5; found = 1; exit } END { exit !found }' "$fixture_file"
}
fixtures() { awk '!/^#/ && NF >= 4 { print $1 }' "$fixture_file"; }
# lost_ground ours|partner: how often that game's landing guard gave up
# (`landing lost`: it holds V until the ground is there, or puts V back).
lost_ground() {
  if [ "$1" = ours ]; then since; else psince; fi | grep -cE 'degraded: (fallback )?landing lost' || true
}
# again_at ours|partner SPOT FELL LOST: a staging teleport may be made again.
# Not when the guard gave up on it (more often than LOST times now): that is
# our mod's own fault, the test's failure whatever the scenario tests.
again_at() {
  if [ "$1" = ours ]; then synced; else psynced; fi
  if [ "$(lost_ground "$1")" -gt "$4" ]; then
    phase_test=1
    fail "$1 V fell on its way to $2, settled at $3: the landing guard lost the ground ('landing lost')"
  fi
  echo "  staging: $1 V not at $2, settled at $3: the teleport again in 3 s"
  sleep 3
}
at() {
  local where x y z start=$SECONDS line='' silent back from limit=45 status tries=0 fell='' lost settle_below=3
  # (A search looks at what is round where V lands: any ground will do.)
  case ${2:-} in lower | try) settle_below=40 ;; esac
  where=$(spot "$1") || fail "no fixture '$1' in $fixture_file"
  read -r x y z _ <<<"$where"
  silent=$(watchdog_lines 'silent|paused')
  back=$(watchdog_lines back)
  from=$(settled_lines)
  lost=$(lost_ground ours)
  cmd teleport "$where"
  from=$(settled_before ours "$from")
  # There and settled: the game's line within 4 m of the spot (our V stood
  # still 1 s with the world running, TestReset.reds), 45 s at most, 90 s
  # when a loading screen came. (Was: its position asked every 1.5 s, then
  # a fixed 3 s for the streaming.)
  while ((SECONDS - start < limit)); do
    status=0
    line=$(await_settled ours "$from" "$x" "$y" "$z" $((limit - (SECONDS - start))) first) || status=$?
    if [ "$status" = 0 ]; then
      echo "  at $1 ($where) in $((SECONDS - start)) s"
      past_loading "$silent" "$back"
      return 0
    fi
    [ "$status" != 2 ] || fail "game thread silent after the teleport to $1"
    if [ "$status" = 3 ]; then
      [ "${2:-}" != try ] || {
        echo "  not at $1 ($where): settled at ${line##*settled at } instead: skipped"
        return 1
      }
      # Not held once: the ground may not have streamed in yet, asked again
      # when it has (tonight's takes: the second or third try held). The
      # same place twice is the spot's fault.
      if ((tries < 2)) && [ "${line##*settled at }" != "$fell" ]; then
        tries=$((tries + 1)) fell=${line##*settled at }
        again_at ours "$1" "$fell" "$lost"
        from=$(settled_lines) start=$SECONDS
        cmd teleport "$where"
        from=$(settled_before ours "$from")
        continue
      fi
      fail "our V did not come to $1 ($where): the teleport did not hold, settled at ${line##*settled at } instead$(under "$z" "${line##*settled at }") (under the ground or in a wall there: a bad spot)"
    fi
    [ "$(watchdog_lines 'silent|paused')" = "$silent" ] || limit=90
  done
  line=$(since | grep -F 'teleport: settled at ' | tail -n +$((from + 1)) | tail -1 || true)
  # (at SPOT try: a place find_spot tries; one V does not reach is skipped.)
  [ "${2:-}" != try ] || {
    echo "  not at $1 ($where) within $limit s (last: ${line:-not settled}): skipped"
    return 1
  }
  fail "our V did not come to $1 ($where) within $limit s (last: ${line:-not settled})"
}
# await REGEX SECS: the last game log line since the mark that matches,
# printed; status 1 when none came within SECS (no failure: the caller
# decides).
await() {
  local start=$SECONDS line
  while ((SECONDS - start < $2)); do
    line=$(since | grep -E "$1" | tail -1 || true)
    if [ -n "$line" ]; then
      echo "${line%$'\r'}"
      return 0
    fi
    nap "$dir/$mark_file"
  done
  return 1
}
# loaded PATTERN SECS: expect a line a save's load says once it plays,
# Space every 12 s while it has not come: on an instance (run without Load
# Begone, run()) the loading screen ends on "Press Space to continue" and the game
# waits there (coop-campaign-open, sweep 2026-12-16). The Steam game's Load
# Begone passes it: there, a plain expect.
loaded() {
  local start=$SECONDS pattern=${1//27450/$game_port} # (as expect: this game's port)
  if [ -n "$instance" ] && [ "$instance" != main ]; then
    while ((SECONDS - start < $2)); do
      await "$pattern" 12 >/dev/null && break
      note "a loading screen may wait for a key: Space"
      $game key 57 >/dev/null 2>&1 || true
    done
  fi
  expect "$1" $(($2 - (SECONDS - start) > 1 ? $2 - (SECONDS - start) : 1))
}
# new_game: the game's own New Game after the co-op menu's pick ("Start a
# new co-op game", "Create a new V"), each page taken with the game's
# defaults by its own controller (scripts/tandem/NewGameTest.reds, `coop
# newv next`; no key: anya's keyboard is AZERTY): Phantom Liberty's start
# choice (the base game), DIFFICULTY (normal), LIFEPATH (nomad), BODY
# (male), the appearance's preset, the lifepath's attributes, the summary,
# whose outro starts the new game. The main menu is closed from the first
# page on: a command not taken is no title screen's. $1: the pick that
# opened it, made again if the title screen took it away.
new_game() {
  local page arg
  on_menu=''
  for page in start difficulty lifepath body appearance attributes summary; do
    # The title screen ("Press Space") may still be to come when the pick is
    # made after an exit to the menu: it comes over the page that just
    # opened, which stands without a tick under it, and its Space opens the
    # main menu again, the New Game gone (coop-new-host 2026-12-22, twice;
    # a person at the menu has passed it). Then the pick is made again, once.
    if [ "$page" = start ] && ! await "newv: page start ready" 12 >/dev/null; then
      note "the New Game's first page is not ready: the title screen came over it: Space, then the pick again"
      $game key 57 >/dev/null 2>&1 || true
      expect 'coop: main menu opened again by the game' 30
      pause 2 # settle: the menu's own opening animation
      mark
      cmd coop pick "$1"
      expect 'coop: main menu: a new game, the session \(role [12]\) starts as its world loads' 10
    fi
    expect "newv: page $page ready" 120
    case $page in
    start) arg=${NEW_GAME_START:-} ;; # (expansion: straight to Phantom Liberty)
    difficulty) arg=${DIFFICULTY:-normal} ;;
    lifepath) arg=${LIFEPATH:-nomad} ;;
    body) arg=${BODY:-male} ;;
    *) arg='' ;;
    esac
    cmd coop newv next "$arg"
    expect "newv: $page: " 30
  done
}
# answer_choices PATTERN SECS [CMD…]: until PATTERN, the first option of any
# dialogue choice up (a lifepath's opening scene may hold our V on one; our
# own world's quest calling, its choices up, holds the save):
# `test choice` counts the hubs, F (key 33, the same on AZERTY) applies the
# first, as the test reset's skip does (tools/game.sh skip_choices). With
# CMD, the command that says PATTERN is asked again each round. Says how
# many it picked and when; fails without PATTERN within SECS. With POPUP_KEY
# set (a key code), that key while no hub is up, every 5 s or so: a new game's
# tutorial popups pause it until closed (C, 46, CONTINUE: the nomad's
# garage, 00:17 2026-12-23).
answer_choices() {
  local pattern=$1 secs=$2 start=$SECONDS picked=0 n popup=-5
  shift 2
  while ((SECONDS - start < secs)); do
    [ $# -eq 0 ] || cmd "$@"
    await "$pattern" 5 >/dev/null && {
      note "dialogue choices picked on the way: $picked (in $((SECONDS - start)) s)"
      return 0
    }
    cmd test choice
    sleep 1
    n=$(since | grep -o 'test choice: [0-9]* hub' | tail -1 | grep -o '[0-9]*' || true)
    if [ "${n:-0}" -gt 0 ]; then
      picked=$((picked + 1))
      $game key 33 >/dev/null 2>&1 || true
      sleep 2
    elif [ -n "${POPUP_KEY:-}" ] && ((SECONDS - popup >= 5)); then
      popup=$SECONDS
      $game key "$POPUP_KEY" >/dev/null 2>&1 || true
      sleep 1
    fi
  done
  expect "$pattern" 1
}
# menu_up: past the title screen an exit to the main menu lands on (2.51
# without Load Begone: "Press Space to continue", 2026-12-14). The menu, and
# its command tick (Coop.reds OnTandemTick), come only after a key; Space
# only while a command is not taken (Space on the menu itself would pick).
on_menu=''
menu_up() {
  local i
  # 2.51 opens a first main menu under the loading screen and closes it for
  # its title screen 3 to 4.5 s later (ten starts of ten, 2026-12-24): a
  # command taken by that one was lost with it (coop-menu-walk). Waited for,
  # 10 s at most (Load Begone shows no title screen).
  [ -n "$on_menu" ] || await 'coop: main menu closed' 10 >/dev/null || true
  on_menu=1
  for i in 1 2 3 4 5 6; do
    echo 'coop status' | remote "$cmd_fn cd '$dir' && tandem_cmd 100" && return 0
    note "the title screen holds the main menu: Space ($i)"
    $game key 57 >/dev/null 2>&1 || true
    sleep 3
  done
  fail "the main menu took no command after the title screen"
}
# break_prop: a prop physics moves, made as a player makes one. No placed
# entity's body is dynamic before something hits it (34 places, fixtures
# and 64 pins: every one static or kinematic, props-host 2026-12-05): a
# breakable with a body (`props breakables`: a lamp post, a road sign; a
# DestructibleMasterDevice has none, props-guest 2026-12-05) is broken by
# its own destruction components (`glass part HEX`: TriggerDestruction,
# what a shot or a car sets off), and a part the break frees falls. Places
# tried in turn: the spot found last ($cache/spots.txt: breakprop X Y Z),
# every fixture, then the PROPS_PINS (64) activity pins of every sort
# nearest the test field; one within PROPS_RADIUS m (30) of a place
# searched this run is skipped, one with none (nobreak X Y Z there) next
# time, until every one is; PROPS_SEARCH s at most (720). At each, the
# breakables nearest first, PROPS_BREAKS (8) broken at most in all: its
# parts read (`props parts HEX`: its meshes, colliders, then its
# destruction components' pieces, the whole before the fracture and each
# piece after, research devices.md §13.222), broken, read again once it
# broke (where the pieces start) and 3 s later; the first part simulated,
# not kinematic and 0.2 m or more from where it stood (at the break, else
# before it) is the prop (a part physics did not move is none). Sets $prop
# (HEX), $prop_part, $prop_from and $prop_at ("X Y Z", before and now).
# The mark is left before its break: in a session whose area our game
# runs, it follows the part as it falls (`… moves here: ours to say`).
prop='' prop_part='' prop_from='' prop_at=''
# prop_parts HEX [K]: the parts of the K-th `props parts HEX` since the
# mark (the last by default): "PART X Y Z SIMULATED KINEMATIC" each.
prop_parts() {
  since | grep -aE "props: (part [0-9]+ of $1 at |parts of $1 )" |
    awk -v want="${2:-0}" '/props: parts of / { n++; if (want == 0 || n == want) out = cur; cur = ""; next } { cur = cur $0 "\n" } END { printf "%s", out }' |
    sed -n "s/.*props: part \([0-9]*\) of $1 at \([-0-9.]*\) \([-0-9.]*\) \([-0-9.]*\) simulated \([a-z]*\) kinematic \([a-z]*\).*/\1 \2 \3 \4 \5 \6/p"
}
# parts_read HEX N: wait (5 s at most) for the N-th `props parts HEX` since
# the mark; status 1 when it did not come.
parts_read() {
  local start=$SECONDS
  while ((SECONDS - start < 5)); do
    (($(since | grep -ac "props: parts of $1 ") >= $2)) && return 0
    nap "$dir/$mark_file"
  done
  return 1
}
# break_here HEX: break it, and its first part physics moved is the prop.
break_here() {
  local hex=$1 before early p x y z sim kin bx by bz moved
  mark
  cmd props parts "$hex"
  parts_read "$hex" 1 || return 1
  before=$(prop_parts "$hex")
  mark
  cmd glass part "$hex"
  await "glass: part .* of $hex .*broke here" 5 >/dev/null || true
  cmd props parts "$hex"
  parts_read "$hex" 1 || return 1
  early=$(prop_parts "$hex" 1)
  pause 3 # what the break freed falls
  cmd props parts "$hex"
  parts_read "$hex" 2 || return 1
  while read -r p x y z sim kin; do
    [ "$sim $kin" = "true false" ] || continue
    bx='' by='' bz=''
    read -r bx by bz < <(awk -v p="$p" '$1 == p { print $2, $3, $4 }' <<<"$early") || true
    [ -n "$bz" ] || read -r bx by bz < <(awk -v p="$p" '$1 == p { print $2, $3, $4 }' <<<"$before") || true
    [ -n "$bz" ] || continue
    moved=$(awk -v a="$x" -v b="$y" -v c="$z" -v d="$bx" -v e="$by" -v f="$bz" 'BEGIN { printf "%.2f", sqrt((a - d) ^ 2 + (b - e) ^ 2 + (c - f) ^ 2) }')
    if awk -v m="$moved" 'BEGIN { exit !(m >= 0.2) }'; then
      prop=$hex prop_part=$p prop_from="$bx $by $bz" prop_at="$x $y $z"
      note "a prop made by a break: part $p of $hex fell $moved m, from $prop_from to $prop_at"
      return 0
    fi
  done < <(prop_parts "$hex")
  echo "  break_prop: $hex broke; no part of it moved by physics: $(prop_parts "$hex" | tr '\n' ';')"
  return 1
}
break_prop() {
  local file=$cache/spots.txt saved place px py pz line hex start=$SECONDS tries=0
  local budget=${PROPS_SEARCH:-720} radius=${PROPS_RADIUS:-30} unmarked=0
  local -a places=() searched=() breakables=()
  saved=$(awk '$1 == "breakprop" { print $2, $3, $4 }' "$file" 2>/dev/null | tail -1 || true)
  [ -z "$saved" ] || places+=("$saved")
  while read -r place; do places+=("$(spot "$place")"); done < <(fixtures)
  mark
  cmd fixture pins "${PROPS_PINS:-64}" any
  if await 'fixture: pins done' 10 >/dev/null; then
    while read -r place; do places+=("$place"); done < <(since | sed -n 's/.*fixture: pin [A-Za-z0-9_]* at [0-9.]* m (\([-0-9.]*\) \([-0-9.]*\) \([-0-9.]*\)).*/\1 \2 \3/p')
  fi
  mkdir -p "$cache"
  touch "$file"
  # (noprop, propless, noprops: the searches for a body dynamic already,
  # before 2026-12-05: dropped.)
  { grep -Ev '^(noprop|propless|noprops|prop) ' "$file" || true; } >"$file.new" && mv "$file.new" "$file"
  for place in "${places[@]}"; do
    read -r px py pz _ <<<"$place"
    grep -qxF "nobreak $px $py $pz" "$file" || unmarked=$((unmarked + 1))
  done
  if [ "$unmarked" = 0 ]; then
    echo "  break_prop: every spot is marked nobreak by an earlier run: all searched again"
    { grep -v '^nobreak ' "$file" || true; } >"$file.new" && mv "$file.new" "$file"
  fi
  # Invulnerable while it searches (gangers at a pin: find_spot); off
  # again once found: a scenario may read our V's health.
  cmd god on
  for place in "${places[@]}"; do
    read -r px py pz _ <<<"$place"
    grep -qxF "nobreak $px $py $pz" "$file" && continue
    # Within the radius of a place searched this run: searched already.
    if printf '%s\n' "${searched[@]}" | awk -v x="$px" -v y="$py" -v r="$radius" \
      'NF >= 2 && (($1 - x) ^ 2 + ($2 - y) ^ 2) < r ^ 2 { near = 1 } END { exit !near }'; then
      continue
    fi
    ((SECONDS - start < budget)) ||
      fail "no break freed a part physics moves within ${budget} s ($tries broken; spots searched are kept in $file)"
    echo "  break_prop: searching within $radius m of $place"
    at "$place" try || continue
    searched+=("$px $py")
    mark
    cmd props breakables "$radius"
    if ! line=$(await 'props: breakables within ' 15); then
      echo "  break_prop: no answer to props breakables at $place"
      continue
    fi
    echo "  ${line#*props: }"
    mapfile -t breakables < <(since | sed -n 's/.*props: breakable \([0-9a-f]\{16\}\) .*, \([0-9.]*\) m: .*/\2 \1/p' | sort -n | awk '{ print $2 }')
    for hex in "${breakables[@]}"; do
      ((tries < ${PROPS_BREAKS:-8})) || fail "$tries breakables broken, none freed a part physics moves (each one's parts above)"
      tries=$((tries + 1))
      if break_here "$hex"; then
        {
          grep -v '^breakprop ' "$file" || true
          echo "breakprop $px $py $pz"
        } >"$file.new" && mv "$file.new" "$file"
        cmd god off
        return 0
      fi
    done
    echo "nobreak $px $py $pz" >>"$file"
  done
  fail "no break freed a part physics moves within $radius m of the last spot found, any fixture or the ${PROPS_PINS:-64} nearest activity pins (${#searched[@]} places searched, $tries broken)"
}
# node_prop [KIND]: a world node's body (props.md, "World nodes") by the
# test field, as the game's sectors place it (tools/scenarios/placed.txt:
# KIND ID/PART X Y Z, from `task re:sectors -- props`; KIND nodeprop by
# default, nodebreak, dynprop): the first one our game has in its world
# whole (test query prop). No search: the test reset leaves V 4 to 24 m
# from them; one farther than 40 m, V goes 1.5 m from it first. Sets $prop
# (the node's name, hex), $prop_part, $prop_from (where its sector puts
# it) and $prop_at (where our game has it).
node_prop() {
  local kind=${1:-nodeprop} name x y z body bx by bz how kin
  while read -r name x y z; do
    if awk -v x="$x" -v y="$y" 'BEGIN { exit !((x + 915) ^ 2 + (y - 1879.5) ^ 2 > 40 ^ 2) }'; then
      at "$(awk -v x="$x" -v y="$y" -v z="$z" 'BEGIN { print x + 1.5, y, z }')" try || continue
    fi
    query body prop "$name"
    case $body in
    none | broken | gone)
      note "a world node's body passed over: $name is $body in our world"
      continue
      ;;
    esac
    read -r bx by bz how _ kin _ <<<"$body"
    prop=${name%/*} prop_part=${name#*/} prop_from="$x $y $z" prop_at="$bx $by $bz"
    note "a world node's body: $name, placed at $x $y $z, here at $prop_at ($how, kinematic $kin)"
    return 0
  done < <(awk -v k="$kind" '$1 == k { print $2, $3, $4, $5 }' tools/scenarios/placed.txt)
  cmd props nodes 30
  fail "no whole world node body ($kind) of tools/scenarios/placed.txt in our world (props nodes 30: what the game has round V)"
}
# find_glass: our V stands within GLASS_RADIUS m (30) of something
# breakable, a placed entity with a destruction part not broken yet (a
# Window, a DisplayGlass, a road sign), found by the game itself: `glass
# find` walks the entities round V (as `props find`, no ray). Tried in
# turn: GLASS_AT, the spot found last ($cache/spots.txt: glass X Y Z),
# every fixture, then the SPOT_TRIES (16) activity pins nearest the test
# field; a spot with none (glassless X Y Z) is skipped next time, until
# every one is. GLASS_SEARCH s at most (480). Sets $glass_spot ("X Y Z")
# and $glass_found (the entities found, nearest first).
glass_spot='' glass_found=()
find_glass() {
  local file=$cache/spots.txt saved place px py pz line start=$SECONDS
  local budget=${GLASS_SEARCH:-480} radius=${GLASS_RADIUS:-30} unmarked=0 given=''
  local -a places=()
  if [ -n "${GLASS_AT:-}" ]; then
    given=$(spot "$GLASS_AT") || fail "no fixture '$GLASS_AT' in $fixture_file"
    places+=("$given")
  fi
  saved=$(awk '$1 == "glass" { print $2, $3, $4 }' "$file" 2>/dev/null | tail -1 || true)
  [ -z "$saved" ] || places+=("$saved")
  while read -r place; do places+=("$(spot "$place")"); done < <(fixtures)
  mark
  cmd fixture pins "${SPOT_TRIES:-16}"
  if await 'fixture: pins done' 10 >/dev/null; then
    while read -r place; do places+=("$place"); done < <(since | sed -n 's/.*fixture: pin [A-Za-z0-9_]* at [0-9.]* m (\([-0-9.]*\) \([-0-9.]*\) \([-0-9.]*\)).*/\1 \2 \3/p')
  fi
  mkdir -p "$cache"
  touch "$file"
  for place in "${places[@]}"; do
    read -r px py pz _ <<<"$place"
    grep -qxF "glassless $px $py $pz" "$file" || unmarked=$((unmarked + 1))
  done
  if [ "$unmarked" = 0 ]; then
    echo "  find_glass: every spot is marked glassless by an earlier run: all searched again"
    { grep -v '^glassless ' "$file" || true; } >"$file.new" && mv "$file.new" "$file"
  fi
  # Invulnerable while it searches (gangers at a pin: find_spot).
  cmd god on
  for place in "${places[@]}"; do
    read -r px py pz _ <<<"$place"
    if [ "$place" != "$given" ] && grep -qxF "glassless $px $py $pz" "$file"; then
      continue
    fi
    ((SECONDS - start < budget)) ||
      fail "nothing breakable within $radius m of any spot searched in ${budget} s (spots searched are kept in $file; the next run goes on from them)"
    echo "  find_glass: searching within $radius m of $place"
    at "$place" try || continue
    mark
    cmd glass find "$radius"
    if ! line=$(await 'glass: find within ' 15); then
      echo "  find_glass: no answer to glass find at $place"
      continue
    fi
    echo "  ${line#*glass: }"
    # Nearest first: a pane by V is in both games' world.
    mapfile -t glass_found < <(since | sed -n 's/.*glass: found \([0-9a-f]\{16\}\) .*, \([0-9.]*\) m: .*/\2 \1/p' | sort -n | awk '{ print $2 }')
    if [ "${#glass_found[@]}" -gt 0 ]; then
      glass_spot="$px $py $pz"
      {
        grep -v '^glass ' "$file" || true
        echo "glass $px $py $pz"
      } >"$file.new" && mv "$file.new" "$file"
      note "${#glass_found[@]} breakable within $radius m of $glass_spot, nearest $(grep -oE 'nearest .*' <<<"$line") (kept in $file)"
      cmd god off
      return 0
    fi
    echo "glassless $px $py $pz" >>"$file"
  done
  fail "nothing breakable (glass find: a placed entity with a part whole) within $radius m of GLASS_AT, the last spot found, any fixture or the ${SPOT_TRIES:-16} nearest activity pins"
}
# far_here KIND: the game's entity list has a device of KIND within 1000 m
# of our V (`device find`, followed here or not): where it stands, $far_at.
far_at=''
far_here() {
  local line
  far_at=''
  mark
  cmd device find "$1" 1000
  line=$(await "devices: find $1 within " 15) || return 1
  [[ $line =~ nearest\ [0-9a-f]+\ [A-Za-z]+\ at\ [0-9.]+\ m\ \(([-0-9.]+)\ ([-0-9.]+)\ ([-0-9.]+)\) ]] || return 1
  far_at="${BASH_REMATCH[1]} ${BASH_REMATCH[2]} ${BASH_REMATCH[3]}"
}
# find_spot KIND MIN MAX: our V stands MIN to MAX m from a device of KIND
# (`device near`'s kinds: barrel, mine, sentry, autodoor, camera…), for
# the scenarios whose *_AT names no spot (testing.md, "Fixtures": none known
# has a barrel or a sentry). The spot is $found ("X Y Z"), the device $found_device
# (hex) and its class $found_class. Tried in order: the spot this game found
# last ($cache/spots.txt: KIND MIN MAX X Y Z, checked again), the stands
# the game's sectors give (tools/scenarios/placed.txt), every fixture,
# then the SPOT_TRIES (16) activity pins nearest the test field the game
# lists (`fixture pins`: the NCPD's gang ground). At each place: the
# nearest such device within MIN to MAX m of where V lands is the spot;
# one farther within 200 m, V goes (MIN+MAX)/2 m from it on its side
# (`device goto KIND M`) and asks again; none within 200 m, the game's
# entity list is asked for one within 1000 m (`device find KIND 1000 M`:
# V goes there the same way). None anywhere fails the scenario.
found='' found_device='' found_class=''
placed_file=tools/scenarios/placed.txt
spot_here() {
  local kind=$1 min=$2 max=$3 line far
  mark
  cmd device near "$kind"
  line=$(await "devices: (nearest $kind [0-9a-f]+ [A-Za-z]+ at [0-9.]+ m|no $kind within)" 10) || return 1
  [[ $line =~ nearest\ $kind\ ([0-9a-f]+)\ ([A-Za-z]+)\ at\ ([0-9.]+)\ m ]] || return 1
  far=${BASH_REMATCH[3]}
  if awk -v d="$far" -v lo="$min" -v hi="$max" 'BEGIN { exit !(d >= lo && d <= hi) }'; then
    found_device=${BASH_REMATCH[1]} found_class=${BASH_REMATCH[2]}
    cmd test query position
    line=$(await 'test query: position = ' 10) || return 1
    found=$(awk '{ print $1, $2, $3 }' <<<"${line#*position = }")
    return 0
  fi
  return 2
}
find_spot() {
  local kind=$1 min=$2 max=$3 file=$cache/spots.txt saved place status line w px py
  local start=$SECONDS budget=${SPOT_SEARCH:-600} pins="${SPOT_TRIES:-16}"
  local -a places=() searched=()
  saved=$(awk -v k="$kind" -v lo="$min" -v hi="$max" '$1 == k && $2 == lo && $3 == hi { print $4, $5, $6 }' "$file" 2>/dev/null | tail -1) || true
  [ -z "$saved" ] || places+=("$saved")
  # The game's own data (placed_file: KIND MIN MAX X Y Z, written from
  # `task re:sectors -- stand`): a stand MIN to MAX m from a device the
  # sectors place, tried before any search; the game still says whether
  # the device is there and whole (spot_here).
  while read -r place; do places+=("$place"); done < <(awk -v k="$kind" -v lo="$min" -v hi="$max" \
    '$1 == k && $2 == lo && $3 == hi { print $4, $5, $6 }' "$placed_file" 2>/dev/null)
  # SPOT_FROM ("X Y Z"): that place instead of the fixtures, and the pins
  # nearest it (Dogtown's for a sniper nest, which stands nowhere else:
  # pair-remote-nest).
  if [ -n "${SPOT_FROM:-}" ]; then
    places+=("$SPOT_FROM")
  else
    while read -r place; do places+=("$place"); done < <(fixtures)
  fi
  # Invulnerable while it searches: a try put our hosting V, alone in its
  # session, among gangers who shot it dead (pair-devices-mine, 2026-11-28).
  # Off again once a spot is found: a scenario may read our V's health.
  cmd god on
  [ -z "${SPOT_FROM:-}" ] || at "$SPOT_FROM" try || true
  # SPOT_DISTRICT=dogtown: pins of every sort (Dogtown has few activity
  # pins: the 16 nearest its fixture were mostly Pacifica's, no nest seen,
  # 2026-12-05), SPOT_TRIES (64) of them, a place not in Dogtown skipped.
  [ -z "${SPOT_DISTRICT:-}" ] || pins="${SPOT_TRIES:-64} any"
  mark
  # shellcheck disable=SC2086 # (N, and "any")
  cmd fixture pins $pins
  if await 'fixture: pins done' 10 >/dev/null; then
    while read -r place; do places+=("$place"); done < <(since | sed -n 's/.*fixture: pin [A-Za-z0-9_]* at [0-9.]* m (\([-0-9.]*\) \([-0-9.]*\) \([-0-9.]*\)).*/\1 \2 \3/p')
  fi
  for place in "${places[@]}"; do
    ((SECONDS - start < budget)) || break
    read -r px py _ <<<"$place"
    # The game's entity list holds what streams round V: a place within
    # 150 m of one searched adds nothing (pins stand in clusters).
    if [ -n "${SPOT_DISTRICT:-}" ] && printf '%s\n' "${searched[@]}" |
      awk -v x="$px" -v y="$py" 'NF >= 2 && (($1 - x) ^ 2 + ($2 - y) ^ 2 < 150 ^ 2) { near = 1 } END { exit !near }'; then
      continue
    fi
    echo "  find_spot $kind ($min-$max m): trying $place"
    at "$place" try || continue
    if [ "${SPOT_DISTRICT:-}" = dogtown ]; then
      query w strand where
      if [[ $w != *"dogtown true"* ]]; then
        echo "  find_spot $kind: $place is not in Dogtown: skipped"
        continue
      fi
    fi
    searched+=("$px $py")
    status=0
    spot_here "$kind" "$min" "$max" || status=$?
    if [ "$status" = 2 ]; then
      moved device goto "$kind" "$(awk -v lo="$min" -v hi="$max" 'BEGIN { print (lo + hi) / 2 }')" try
      status=0
      spot_here "$kind" "$min" "$max" || status=$?
    elif [ "$status" = 1 ] && far_here "$kind"; then
      # None followed within 200 m: the game's own entity list names one
      # farther (device find); our V goes (MIN+MAX)/2 m from it.
      echo "  find_spot $kind: the game lists one at $far_at"
      moved device find "$kind" 1000 "$(awk -v lo="$min" -v hi="$max" 'BEGIN { print (lo + hi) / 2 }')"
      status=0
      spot_here "$kind" "$min" "$max" || status=$?
    fi
    if [ "$status" = 0 ]; then
      mkdir -p "$cache"
      {
        grep -v "^$kind $min $max " "$file" 2>/dev/null || true
        echo "$kind $min $max $found"
      } >"$file.new" && mv "$file.new" "$file"
      note "find_spot: $kind $found_device $found_class within $min-$max m of $found (kept in $file)"
      cmd god off
      mark
      return 0
    fi
  done
  fail "find_spot: no $kind within $min-$max m of any fixture or of the $pins nearest pins${SPOT_DISTRICT:+ (${#searched[@]} places in $SPOT_DISTRICT searched)}, nor in the game's entity list within 1000 m of them ($((SECONDS - start)) s of $budget)"
}
# at_device VAR KIND MIN MAX: at the spot VAR (a scenario's *_AT) names,
# else find_spot KIND MIN MAX.
at_device() {
  if [ -n "${!1:-}" ]; then
    at "${!1}"
  else
    find_spot "$2" "$3" "$4"
  fi
}
# (No picture is said, and is no failure: what a scenario proves is in the
# logs. One whose verdict is the picture asks for the file.)
shot() {
  mkdir -p "$out" && $game shot "$1" >/dev/null && cp "$cache/shots/$1.png" "$out/" || echo "  (no picture $1)"
}

# A vehicle record in a log line whatever it is (the save's own car): its
# name when our sources name it or CET gives it, else its id
# (TandemNames.Of: mod-compat.md, "Record names"). A record pattern that is
# a wildcard uses it: tools/record-names.py refuses `Vehicle\.[...]`.
# shellcheck disable=SC2034 # the scenarios' (sourced)
VEHICLE='(Vehicle\.[A-Za-z0-9_]+|<TDBID:[0-9A-F]{8}:[0-9A-F]{2}>)'
# Any record, the same way (a street's driver, an attack: traffic-host,
# arms-guest logged theirs as <TDBID:…>, b29).
RECORD='([A-Za-z_][A-Za-z0-9_]*\.[A-Za-z0-9_.]+|<TDBID:[0-9A-F]{8}:[0-9A-F]{2}>)'

expect() {
  local pattern=${1//27450/$game_port} timeout=${2:-30} start=$SECONDS
  while ((SECONDS - start < timeout)); do
    if since | has -E "$pattern"; then
      echo "  ok: $pattern"
      return 0
    fi
    if stalled; then
      fail "game thread silent while waiting for: $pattern"
    fi
    nap "$dir/$mark_file"
  done
  miss "no '$pattern' in the game log within $timeout s" "$pattern"
}
# expect_from FILE LINE REGEX [SECS]: as expect, in the game log since an
# earlier mark (its mark_file and mark_line then): a line said as our V
# arrived, before a loading screen on the way re-marked the log (past_loading).
expect_from() {
  local mark_file=$1 mark_line=$2
  expect "$3" "${4:-30}"
}
expect_peer() {
  local pattern=$1 timeout=${2:-30} start=$SECONDS log=${3:-$peer_log} from=${4:-$peer_mark}
  while ((SECONDS - start < timeout)); do
    if tail -n +$((from + 1)) "$log" 2>/dev/null | has -E "$pattern"; then
      echo "  ok ($(basename "$log" .log)): $pattern"
      return 0
    fi
    sleep 0.5
  done
  miss "no '$pattern' in $log within $timeout s" "$pattern"
}
expect_peer2() { expect_peer "$1" "${2:-30}" "$cache/peer2.log" 0; }
# await_puppet [SECS]: the mock player's puppet in its last body. Its look
# comes after the first one is built; a look without a body (the mock's)
# and no body of that kind seen yet (a game just started) builds it again
# on the donor's (System.StandIn), and what was sent to the first is lost.
await_puppet() {
  local timeout=${1:-30}
  expect 'player [0-9]+: (their look \(|no look received)' "$timeout"
  since | has -E 'no V body to stand in: the donor' || return 0
  local start=$SECONDS
  while ((SECONDS - start < timeout)); do
    if (($(since | grep -cE 'puppet [0-9]+: controller handed to the engine') >= 2)); then
      echo "  ok: the puppet built again on the donor's body"
      return 0
    fi
    nap "$dir/$mark_file"
  done
  fail "the puppet built again on the donor's body has no controller within $timeout s"
}
boot_line=0
reject() {
  local pattern=${1//27450/$game_port} lines
  synced
  lines=$(since)
  # The boot's own loading screens are not a hang (ensure: boot_line).
  if [[ $pattern == *'watchdog: game thread silent'* ]] && ((boot_line > mark_line)); then
    lines=$(tail -n +$((boot_line - mark_line + 1)) <<<"$lines")
  fi
  # A teleport's loading screen (the test reset's, a scenario's own) is no
  # hang: a "silent" line within 40 lines after "elsewhere: a teleport" goes.
  if [[ $pattern == *'watchdog: game thread silent'* ]]; then
    lines=$(awk '/elsewhere: a teleport/ { t = NR } /watchdog: game thread silent/ && t && NR - t <= 40 { next } { print }' <<<"$lines")
  fi
  if grep -qE "$pattern" <<<"$lines"; then
    miss "unexpected: $(grep -E "$pattern" <<<"$lines" | head -1 | cut -c1-160)"
  else
    echo "  ok, none: $1"
  fi
}
reject_peer() {
  local from=${2:-$peer_mark}
  if tail -n +$((from + 1)) "$peer_log" 2>/dev/null | has -E "$1"; then
    miss "unexpected (peer): $(tail -n +$((from + 1)) "$peer_log" | grep -E "$1" | head -1 | cut -c1-160)"
  else
    echo "  ok, none (peer): $1"
  fi
}
# The game's own state (scripts/tandem/TestQuery.reds), not what our code
# logged it did: `query VAR WHAT [ARGS…]` asks `test query WHAT ARGS`, waits
# for this answer ("test query: WHAT ARGS = VALUE", 10 s) and sets VAR.
query() {
  local _var=$1 _asked _from _line _start=$SECONDS
  shift
  _asked="$*"
  synced
  _from=$(since | grep -cF "test query: $_asked = " || true)
  cmd test query "$_asked"
  while ((SECONDS - _start < 10)); do
    _line=$(since | grep -F "test query: $_asked = " | sed -n "$((_from + 1))p" || true)
    if [ -n "$_line" ]; then
      _line=${_line%$'\r'}
      printf -v "$_var" '%s' "${_line#*"test query: $_asked = "}"
      echo "  query $_asked: ${!_var}"
      return 0
    fi
    if since | has -F "test query: unknown: $_asked"; then fail "no such query: $_asked"; fi
    nap "$dir/$mark_file"
  done
  fail "no answer to 'test query $_asked' within 10 s"
}
# expect_value VALUE OP WANT: OP = or != (text), ~ (an ERE), < <= > >=
# (numbers). An empty value is nothing to compare: two answers that never
# came were equal.
expect_value() {
  local ok=0
  case $2 in = | !=) [ -n "$1" ] || {
    miss "nothing to compare: an empty value, expected $2 '$3'"
    return 0
  } ;; esac
  case $2 in
  =) if [ "$1" = "$3" ]; then ok=1; fi ;;
  !=) if [ "$1" != "$3" ]; then ok=1; fi ;;
  '~') if grep -qE -- "$3" <<<"$1"; then ok=1; fi ;;
  '<' | '<=' | '>' | '>=')
    if ! numeric "$1" || ! numeric "$3"; then
      miss "not numbers: '$1' $2 '$3'"
      return 0
    fi
    if awk -v a="$1" -v b="$3" "BEGIN { exit !(a + 0 $2 b + 0) }"; then ok=1; fi
    ;;
  *) fail "expect_value: no operator '$2'" ;;
  esac
  [ "$ok" = 1 ] || {
    miss "value '$1', expected $2 '$3'"
    return 0
  }
  echo "  ok: '$1' $2 '$3'"
}
# expect_changed BEFORE AFTER HOW: two answers of one query, as numbers;
# HOW: down, up, same, changed, or N / +N / -N (AFTER - BEFORE, exactly).
expect_changed() {
  if ! numeric "$1" || ! numeric "$2"; then
    miss "not numbers: '$1' -> '$2'"
    return 0
  fi
  case $3 in
  down | up | same | changed | [+-][0-9]* | [0-9]*) ;;
  *) fail "expect_changed: no such change '$3'" ;;
  esac
  awk -v b="$1" -v a="$2" -v how="$3" 'BEGIN {
    d = a - b
    if (how == "down") exit !(d < 0)
    if (how == "up") exit !(d > 0)
    if (how == "same") exit !(d == 0)
    if (how == "changed") exit !(d != 0)
    exit !(d - how < 0.005 && how - d < 0.005)
  }' || {
    miss "'$1' -> '$2' is not $3"
    return 0
  }
  echo "  ok: '$1' -> '$2' ($3)"
}
numeric() { [[ $1 =~ ^-?[0-9]+(\.[0-9]+)?$ ]]; }
# Waits on an outcome instead of a fixed `pause` before its check: the same
# check, asked again until it holds, its old pause and timeout as the
# ceiling, failing as the check would with the last answer. Only for an
# outcome that comes (a value reached, a line said): a check that something
# did NOT happen keeps its settle window (`pause`, with a comment).
#   await_value VAR OP WANT SECS WHAT [ARGS…]   `query VAR WHAT ARGS` every
#       0.5 s until expect_value's `VAR OP WANT` holds
#   await_pvalue …                              the same on the partner (pquery)
#   await_changed VAR BEFORE HOW SECS WHAT [ARGS…]  until expect_changed's
#       `BEFORE VAR HOW` holds
#   await_report SECS REGEX COMMAND…            `cmd COMMAND` (a report, said
#       again on each asking: a query, `npc threats`, `throws report`) every
#       1 s until a line it answers since matches REGEX
#   await_preport SECS REGEX COMMAND…           the same on the partner (pcmd)
value_holds() {
  case $2 in = | !=) [ -n "$1" ] || return 1 ;; esac
  case $2 in
  =) [ "$1" = "$3" ] ;;
  !=) [ "$1" != "$3" ] ;;
  '~') grep -qE -- "$3" <<<"$1" ;;
  '<' | '<=' | '>' | '>=') numeric "$1" && numeric "$3" && awk -v a="$1" -v b="$3" "BEGIN { exit !(a + 0 $2 b + 0) }" ;;
  *) return 1 ;;
  esac
}
change_holds() {
  numeric "$1" && numeric "$2" && awk -v b="$1" -v a="$2" -v how="$3" 'BEGIN {
    d = a - b
    if (how == "down") exit !(d < 0)
    if (how == "up") exit !(d > 0)
    if (how == "same") exit !(d == 0)
    if (how == "changed") exit !(d != 0)
    exit !(d - how < 0.005 && how - d < 0.005)
  }'
}
await_value() {
  local _v=$1 _op=$2 _want=$3 _secs=$4 _start=$SECONDS
  shift 4
  while :; do
    query "$_v" "$@"
    if value_holds "${!_v}" "$_op" "$_want"; then
      echo "  ok: '${!_v}' $_op '$_want' (in $((SECONDS - _start)) s)"
      return 0
    fi
    ((SECONDS - _start < _secs)) || break
    sleep 0.5
  done
  expect_value "${!_v}" "$_op" "$_want"
}
await_pvalue() {
  local _v=$1 _op=$2 _want=$3 _secs=$4 _start=$SECONDS
  shift 4
  while :; do
    pquery "$_v" "$@"
    if value_holds "${!_v}" "$_op" "$_want"; then
      echo "  ok (partner): '${!_v}' $_op '$_want' (in $((SECONDS - _start)) s)"
      return 0
    fi
    ((SECONDS - _start < _secs)) || break
    sleep 0.5
  done
  expect_value "${!_v}" "$_op" "$_want"
}
await_changed() {
  local _v=$1 _before=$2 _how=$3 _secs=$4 _start=$SECONDS
  shift 4
  while :; do
    query "$_v" "$@"
    if change_holds "$_before" "${!_v}" "$_how"; then
      echo "  ok: '$_before' -> '${!_v}' ($_how, in $((SECONDS - _start)) s)"
      return 0
    fi
    ((SECONDS - _start < _secs)) || break
    sleep 0.5
  done
  expect_changed "$_before" "${!_v}" "$_how"
}
# (who: ours or partner.) Any answer since the first ask counts: one that
# reached the mirror after its ask's second was skipped by the next ask's
# count (three-players: peer-a's marker reported, never read, 2026-11-29).
report_until() {
  local who=$1 secs=$2 pattern=${3//27450/$game_port} start=$SECONDS from='' i tag='' where='the game log'
  shift 3
  [ "$who" = ours ] || tag=' (partner)' where="the partner's log"
  while :; do
    if [ "$who" = ours ]; then
      synced
      [ -n "$from" ] || from=$(since | wc -l)
      cmd "$@"
    else
      psynced
      [ -n "$from" ] || from=$(psince | wc -l)
      pcmd "$@"
    fi
    for i in $(seq 1 10); do
      if { if [ "$who" = ours ]; then since; else psince; fi; } | tail -n +$((from + 1)) | has -E "$pattern"; then
        echo "  ok$tag: $pattern (in $((SECONDS - start)) s)"
        return 0
      fi
      if [ "$who" = ours ] && stalled; then fail "game thread silent while waiting for: $pattern"; fi
      sleep 0.1
    done
    ((SECONDS - start < secs)) || break
  done
  miss "no '$pattern' in $where within $secs s (asked again: $*)" "$pattern"
}
await_report() { report_until ours "$@"; }
await_preport() { report_until partner "$@"; }
# The thread probe (docs/architecture/testing.md): no script hook ran beside
# the script tick (on another thread while it ran) since the scenario began
# (probe_file, probe_line: its first mark, whatever marks it set after); each
# is logged the first time, then summed up.
probe_file='' probe_line=0
probe_since() {
  if [ -z "$probe_file" ]; then
    since
    return
  fi
  { mirrored "$dir/$probe_file" "$probe_line" || log_rest "$dir/$probe_file" "$probe_line"; } 2>/dev/null || true
  # A new log since (the game started again): all of the current one too.
  [ "$mark_file" = "$probe_file" ] || since
}
on_game_thread() {
  local names
  synced
  names=$(probe_since | sed -n 's/.*threads: hook \([^ ]*\) ran beside the script tick.*/\1/p' | sort -u | tr '\n' ' ' || true)
  [ -n "$names" ] || names=$(probe_since | sed -n 's/.*threads: [1-9][0-9]* hooks beside the script tick: //p' | tail -1 || true)
  [ -n "$names" ] || return 0
  fail "script hooks ran beside the script tick (queue them, testing.md): $names"
}
# No silent fallback (docs/architecture/degradations.md). What a scenario
# declares (expect_degraded, allow_fallback: ids of core/src/degraded.cpp's
# catalogue, checked by task degraded:check), and the check at its end: the
# game's registry, then what the game told the mock player.
# Allowed everywhere: the mock player sends no look unless --look, so its
# puppet wears the stand-in body ("look not received", and "stand-in look"
# when no V body is at hand). "rider upright": any scenario with the other
# game's traffic in sight, until the seat's pose takes for every rider;
# pair-riders-seated and run-judge.py count them.
degraded_expected=() degraded_allowed=('look not received' 'stand-in look' 'rider upright')
expect_degraded() {
  degraded_expected+=("$1")
  echo "  declared: the game runs without '$1'"
}
allow_fallback() { degraded_allowed+=("$1"); }
# The test roles keep their own world (host_world = off, tools/game.sh
# role): the second way home, which a guest registers as chosen ("host
# world"; story-coop.md, decision 7). Allowed until hostworld-* pass on two
# games and the roles take the trip home; a game ensured with host_world=on
# (ours, or the partner's PARTNER_KEYS) is on the one way home.
own_world_ours=1
own_world_partner=1
own_world_allowed() {
  [ "$own_world_ours" = 1 ] || [ "$own_world_partner" = 1 ] || return 0
  args+=(--allow 'host world')
}
# leaves_the_game FILE: it stops the game or goes to the main menu, itself or
# in a scenario it sources. (`cmd exit check` and `… dry` leave nothing.)
leaves_the_game() {
  local from
  sed '/^[[:space:]]*#/d' "$1" | has -E '[$]game stop|cmd exit (menu|desktop)( anyway)?[[:space:]]*$|menu_up' && return 0
  from=$(sed -nE 's/^[[:space:]]*(source|\.) (tools\/scenarios\/[^ ]+).*/\2/p' "$1" | head -1)
  [ -n "$from" ] && [ -f "$from" ] && leaves_the_game "$from"
}
no_silent_fallback() {
  local args=() id output status=0
  # (A scenario that ends out of the game, in the main menu or with the game
  # stopped, has no registry to ask. In any other the game died after the
  # last line it waited for: that was a pass.)
  if ! $game healthy >/dev/null 2>&1; then
    leaves_the_game "$scenario_file" ||
      fail "the game no longer plays at the scenario's end, and nothing in it stops the game or leaves to the menu: it crashed, closed or hangs"
    echo "  the game is not playing: its registry of what it runs without was not read"
    return 0
  fi
  for id in "${degraded_expected[@]}"; do args+=(--expect "$id"); done
  for id in "${degraded_allowed[@]}"; do args+=(--allow "$id"); done
  own_world_allowed
  output=$($game degraded "${args[@]}" 2>&1) || status=$?
  if [ "$status" != 0 ]; then
    while IFS= read -r line; do echo "  $line"; done <<<"$output"
    fail "degraded: $(grep -m1 -E '^(unexpected|missing): ' <<<"$output" || echo 'the registry could not be read') (docs/architecture/degradations.md)"
  fi
  [ ! -f "$peer_log" ] || output=$(tail -n +$((referee_from + 1)) "$peer_log" | tools/degraded.py told "${args[@]}") || status=$?
  [ "$status" = 0 ] || fail "degraded: $(head -1 <<<"$output") (docs/architecture/degradations.md)"
  echo "  ok: nothing degraded that was not declared"
}
pause() { # SECS, 1.5 too
  local until left
  [[ ${1:-} =~ ^[0-9]+(\.[0-9]+)?$ ]] || fail "pause: not a number of seconds: '${1:-}'"
  until=$(awk -v n="$(now_ms)" -v s="$1" 'BEGIN { printf "%d", n + s * 1000 }')
  while :; do
    if stalled; then
      fail "game thread silent"
    fi
    left=$((until - $(now_ms)))
    ((left > 0)) || return 0
    if ((left > 1000)); then sleep 1; else sleep "$(printf '%d.%03d' $((left / 1000)) $((left % 1000)))"; fi
  done
}

# ---- the partner game (two real games: the header's "Two real games") ----
partner=${TANDEM_PARTNER:-} pdir='' pport='' pmark_file='' pmark_line=0 partnered=''
if [ -n "$partner" ]; then
  [ "$partner" != "$instance" ] || {
    echo "TANDEM_PARTNER names this game ($instance): another instance plays the partner" >&2
    exit 2
  }
  # Its own port (tools/instance.sh port), or ours + 100 if that is ours.
  pport=${TANDEM_PARTNER_PORT:-$(tools/instance.sh port "$partner")}
  [ "$pport" != "$game_port" ] || [ -n "${TANDEM_PARTNER_PORT:-}" ] || pport=$((game_port + 100))
  # Not our GAME_DIR (exported above): the partner's own folder (its ini,
  # deploy and log were ours when it leaked, a partner_join restarted our game).
  pdir=$(GAME_DIR='' TANDEM_INSTANCE=$partner TANDEM_GAME_PORT=$pport $game where | sed -n 's/^dir=//p') || exit 2
  eval "pdir=$pdir"
fi
pgame() { GAME_DIR=$pdir TANDEM_INSTANCE=$partner TANDEM_GAME_PORT=$pport $game "$@"; }
pmark() {
  pmark_file=$(remote "cd '$pdir'; ls -t red4ext/logs/tandem-*.log | head -1")
  log_at "$pdir/$pmark_file"
  pmark_line=$log_lines
  mirror "$pdir/$pmark_file" "$pmark_line"
}
psince() {
  { mirrored "$pdir/$pmark_file" "$pmark_line" || log_rest "$pdir/$pmark_file" "$pmark_line"; } |
    { grep -av '] \[script\] test reset: ' || true; }
}
psynced() { mirror_sync "$pdir/$pmark_file"; }
# The partner's screen, kept beside ours (a pair: shot NAME, pshot NAME-partner).
# (Its path as said: the partner's own folder, never ours.)
pshot() {
  local taken
  mkdir -p "$out" && taken=$(pgame shot "$1") && cp "$(tail -1 <<<"$taken")" "$out/$1.png" || echo "  (no picture $1)"
}
pcmd() {
  local text="$*"
  text=${text//27450/$game_port}
  pgame cmd "$text" >/dev/null || fail "partner command not taken: $text"
}
# scene_info [partner] PATH: the scene's resource loaded on our game (or the
# partner's) before `story scene play` plays it: `story scene play info`
# asks for it and holds it, and the scene classifier (engine/scenes.cpp)
# reads it from the loader (a scene played without it was never classified,
# b29-b32). Asked once a second until its info line comes, 15 s at most.
scene_info() {
  local on=cmd log=since i
  if [ "$1" = partner ]; then
    on=pcmd log=psince
    shift
  fi
  for i in $(seq 1 15); do
    $on story scene play info "$1"
    pause 1 # settle: the loader's answer (the first ask says "loading, ask again"; nothing says when it is in)
    if $log | has -F "scene play: info: $1: "; then
      return 0
    fi
  done
  fail "the scene's resource did not load within 15 s: $($log | grep -F 'scene play: info: ' | tail -1 | sed 's/.*scene play: //')"
}
# A screenshot of each game at the same moment (both taken at once), kept
# as NAME.png and NAME-partner.png in the evidence.
shotpair() {
  local mine theirs
  mkdir -p "$out"
  $game shot "$1" >/dev/null &
  mine=$!
  theirs=$(pgame shot "$1-partner") || fail "no screenshot of the partner"
  wait "$mine" || fail "no screenshot of ours"
  cp "$cache/shots/$1.png" "$theirs" "$out/"
}
# partner_early: the partner out of its session, reset and at the test field
# while our own reset runs (the same steps as partner_join's, which then only
# checks them): its join arrives at once instead of through a loading screen
# from wherever the last scenario left it (23 s against 5 s, 14 takes of
# 2026-12-23), and its reset (6 to 12 s) costs nothing. Any step not done, a
# game that does not tick or a restart since: partner_join does it all, as
# before. TANDEM_PARTNER_EARLY=0: off.
early_pid='' early_log=''
partner_early() {
  early_pid=''
  [ -n "$partner" ] && [ "${TANDEM_PARTNER_EARLY:-1}" != 0 ] && grep -q '^# needs two games' "$1" || return 0
  mkdir -p "$cache"
  early_log=$cache/partner-early.log
  set -m # (a process group of its own, for early_stop)
  (
    trap - EXIT
    # (Streams of its own: ours are the scenario's to stop.)
    mirror_pid=() mirror_base=() mirror_out=() log_origin=() mirror_dir=$cache/mirror-early
    trap mirrors_stop EXIT
    fail() {
      echo "not done: $1"
      exit 1
    }
    pgame healthy >/dev/null 2>&1 || fail "the partner does not tick"
    pmark
    pcmd coop leave
    others='' said=''
    for _ in $(seq 1 20); do
      pquery others players
      [ "$others" != none ] || break
      sleep 0.5
    done
    [ "$others" = none ] || fail "still in a session: $others"
    said=$(pgame test-reset 2>&1) || fail "its reset: $said"
    echo "$said"
    from=$(psettled_lines)
    pcmd teleport home
    from=$(settled_before partner "$from")
    await_settled partner "$from" -915 1879.5 36.19 60 first >/dev/null || fail "not settled at the test field"
    echo "early: ready"
  ) >"$early_log" 2>&1 </dev/null &
  early_pid=$!
  set +m
}
# early_stop: a run that ended before its partner_join leaves nothing sending
# commands to the partner behind it.
# (Its whole process group: the command it was at would go on alone.)
early_stop() {
  local i
  [ -n "$early_pid" ] || return 0
  kill -- "-$early_pid" 2>/dev/null || true
  for i in $(seq 1 30); do
    kill -0 -- "-$early_pid" 2>/dev/null || break
    [ "$i" != 20 ] || kill -KILL -- "-$early_pid" 2>/dev/null || true
    sleep 0.1
  done
  early_pid=''
}
# early_done: partner_early ran to its end; waited for once.
early_done() {
  [ -n "$early_pid" ] || return 1
  local pid=$early_pid status=0
  early_pid=''
  wait "$pid" || status=$?
  if [ "$status" = 0 ] && grep -qx 'early: ready' "$early_log"; then return 0; fi
  echo "  partner: not ready early ($(tail -1 "$early_log" | cut -c1-160)): from the start again"
  return 1
}
# The partner out of its session and in its test state, its log marked.
partner_reset() {
  local output status=0
  pcmd coop leave
  # Out of any session before its reset (solo, the reset has nothing of
  # ours to put back): its own count of players, asked until none (a
  # session's end takes a moment; was a fixed 3 s), 10 s at most.
  local others='' i
  for i in $(seq 1 20); do
    pquery others players
    [ "$others" != none ] || break
    sleep 0.5
  done
  output=$(pgame test-reset 2>&1) || status=$?
  echo "  partner: ${output:-test reset: no answer}"
  # Its V dead, down or not healed (TestReset.reds Unwell), or kept in a
  # seat or a workspot: a new load brings it back. A boss's grab left the
  # partner's V down at 0 health and its reset said ready: the next four
  # pairs fought with a V on the ground (2026-12-21). A menu its dialogue
  # pick opened, or a hub that stays up (tools/game.sh skip_choices), the
  # same. Stopped, started again, reset again.
  if [[ $output == *'test reset: failed ('* ]]; then
    echo "  harness: the partner's reset failed: the partner stopped, started again"
    pgame stop >/dev/null 2>&1 || true
    status=0
    # shellcheck disable=SC2086 # (PARTNER_KEYS: tandem.ini keys, split)
    pgame ensure off ${PARTNER_KEYS:-} >/dev/null 2>&1 || fail "the partner game ($partner) did not start again"
    output=$(pgame test-reset 2>&1) || status=$?
    echo "  partner: ${output:-test reset: no answer}"
    # Its new log: the queries below read the one the restart left behind
    # otherwise ("no answer to the partner's 'test query world'",
    # pair-aggro and pair-car-gunfight 2026-12-22).
    pmark
  fi
  [ "$status" = 0 ] || fail "the partner game is not in its test state"
  world_runs partner
  pmark
}
partner_join() {
  local early=''
  ! early_done || early=1
  [ -n "$partner" ] || fail "no partner game: TANDEM_PARTNER=NAME (another instance, two-instances.md)"
  local output status=0 line
  # Dead on its death screen or in the main menu since its last load (an
  # earlier scenario's police shot it, and it left the session down: the
  # death the rules give, revive.md): it takes no command there, so it is
  # stopped and started again (pair-police, 2026-11-28).
  local dead
  dead=$(remote "cd '$pdir'; f=\$(ls -t red4ext/logs/tandem-*.log 2>/dev/null | head -1); [ -n \"\$f\" ] && awk '/\\[script\\] playing/ { d = 0 } /revive: our V dies: death screen|\\[script\\] main menu world: not a game/ { d = 1 } END { print d + 0 }' \"\$f\"" 2>/dev/null || echo 0)
  if [ "$dead" = 1 ]; then
    echo "  harness: the partner is on its death screen or in the main menu: stopped, started again"
    pgame stop >/dev/null 2>&1 || true
  elif ! pgame healthy >/dev/null 2>&1; then
    # Crashed or hung since its last scenario (under Proton the crash
    # handler waits forever): pair-glass's partner crashed, and each pair
    # after it failed on "coop leave", never taken (2026-11-29).
    echo "  harness: the partner does not tick (crashed, hung or not started): stopped, started again"
    mkdir -p "$out"
    keep_dead pgame "the partner's game" partner-
    pgame stop >/dev/null 2>&1 || true
  elif ! pgame cmd coop status >/dev/null 2>&1; then
    # Running and "playing" in its log, yet it takes no command: frozen
    # whole, no watchdog line (Proton's crash handler waits). b30: its log
    # stopped at a pair's closing coop leave (its last line a puppet's
    # controller detached), healthy said yes, and the 18 pairs after it
    # failed on "coop leave", never taken. Its stacks kept, then restarted.
    echo "  harness: the partner takes no command (frozen or crashed): its stacks kept, stopped, started again"
    mkdir -p "$out"
    keep_dead pgame "the partner's game" partner-
    remote "rm -f '$pdir/red4ext/plugins/tandem/tandem.cmd'" || true
    pgame stop >/dev/null 2>&1 || true
  fi
  # A sweep brings it up before its pairs (tools/sweep.sh: partner_prep) and
  # notes each start in TANDEM_PARTNER_STATE: "ok", or a "fail REASON" line
  # per start that failed since. Two in a row: every later pair fails at
  # once with the reason, instead of trying again for ~5 min each (boss-*,
  # 2026-11-29: 290 s each).
  local state=${TANDEM_PARTNER_STATE:-}
  if [ -n "$state" ] && [ "$(grep -c '^fail' "$state" 2>/dev/null || true)" -ge 2 ]; then
    fail "the partner game ($partner) is not running this build: it failed to start twice in this sweep ($(tail -1 "$state" | cut -d' ' -f2- | cut -c1-160))"
  fi
  # Started once ours plays (two starts at once trip the engine's watchdog).
  case " ${PARTNER_KEYS:-} " in *" host_world=on "*) own_world_partner=0 ;; esac
  # shellcheck disable=SC2086 # (PARTNER_KEYS: tandem.ini keys, split)
  output=$(pgame ensure off ${PARTNER_KEYS:-} 2>&1) || status=$?
  while IFS= read -r line; do echo "  partner: $line"; done <<<"$output"
  if [ "$status" != 0 ]; then
    [ -z "$state" ] || echo "fail $(tail -1 <<<"$output")" >>"$state"
    fail "the partner game ($partner) is not running this build"
  fi
  [ -z "$state" ] || echo ok >"$state"
  # Started again by ensure, or its keys: a new game, not the one readied.
  if grep -qE '^launched|reloaded' <<<"$output"; then early=''; fi
  pmark
  if [ -n "$early" ]; then
    grep -F 'test reset: ' "$early_log" | tail -1 | sed 's/^/  partner (while ours reset): /'
    world_runs partner
    pmark
  else
    partner_reset
  fi
  partnered=1
  # PARTNER_JOIN_ADDRESS: another way in (proof-loss-cover: a bad link of
  # tandem-peer shape in between), as given: pcmd's 27450 → our port moved
  # the shaper's 27450 to 27550, where nothing listens (b29).
  if [ -n "${PARTNER_JOIN_ADDRESS:-}" ]; then
    pgame cmd "coop join $PARTNER_JOIN_ADDRESS" >/dev/null || fail "partner command not taken: coop join $PARTNER_JOIN_ADDRESS"
  else
    pcmd coop join "127.0.0.1:$game_port"
  fi
  expect_partner 'in the session as player [0-9]+' 30
  expect 'joined \(player [0-9]+' 15
  # Its arrival beside our V: behind a loading screen when it joined from
  # afar (12.5 s, after which its puppet was still 912 m off on our game
  # when pair-combat-target spawned its gangers by it, 2026-11-28).
  expect_partner '(travel: arrived next to|arrival: beside .* already|arrival: given up)' 90
  pause 3
}
# The partner follows the device ID of KIND (its `device near KIND` names
# it): asked every 3 s, 45 s at most, its devices streaming in after a
# teleport (none within 200 m 5 s after its V stood there, 2026-11-28).
# (`device near` names the nearest only: another one of the kind nearer the
# partner's V answers for ever. The failure names it. Not sooner: how late
# the wanted one can stream in was never measured.)
pnear() {
  local kind=$1 id=$2 i other='' now
  for i in $(seq 1 15); do
    pmark
    pcmd device near "$kind"
    sleep 3
    if psince | has "devices: nearest $kind $id "; then
      echo "  ok (partner): follows $kind $id"
      return 0
    fi
    now=$(psince | sed -n "s/.*devices: nearest $kind \([0-9a-f]*\) .*/\1/p" | tail -1)
    [ -z "$now" ] || other=$now
  done
  fail "the partner never followed the $kind $id (device near $kind, 45 s)${other:+: its nearest is $other, two of them there; its V must stand nearer to $id}"
}
expect_partner() {
  local pattern=${1//27450/$game_port} timeout=${2:-30} start=$SECONDS
  while ((SECONDS - start < timeout)); do
    if psince | has -E "$pattern"; then
      echo "  ok (partner): $pattern"
      return 0
    fi
    nap "$pdir/$pmark_file"
  done
  miss "no '$pattern' in the partner's log within $timeout s" "$pattern"
}
# expect_partner_from FILE LINE REGEX [SECS]: as expect_partner, in the
# partner's log since an earlier mark (its pmark_file and pmark_line then).
expect_partner_from() {
  local pmark_file=$1 pmark_line=$2
  expect_partner "$3" "${4:-30}"
}
# pawait_from FILE LINE REGEX SECS: as pawait, since an earlier mark.
pawait_from() {
  local pmark_file=$1 pmark_line=$2
  pawait "$3" "$4"
}
# pawait REGEX SECS: as await, in the partner's log since its mark.
pawait() {
  local start=$SECONDS line
  while ((SECONDS - start < $2)); do
    line=$(psince | grep -E "$1" | tail -1 || true)
    if [ -n "$line" ]; then
      echo "${line%$'\r'}"
      return 0
    fi
    nap "$pdir/$pmark_file"
  done
  return 1
}
# partner_leads SECS: the partner's own world leads where it stands: the last
# word of its game on it, in its whole log (said on a change only), "run:
# ours lead here", still so 6 s on (its script reads the lead each 3 s). A
# wait for the line since a mark missed it when the partner left the host's
# side before its game had said the host's leads (pair-regroup-seated,
# 3.4 s after its arrival, 2026-12-22).
partner_leads() {
  local start=$SECONDS since_run='' last
  while ((SECONDS - start < $1)); do
    last=$(remote "grep -aoE 'openworld: our NCPD activities (run: ours lead here|wait)' '$pdir/$pmark_file' | tail -1" || true)
    last=${last%$'\r'}
    if [ "$last" = 'openworld: our NCPD activities run: ours lead here' ]; then
      [ -n "$since_run" ] || since_run=$SECONDS
      if ((SECONDS - since_run >= 6)); then
        echo "  ok (partner): its own world leads where it stands"
        return 0
      fi
    else
      since_run=''
    fi
    sleep 1
  done
  fail "the partner's own world does not lead where it stands after $1 s (its last word: ${last:-none})"
}
reject_partner() {
  local lines
  psynced
  lines=$(psince)
  if grep -qE "$1" <<<"$lines"; then
    miss "unexpected (partner): $(grep -E "$1" <<<"$lines" | head -1 | cut -c1-160)"
    return 0
  fi
  echo "  ok, none (partner): $1"
}
# seats_watch [both]: from here on where each partner's puppet sits is read
# every frame on our game (both: on the partner's too; RideWatch.reds).
# seats_kept [both]: fails when one was over 0.5 m off its seat for more than
# 0.1 s in a row since, the vehicle moving; or when none was read moving.
seats_watch() {
  cmd vehicle ride watch
  expect 'ride watch: (on|our car, )' 5
  [ "${1:-}" = both ] || return 0
  pcmd vehicle ride watch
  expect_partner 'ride watch: (on|our car, )' 5
}
seats_kept() {
  seats_said since cmd 'our game'
  [ "${1:-}" != both ] || seats_said psince pcmd "the partner's game"
}
seats_said() { # LOG CMD WHERE: its watch's verdict, asked for now
  local log=$1 ask=$2 before i verdict='ride watch: (seats kept over|a puppet LEFT its seat)' last=''
  before=$($log | grep -acE "$verdict" || true)
  $ask vehicle ride watch
  for ((i = 0; i < 20; i++)); do
    if (($($log | grep -acE "$verdict" || true) > before)); then
      last=$($log | grep -aE "$verdict" | tail -1)
      break
    fi
    sleep 0.5
  done
  last=${last#*ride watch: }
  case $last in
  'seats kept over 0 '*) miss "no puppet seated in a moving vehicle was read on $3" ;;
  'seats kept over '*) echo "  ok ($3): $last" ;;
  '') miss "no word of the seats' watch on $3 in 10 s" ;;
  *) miss "on $3: $last" ;;
  esac
}
pquery() {
  local _var=$1 _asked _from _line _start=$SECONDS
  shift
  _asked="$*"
  psynced
  _from=$(psince | grep -cF "test query: $_asked = " || true)
  pcmd test query "$_asked"
  while ((SECONDS - _start < 10)); do
    _line=$(psince | grep -F "test query: $_asked = " | sed -n "$((_from + 1))p" || true)
    if [ -n "$_line" ]; then
      _line=${_line%$'\r'}
      printf -v "$_var" '%s' "${_line#*"test query: $_asked = "}"
      echo "  partner query $_asked: ${!_var}"
      return 0
    fi
    nap "$pdir/$pmark_file"
  done
  fail "no answer to the partner's 'test query $_asked' within 10 s"
}
# car_apart LABEL LIMIT PLAYER: player PLAYER's car on both games, asked of
# both at once (`test query car player N`: its own car on its game, the
# copy on the other), no farther apart than LIMIT metres (flat); the
# places go in a note (vehicle-combat.md, "The car rolls on, still ours").
car_apart() {
  local label=$1 limit=$2 asked="car player $3" from pfrom here='' there='' line start=$SECONDS gap mine
  synced
  psynced
  from=$(since | grep -cF "test query: $asked = " || true)
  pfrom=$(psince | grep -cF "test query: $asked = " || true)
  # (Our command's own child only: a bare wait would wait for the log
  # mirrors mark and pmark started, as shotpair.)
  cmd test query "$asked" &
  mine=$!
  pcmd test query "$asked"
  wait "$mine" || fail "car_apart $label: our game did not take the command"
  while ((SECONDS - start < 10)) && { [ -z "$here" ] || [ -z "$there" ]; }; do
    [ -n "$here" ] || {
      line=$(since | grep -F "test query: $asked = " | sed -n "$((from + 1))p" || true)
      here=${line%$'\r'}
    }
    [ -n "$there" ] || {
      line=$(psince | grep -F "test query: $asked = " | sed -n "$((pfrom + 1))p" || true)
      there=${line%$'\r'}
    }
    [ -n "$here" ] && [ -n "$there" ] || nap "$dir/$mark_file"
  done
  [ -n "$here" ] && [ -n "$there" ] || fail "car_apart $label: no answer to 'test query $asked' from both games within 10 s"
  here=${here#*"test query: $asked = "}
  there=${there#*"test query: $asked = "}
  gap=$(awk -v a="$here" -v b="$there" 'BEGIN { if (split(a, p, " ") < 3 || split(b, q, " ") < 3) { print "none"; exit } printf "%.1f", sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2) }')
  note "car_apart $label: player $3's car here $here, on the partner's game $there: $gap m apart (limit $limit)"
  [ "$gap" != none ] || fail "car_apart $label: player $3's car is not on both games ($here / $there)"
  awk -v g="$gap" -v l="$limit" 'BEGIN { exit !(g <= l) }' ||
    miss "car_apart $label: player $3's car stands $gap m apart on the two games (limit $limit m)"
}
# world_fact VAR NAME [partner]: one fact of the host's world's catalogue as
# that game has it now (story.md, "The host's world": `story world fact`).
world_fact() {
  local _var=$1 _name=$2 _who=${3:-ours} _from _line _start=$SECONDS
  if [ "$_who" = partner ]; then
    psynced
    _from=$(psince | grep -c "world: fact $_name = " || true)
    pcmd story world fact "$_name"
  else
    synced
    _from=$(since | grep -c "world: fact $_name = " || true)
    cmd story world fact "$_name"
  fi
  while ((SECONDS - _start < 10)); do
    if [ "$_who" = partner ]; then
      _line=$(psince | grep "world: fact $_name = " | sed -n "$((_from + 1))p" || true)
    else
      _line=$(since | grep "world: fact $_name = " | sed -n "$((_from + 1))p" || true)
    fi
    if [ -n "$_line" ]; then
      _line=${_line%$'\r'}
      printf -v "$_var" '%s' "${_line##* = }"
      echo "  $_who fact $_name: ${!_var}"
      return 0
    fi
    if [ "$_who" = partner ]; then nap "$pdir/$pmark_file"; else nap "$dir/$mark_file"; fi
  done
  fail "no answer to 'story world fact $_name' ($_who) within 10 s"
}
# npcs_near VAR ours|partner "X Y Z" R: the shared NPCs (ours and proxies,
# alive, as `npc list` has them) within R m of a place on that game, as
# "COUNT MEAN" (their number and mean distance in m; "0 0": none). A
# distraction pulls them over (devices.md): the mean goes down on both.
# RECORD (a fifth word): only the NPCs of that record (a `device crowd`'s:
# 52 of a street's own within 30 m held the mean still, 2026-12-01).
npcs_near() {
  local _var=$1 _who=$2 _at=$3 _r=$4 _rec=${5:-} _lines _from _start=$SECONDS
  if [ "$_who" = partner ]; then
    psynced
    _from=$(psince | grep -c 'npc list: our V at' || true)
    pcmd npc list
  else
    synced
    _from=$(since | grep -c 'npc list: our V at' || true)
    cmd npc list
  fi
  while ((SECONDS - _start < 10)); do
    if [ "$_who" = partner ]; then nap "$pdir/$pmark_file"; else nap "$dir/$mark_file"; fi
    if [ "$_who" = partner ]; then _lines=$(psince); else _lines=$(since); fi
    if [ "$(grep -c 'npc list: our V at' <<<"$_lines")" -gt "$_from" ]; then
      printf -v "$_var" '%s' "$(awk -v at="$_at" -v r="$_r" -v rec="$_rec" -v from="$_from" '
        BEGIN { split(at, d, " ") }
        /npc list: our V at/ { seen++ }
        seen > from && / (ours|proxy) .* at .* alive/ && (rec == "" || index($0, " " rec " at ")) {
          for (i = 1; i <= NF; i++) if ($i == "at") { x = $(i + 1); y = $(i + 2); z = $(i + 3) }
          dx = x - d[1]; dy = y - d[2]; dz = z - d[3]; far = sqrt(dx * dx + dy * dy + dz * dz)
          if (far <= r) { n++; sum += far }
        }
        END { if (n) printf "%d %.2f", n, sum / n; else printf "0 0" }' <<<"$_lines")"
      echo "  npcs within $_r m of ($_at) on $_who: ${!_var}"
      return 0
    fi
  done
  fail "no 'npc list' from $_who within 10 s"
}
# npc_spots VAR ours|partner "X Y Z" R RECORD: each shared NPC of RECORD
# (alive, as `npc list` has it) within R m of a place on that game, one
# line each: "NPC ours|proxy DISTANCE X Y Z" (NPC: its session id, the same
# on every game; empty: none). A lure brings one NPC per investigation
# spot of its device (research §13.205): a mean over a crowd hides it.
npc_spots() {
  local _var=$1 _who=$2 _at=$3 _r=$4 _rec=$5 _lines _from _start=$SECONDS
  if [ "$_who" = partner ]; then
    psynced
    _from=$(psince | grep -c 'npc list: our V at' || true)
    pcmd npc list
  else
    synced
    _from=$(since | grep -c 'npc list: our V at' || true)
    cmd npc list
  fi
  while ((SECONDS - _start < 10)); do
    if [ "$_who" = partner ]; then nap "$pdir/$pmark_file"; else nap "$dir/$mark_file"; fi
    if [ "$_who" = partner ]; then _lines=$(psince); else _lines=$(since); fi
    if [ "$(grep -c 'npc list: our V at' <<<"$_lines")" -gt "$_from" ]; then
      printf -v "$_var" '%s' "$(awk -v at="$_at" -v r="$_r" -v rec="$_rec" -v from="$_from" '
        BEGIN { split(at, d, " ") }
        /npc list: our V at/ { seen++ }
        seen > from && / (ours|proxy) .* at .* alive/ && index($0, " " rec " at ") {
          for (i = 1; i <= NF; i++) {
            if ($i == "at") { x = $(i + 1); y = $(i + 2); z = $(i + 3) }
            if ($i == "ours" || $i == "proxy") { id = $(i - 1); kind = $i }
          }
          dx = x - d[1]; dy = y - d[2]; dz = z - d[3]; far = sqrt(dx * dx + dy * dy + dz * dz)
          if (far <= r) printf "%s %s %.2f %.2f %.2f %.2f\n", id, kind, far, x, y, z
        }' <<<"$_lines")"
      echo "  npcs of $_rec within $_r m of ($_at) on $_who: $(tr '\n' ';' <<<"${!_var}")"
      return 0
    fi
  done
  fail "no 'npc list' from $_who within 10 s"
}
# npc_came BEFORE AFTER: of the NPCs a game runs itself ("ours" in two
# npc_spots answers of that game), the one that came nearest: "NPC METRES"
# (how much nearer; "0 0": none of them).
npc_came() {
  awk 'NR == FNR { if ($2 == "ours") was[$1] = $3; next }
    $2 == "ours" && ($1 in was) && (best == "" || was[$1] - $3 > most) { best = $1; most = was[$1] - $3 }
    END { if (best == "") print "0 0"; else printf "%s %.2f\n", best, most }' \
    <(printf '%s\n' "$1") <(printf '%s\n' "$2")
}
# npc_gap NPC OWNER OTHER: how far one NPC's copy on the other game stands
# from the owner's NPC (OWNER: its game's npc_spots answer, where it is
# "ours"; OTHER: the other game's, where it is a proxy); -1: not on both.
npc_gap() {
  awk -v npc="$1" 'NR == FNR { if ($1 == npc && $2 == "ours") { x = $4; y = $5; z = $6; own = 1 } next }
    $1 == npc && $2 == "proxy" { dx = $4 - x; dy = $5 - y; dz = $6 - z; gap = sqrt(dx * dx + dy * dy + dz * dz); copy = 1 }
    END { if (own && copy) printf "%.2f\n", gap; else print -1 }' \
    <(printf '%s\n' "$2") <(printf '%s\n' "$3")
}
# lure_investigators AT RECORD OURS PARTNER: after a lure on a device at
# AT, each game's own investigator (of the NPCs of RECORD it runs, the one
# that came nearest since OURS / PARTNER, npc_spots answers taken before
# the lure) comes 3 m nearer within 20 s, and its copy on the other game
# stands within 1.5 m of it (6 s more at most: the copy follows its owner).
# Vanilla sends one NPC per investigation spot of the device (research
# §13.205), the rest turn and look.
lure_investigators() {
  local _at=$1 _rec=$2 _was=$3 _pwas=$4 _start=$SECONDS _now _pnow _id _m _pid _pm _gap _pgap
  while :; do
    npc_spots _now ours "$_at" 30 "$_rec"
    npc_spots _pnow partner "$_at" 30 "$_rec"
    read -r _id _m <<<"$(npc_came "$_was" "$_now")"
    read -r _pid _pm <<<"$(npc_came "$_pwas" "$_pnow")"
    if awk -v a="$_m" -v b="$_pm" 'BEGIN { exit !(a >= 3 && b >= 3) }'; then break; fi
    ((SECONDS - _start < 20)) || break
    sleep 0.5 # settle: asked again while they walk (no line says they arrived)
  done
  note "our investigator: npc $_id, $_m m nearer; the partner's: npc $_pid, $_pm m nearer"
  expect_value "$_m" '>=' 3
  expect_value "$_pm" '>=' 3
  _start=$SECONDS
  while :; do
    _gap=$(npc_gap "$_id" "$_now" "$_pnow")
    _pgap=$(npc_gap "$_pid" "$_pnow" "$_now")
    if awk -v a="$_gap" -v b="$_pgap" 'BEGIN { exit !(a >= 0 && a <= 1.5 && b >= 0 && b <= 1.5) }'; then break; fi
    ((SECONDS - _start < 6)) || break
    sleep 0.5 # settle: the copies follow their owners a moment later
    npc_spots _now ours "$_at" 30 "$_rec"
    npc_spots _pnow partner "$_at" 30 "$_rec"
  done
  note "npc $_id's copy on the partner $_gap m from ours; npc $_pid's here $_pgap m from the partner's"
  expect_value "$_gap" '>=' 0
  expect_value "$_gap" '<=' 1.5
  expect_value "$_pgap" '>=' 0
  expect_value "$_pgap" '<=' 1.5
}
# partner_crowd AT RECORD [SECS]: two NPCs of RECORD within 30 m of AT the
# partner's own (shared: "ours" on its list), 15 s at most. A guest's new
# NPC within 100 m of the host's V is held back (regions.md, the overlap):
# it spawns them with our V away (pair-device-distract).
partner_crowd() {
  local _start=$SECONDS _got _n _for=${3:-15}
  while :; do
    npcs_near _got partner "$1" 30 "$2"
    read -r _n _ <<<"$_got"
    [ "$_n" -lt 2 ] || return 0
    ((SECONDS - _start < _for)) || fail "the partner's crowd is not its own within $_for s ($_got)"
    sleep 0.5 # settle: asked again until its NPCs are shared (no line says when)
  done
}
# The partner's V at a spot (as `at`: within 4 m, then the world streams in).
pat() {
  local where x y z start=$SECONDS line from status=0 tries=0 fell='' lost settle_below=3
  [ "${2:-}" != lower ] || settle_below=40
  where=$(spot "$1") || fail "no fixture '$1' in $fixture_file"
  read -r x y z _ <<<"$where"
  # As at: the partner's own "teleport: settled" line there, 60 s at most;
  # its first one elsewhere fails at once. (Was: its position asked every
  # 1.5 s, then a fixed 5 s.)
  # Not held: again, as at.
  psynced
  lost=$(lost_ground partner)
  while :; do
    status=0
    from=$(psettled_lines)
    pcmd teleport "$where"
    from=$(settled_before partner "$from")
    line=$(await_settled partner "$from" "$x" "$y" "$z" 60 first) || status=$?
    [ "$status" = 3 ] && ((tries < 2)) && [ "${line##*settled at }" != "$fell" ] || break
    tries=$((tries + 1)) fell=${line##*settled at }
    again_at partner "$1" "$fell" "$lost"
  done
  if [ "$status" = 0 ]; then
    echo "  partner at $1 ($where) in $((SECONDS - start)) s"
    return 0
  fi
  [ "$status" != 3 ] || fail "the partner's V did not come to $1 ($where): the teleport did not hold, settled at ${line##*settled at } instead$(under "$z" "${line##*settled at }") (under the ground or in a wall there: a bad spot)"
  line=$(psince | grep -F 'teleport: settled at ' | tail -n +$((from + 1)) | tail -1 || true)
  fail "the partner's V did not come to $1 ($where) within 60 s (last: ${line:-not settled})"
}
# stands WHO "X Y Z [YAW]" [METRES] [DEGREES]: that V stands there now, by its
# own game's word (a teleport that held says where V landed, not where a car, a
# fall or the pilot took it since). WHO: ours or partner.
stands() {
  local _st_ask=query _st_at='' _st_said
  [ "$1" = ours ] || _st_ask=pquery
  $_st_ask _st_at position
  _st_said=$(awk -v at="$_st_at" -v want="$(spot "$2")" -v m="${3:-2}" -v deg="${4:-30}" 'BEGIN {
    split(at, a, " "); n = split(want, w, " ")
    d = sqrt((a[1] - w[1]) ^ 2 + (a[2] - w[2]) ^ 2 + (a[3] - w[3]) ^ 2)
    t = 0; if (n >= 4) { t = (a[4] - w[4]) % 360; if (t < 0) t += 360; if (t > 180) t = 360 - t }
    printf "%s %.1f m off, turned %.0f degrees away", (d <= m && t <= deg) ? "ok" : "no", d, t }')
  [ "${_st_said%% *}" = ok ] || fail "staging: $1 V does not stand at $2: ${_st_said#* } (it is at $_st_at)"
  echo "  ok ($1): stands at $2: ${_st_said#* }"
}
# body_whole / body_kept WHEN: what is there to see of the partner's puppet
# (`test query parts`: its shown meshes and the items it wears) noted while it
# stands dressed, then the same after a pose, a seat or a revive, or the
# scenario fails. Eyes alone saw a puppet without clothes, head and arms
# (revive-game, 2026-12-24).
_body_parts=''
# (The game lists what a body wears in any order: compared as a set.)
_parts_sorted() { echo "${1%%: *}: $(tr ' ' '\n' <<<"${1#*: }" | LC_ALL=C sort | paste -sd' ')"; }
body_whole() {
  query _body_parts parts
  _body_parts=$(_parts_sorted "$_body_parts")
  [[ $_body_parts =~ ^meshes\ [1-9][0-9]*\ worn\ [1-9] ]] || fail "staging: the partner's puppet is not dressed yet: $_body_parts"
}
body_kept() {
  local _bk_now=''
  query _bk_now parts
  _bk_now=$(_parts_sorted "$_bk_now")
  [ "$_bk_now" = "$_body_parts" ] || fail "the partner's puppet is not whole $1: $_bk_now, before: $_body_parts"
  echo "  ok: the partner's puppet is whole $1"
}
# body_lies / body_stands WHEN: how the partner's puppet is drawn (`test query
# lies`), or the scenario fails: lying, the engine holds it in a workspot and
# its hips are at most 0.3 m over its feet (a low crouch's: 0.35); standing,
# over 0.7. body_kept proves a pose harmless only for a body that body_lies.
body_lies() {
  local _bl=''
  query _bl lies
  [[ $_bl =~ ^spot\ 1\ hips\ (-?[0-9.]+)\  ]] || fail "the partner's puppet is in no workspot $1: $_bl"
  awk -v h="${BASH_REMATCH[1]}" 'BEGIN { exit !(h > -0.5 && h <= 0.3) }' || fail "the partner's puppet does not lie $1: $_bl"
  echo "  ok: the partner's puppet lies $1"
}
body_stands() {
  local _bs=''
  query _bs lies
  [[ $_bs =~ hips\ (-?[0-9.]+)\  ]] || fail "staging: no hips of the partner's puppet $1: $_bs"
  awk -v h="${BASH_REMATCH[1]}" 'BEGIN { exit !(h > 0.7) }' || fail "the partner's puppet does not stand $1: $_bs"
  echo "  ok: the partner's puppet stands $1"
}
# aim_at_partner ours|partner [NAME]: that V's view turned to the chest of
# NAME's V on its screen (`comms aim`, the game's own look-at; none named:
# the first), asked again until it is within 3 degrees, 10 s at most. The
# line says how far off, and what the game then says V looks at. The other V
# must stand still: a mock player in front needs `--ahead` (it steps 2 m to
# each side without: comms-ping-partner pinged a place 74 m off, 2026-12-24).
aim_at_partner() {
  local _aim_who=$1 _aim_start=$SECONDS _aim_from _aim_line='' _aim_off='' _aim_say=cmd _aim_log=since _aim_sync=synced
  shift
  if [ "$_aim_who" = partner ]; then _aim_say=pcmd _aim_log=psince _aim_sync=psynced; fi
  while ((SECONDS - _aim_start < 10)); do
    $_aim_sync
    _aim_from=$($_aim_log | grep -cF 'comms aim: ' || true)
    $_aim_say comms aim "$@"
    _aim_line=''
    while [ -z "$_aim_line" ] && ((SECONDS - _aim_start < 10)); do
      _aim_line=$($_aim_log | grep -F 'comms aim: ' | sed -n "$((_aim_from + 1))p" || true)
      [ -n "$_aim_line" ] || sleep 0.2
    done
    _aim_line=${_aim_line%$'\r'}
    _aim_off=$(sed -nE 's/.*chest ([0-9.]+) degrees off.*/\1/p' <<<"$_aim_line")
    if [ -n "$_aim_off" ] && awk -v off="$_aim_off" 'BEGIN { exit !(off <= 3) }'; then
      echo "  ok ($_aim_who): ${_aim_line#*comms aim: }"
      return 0
    fi
    sleep 0.3
  done
  fail "staging: $_aim_who V did not turn to the other V within 10 s: ${_aim_line#*comms aim: }"
}
# texts_apart NAME...: our texts on the HUD as they are drawn (`test query hud
# rects`: the down line, "bar", and the party list's), before a picture of
# them: each NAME there, each wider and higher than 0, no two of the party
# list over each other (revive-countdown 2026-12-24: three lines on one spot,
# passed until a person looked). The bar is the game's widget and its place is
# in that widget's own units, not the list's: its size alone is read. A NAME is the start of a rectangle's: "time" for "time2".
texts_apart() {
  local _ta_rects='' _ta_said
  query _ta_rects hud rects
  _ta_said=$(awk -v rects="$_ta_rects" -v names="$*" 'BEGIN {
    n = split(rects, r, "|"); if (rects == "none") n = 0
    for (i = 1; i <= n; i++) {
      split(r[i], p, " "); name[i] = p[1]; l[i] = p[2]; t[i] = p[3]; e[i] = p[4]; b[i] = p[5]
      if (e[i] - l[i] < 2 || b[i] - t[i] < 2) { print name[i] " has no size"; exit }
    }
    k = split(names, want, " ")
    for (j = 1; j <= k; j++) {
      found = 0
      for (i = 1; i <= n; i++) if (index(name[i], want[j]) == 1) found = 1
      if (!found) { print want[j] " is not on screen"; exit }
    }
    for (i = 1; i < n; i++) for (j = i + 1; j <= n; j++)
      if (name[i] != "bar" && name[j] != "bar" && l[i] < e[j] - 1 && l[j] < e[i] - 1 && t[i] < b[j] - 1 && t[j] < b[i] - 1) { print name[i] " lies over " name[j]; exit }
    print "ok"
  }')
  [ "$_ta_said" = ok ] || fail "the HUD's texts: $_ta_said ($_ta_rects)"
  echo "  ok: the HUD's texts apart: $_ta_rects"
}
# pwalk TO [PACE]: the partner's V walks on foot from where it stands to TO
# (a fixture or "X Y Z [YAW]"), as a player comes in: along the game's own
# human navmesh walk (`test query walk`, its points), the pilot at the pad
# (PACE walk, jog or sprint: jog by default), facing TO's yaw at the end.
# No walk on the navmesh, or one that gets stuck (the pilot's FAIL: where),
# fails and says so; so does a V seated or in a scene of tier 3 or more as
# it begins (pfree, 10 s). A side character's gates then open on foot, its spawn
# before its start, never in a teleport's first frames (pair-listen-vendor).
# pbusy VAR: why the partner's V cannot walk ("" none), by `test query
# busy`: held by a workspot (a stool, a bench), or in a scene of tier 3 to
# 5 (V limited, a cutscene; 6 is swimming; at 2, a vendor's greeting as V
# passes him, V walks: the Japantown ripperdoc's, 23:10 2026-12-22). Teleported off the
# barman's stool, V stayed in the sit's workspot and scene, took the view's
# input and never walked (pair-vendors-apart 21:37, 2026-12-22).
pbusy() {
  # (Names of its own: one shared with the caller's VAR would take the
  # answer instead of it, 22:53 2026-12-22.)
  local _pb_var=$1 _pb_said='' _pb_spot='' _pb_tier='' _pb_held=''
  pquery _pb_said busy
  read -r _ _pb_spot _ _pb_tier <<<"$_pb_said"
  [ "$_pb_spot" != 1 ] || _pb_held="held by a workspot (seated)"
  case $_pb_tier in
  3 | 4 | 5) _pb_held="${_pb_held:+$_pb_held, }in a scene of tier $_pb_tier" ;;
  esac
  printf -v "$_pb_var" '%s' "$_pb_held"
}
# pfree SECS WHAT: the partner's V free to walk (pbusy) within SECS, or the
# scenario fails at once naming what holds it (WHAT: for what).
pfree() {
  local _start=$SECONDS _why=''
  while :; do
    pbusy _why
    [ -n "$_why" ] || return 0
    ((SECONDS - _start < $1)) || fail "the partner's V cannot walk $2: $_why (leave it as a player does first: get up, end the conversation)"
    pause 1 # settle: a scene left behind by a teleport ends a moment later (no line says when)
  done
}
# pwalk_aside METRES "X Y Z": the partner's V, standing at X Y Z, walks METRES
# to the first of its four sides the navmesh has a walk to: it can walk.
# Asked again for 20 s: after a hop across the city the navmesh streams in a
# few seconds behind the landing (pair-regroup-seated, 00:04 2026-12-23).
pwalk_aside() {
  local x y z side sx sy to path _start=$SECONDS
  read -r x y z _ <<<"$2"
  while :; do
    for side in "1 0" "0 1" "-1 0" "0 -1"; do
      read -r sx sy <<<"$side"
      to=$(awk -v x="$x" -v y="$y" -v z="$z" -v a="$sx" -v b="$sy" -v m="$1" 'BEGIN { printf "%.2f %.2f %.2f", x + a * m, y + b * m, z }')
      # shellcheck disable=SC2086 # (three numbers)
      pquery path walk $to
      [ "$path" = none ] || {
        pwalk "$to"
        return 0
      }
    done
    ((SECONDS - _start < 20)) || break
    sleep 2
  done
  fail "no walk on the game's navmesh $1 m to any side of the partner's V ($2) in 20 s"
}
pwalk_n=0
pwalk() {
  local where x y z yaw path pace=${2:-jog} file log total=0 n=0 status=0
  where=$(spot "$1") || fail "no fixture '$1' in $fixture_file"
  # Seated or in a scene, a walk never moves V: said at once, not stuck.
  pfree 10 "to $1"
  read -r x y z yaw <<<"$where"
  pquery path walk "$x" "$y" "$z"
  [ "$path" != none ] || fail "no walk on the game's navmesh from the partner's V to $1 ($where): another spot to walk in from"
  pwalk_n=$((pwalk_n + 1))
  mkdir -p "$out"
  file="$out/pwalk-$pwalk_n.pilot" log="$out/pilot-partner-walk-$pwalk_n.log"
  {
    echo "# the partner's walk to $1 ($where), from the navmesh's points"
    echo "needs veh == 0"
    awk -v path="$path" -v pace="$pace" 'BEGIN {
      k = split(path, p, "|")
      for (i = 2; i <= k; i++) {
        split(p[i - 1], a, " "); split(p[i], b, " ")
        d = sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
        printf "walk %s %s within %s pace %s timeout %d\n", b[1], b[2], (i == k ? "0.8" : "1.2"), pace, d / 1.2 + 10
      }
    }'
    if [ -n "$yaw" ]; then
      awk -v x="$x" -v y="$y" -v yaw="$yaw" 'BEGIN { r = yaw * atan2(1, 1) / 45; printf "face %.2f %.2f tolerance 20 timeout 10\n", x - sin(r) * 3, y + cos(r) * 3 }'
    fi
  } >"$file.steps"
  n=$(grep -c '^walk ' "$file.steps" || true)
  total=$(awk '$1 == "walk" { t += $NF } END { print t + 30 }' "$file.steps")
  {
    echo "limit $total"
    cat "$file.steps"
  } >"$file"
  rm -f "$file.steps"
  echo "  partner walks to $1 ($n step(s) of the navmesh's walk)"
  pgame pilot run "$file" >"$log" 2>&1 || status=$?
  [ "$status" = 0 ] || fail "the partner's walk to $1 did not get there: $(grep -E 'FAIL|stuck' "$log" | tail -1 | cut -c1-200) ($log)"
}
# pcross OUT IN [OUT IN]...: the partner's V crosses a side character's gate
# on foot, as a player does: put at OUT, a few metres past the distance
# that starts his conversation (research story.md §13.247), its landing
# awaited (pat), then walking the 6 to 12 m to IN, inside (pwalk: the
# game's navmesh walk reaches some 25 m, about 63 points; a stuck walk
# fails). The next pair when the navmesh has no walk from OUT; none:
# fails, naming them. The mark is set after the landing: a start the walk
# brings is read from there. Then a teleport to his counter for his hub
# (the start already made: his spawn and cast came with it). (Its spots
# are not named `out`: pwalk writes its pilot files under the scenario's
# $out, which a local of that name sent to the worktree's root, round
# 151447.)
pcross() {
  local spot_out spot_in where x y z path tried=''
  while (($# >= 2)); do
    spot_out=$1 spot_in=$2
    shift 2
    where=$(spot "$spot_in") || fail "no fixture '$spot_in' in $fixture_file"
    read -r x y z _ <<<"$where"
    pat "$spot_out"
    pmark
    pquery path walk "$x" "$y" "$z"
    if [ "$path" != none ]; then
      pwalk "$spot_in"
      return 0
    fi
    tried+=" $spot_out->$spot_in"
  done
  fail "no walk on the game's navmesh across the gate:$tried"
}
# car_comes query|pquery (take_car's `car`, `here`): where its car and V are. With
# TAKE_CAR_FAR, once the car is that near V or 20 s are over: said parked at once, it
# was still on its way, 35 to 44 m off, and V was put beside it there (2026-12-29).
car_comes() {
  local since_s=$SECONDS
  while :; do
    "$1" car summons ours
    "$1" here position
    [ "${TAKE_CAR_FAR:-0}" != 0 ] && [ "$car" != none ] || return 0
    ! awk -v c="$car" -v h="$here" -v far="$TAKE_CAR_FAR" 'BEGIN { split(c, p, " "); split(h, q, " "); exit !((p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2 > far * far) }' || ((SECONDS - since_s >= 20)) || {
      sleep 1 # settle: asked again, no line says it has come
      continue
    }
    return 0
  done
}
# take_car [partner]: our V (the partner's) at the wheel of its own car. The
# pilot calls it (summon-car.pilot: V's active car, the save's first car
# only when none is active; the test reset sent the last one away); once it is said parked, where it arrived or where it stuck on its
# way (the summon never ending: 41 m off, 2026-11-28; pair-car-gunfight,
# 2026-12-06), a V over 6 m from it is put 3.5 m from it on its own side,
# facing it, then gets in at the wheel by the door (mount-car.pilot).
take_car() {
  local who=${1:-ours} run=$game ask=query to=at report=await_report name='our V' log=pilot
  local car='' here='' gap tx ty tz yaw
  if [ "$who" = partner ]; then
    run=pgame ask=pquery to=pat report=await_preport name="the partner's V" log=pilot-partner
  fi
  mkdir -p "$out"
  $run pilot run tools/pilot/routines/summon-car.pilot >"$out/$log-summon.log" 2>&1 ||
    fail "$name did not call its car: $(tail -2 "$out/$log-summon.log" | tr '\n' ' ')"
  $report 60 'garage cars: ours [^ ]+ .* said parked' garage cars
  car_comes "$ask"
  [ "$car" != none ] || fail "$name's car is not in its world"
  # Left far off by an earlier drive (a car called while one is out stays where
  # that one is, against a wall 230 m away, 2026-12-26): another of ours is
  # called beside V. (TAKE_CAR_FAR: how far is far, 100 m; 0: always another.)
  if awk -v c="$car" -v h="$here" -v far="${TAKE_CAR_FAR:-100}" 'BEGIN { split(c, p, " "); split(h, q, " "); exit !((p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2 > far * far) }'; then
    note "$name's car is over ${TAKE_CAR_FAR:-100} m off: another one called"
    if [ "$who" = partner ]; then pcmd garage summon other; else cmd garage summon other; fi
    pause 3 # settle: the first one goes, the other spawns before it is asked for
    $run pilot run tools/pilot/routines/summon-car.pilot >"$out/$log-summon.log" 2>&1 ||
      fail "$name did not call its other car: $(tail -2 "$out/$log-summon.log" | tr '\n' ' ')"
    $report 60 'garage cars: ours [^ ]+ .* said parked' garage cars
    car_comes "$ask"
    [ "$car" != none ] || fail "$name's other car is not in its world"
  fi
  read -r gap tx ty tz yaw < <(awk -v c="$car" -v h="$here" 'BEGIN {
    split(c, p, " "); split(h, q, " ")
    dx = q[1] - p[1]; dy = q[2] - p[2]; d = sqrt(dx * dx + dy * dy)
    if (d < 0.1) { dx = 1; dy = 0; d = 1 }
    x = p[1] + dx / d * 3.5; y = p[2] + dy / d * 3.5
    # The yaw that faces the car (forward is +Y turned by the yaw).
    printf "%.1f %.2f %.2f %.2f %.1f\n", d, x, y, p[3] + 0.3, atan2(-(p[1] - x), p[2] - y) * 45 / atan2(1, 1)
  }')
  note "$name's car parked $gap m off"
  if awk -v d="$gap" 'BEGIN { exit !(d > 6) }'; then
    $to "$tx $ty $tz $yaw"
  fi
  $run pilot run tools/pilot/routines/mount-car.pilot >"$out/$log-mount.log" 2>&1 ||
    fail "$name did not take its car: $(tail -2 "$out/$log-mount.log" | tr '\n' ' ')"
}
# Both games' parity dumps at one moment, compared: no difference in this
# category (devices: only ENTITY's, when given).
compare() {
  local category=$1 entity=${2:-} output status=0 shots
  [ -n "$partner" ] && [ "$instance" != main ] || fail "compare needs two instances (TANDEM_INSTANCE, TANDEM_PARTNER)"
  # (With a screenshot of each game at that moment, on the game machine:
  # NAME-INSTANCE.png in the instance's run/ folder, named in compare.txt.)
  shots=compare-${category}-$(date +%H%M%S)
  output=$(python3 tools/world-compare.py --instances "$instance" "$partner" --near 60 --only "$category" ${entity:+--entity "$entity"} --shots "$shots" 2>&1) || status=$?
  output+=$'\n'"screenshots: $shots-$instance.png, $shots-$partner.png"
  grep -E "^(== |  $category)" <<<"$output" | sed 's/^/  /' || true
  mkdir -p "$out" && printf '%s\n' "$output" >>"$out/compare.txt"
  if [ "$category" = devices ] && [ -n "$entity" ] && ! grep -qE '^  devices: [1-9][0-9]* on both' <<<"$output"; then
    fail "device $entity is not followed by both games (a parity dump each)"
  fi
  if [ "$category" = street ] && ! grep -qE '^  street: [1-9][0-9]* lights on both' <<<"$output"; then
    fail "no traffic light known to both games within 60 m (a parity dump each)"
  fi
  [ "$status" = 0 ] || fail "the two games differ in $category${entity:+ ($entity)}: $(grep -m1 -E "^  $category: " <<<"$output" || tail -1 <<<"$output")"
  echo "  ok: both games show the same $category${entity:+ of $entity}"
}
# A boss fight on two games (bosses.md, "Scenarios"). Our game hosts and
# runs the boss (a boss is pinned to its game); the partner fights it from
# 3 m (BOSS_NEAR m: a boss as wide as the Chimera), our V 30 m back so the
# boss's own pick is free to fall on the partner. God mode on both: the
# fight's end must not end a V (revive.md).
# BOSS_LATE=1: the partner joins once the boss is at 45 % (a guest who joins
# mid-fight: its proxy must start in the host's phase).
# BOSS_AI_EVENT=NAME: the boss's behaviour sends its components that AI
# event (Oda's BladesOn, Kurt's KnifeOn, Cerberus's CerberusScan): the
# partner's proxy hears it too. BOSS_CAMO=1: the partner cloaks; the boss's
# camo check sees its puppet cloaked (BOSS_CAMO_NEAR m from the boss again
# after a grab took it out, detected first). BOSS_SCRIPTED_KILL=1: the boss's
# scripted kill of the partner's puppet (Cerberus's) is done to the
# partner's V on its own game. BOSS_GRAB=1: its one attack is a grab that
# kills (Cerberus's, research §13.209), no ordinary blow or shot: the
# grab's blow lands on the partner's game, whose V goes out and gets up
# (revive.md). BOSS_GRAB_OWNER=1 (with BOSS_GRAB): that grab is decided by
# our sweep on the partner's puppet's capsule (Grabs.reds): it lands there,
# our boss plays its half with the puppet, and the partner's V plays its
# own half on its game. BOSS_INVULNERABLE=1: it cannot be hurt (Cerberus's record:
# immortal, IsInvulnerable, no health): the partner's hits leave its
# health as it was on both games.
boss_fight() {
  local record=$1 name=$2 me bx by bz bid spots phase pphase health after bar pbar targets peffects pspots state pfile pline phealth pafter
  ensure host
  if [ -z "${BOSS_LATE:-}" ]; then
    partner_join
    me=$(psince | grep -oE 'in the session as player [0-9]+' | tail -1 | awk '{ print $NF }')
    # The partner's V takes the boss's hits (checked below), never down:
    # "god immortal". Under "god on" (Invulnerable, GodMode.reds) the
    # engine ends every hit on it before DealDamages, where the hit lines
    # are said (InvulnerabilityCheck: no damage, final.reds 2.50:175783).
    pcmd god immortal
  fi
  cmd god on
  mark
  # The partner's mark before the spawn: its proxy comes, and is said, as
  # soon as the boss is shared (a mark after it missed that line in every
  # boss scenario, 2026-11-29). A late partner's mark is partner_join's.
  [ -n "${BOSS_LATE:-}" ] || pmark
  # The partner's log from the fight's start (BOSS_GRAB): the marks below
  # cut what came before them, and Cerberus grabbed in its first 5 s
  # (boss-cerberus 2026-12-06 11:28).
  pfile=$pmark_file pline=$pmark_line
  # A late partner's boss is hostile to the puppets only: alone with our V
  # it took it out of the fight (boss-late-join, below).
  if [ -n "${BOSS_LATE:-}" ]; then cmd boss spawn "$record" puppets; else cmd boss spawn "$record"; fi
  expect 'bosses: spawning [^ ]+ 15 m ahead at [-0-9.]+ [-0-9.]+ [-0-9.]+ \(true\)' 10
  read -r bx by bz < <(since | grep -oE 'spawning [^ ]+ 15 m ahead at [-0-9.]+ [-0-9.]+ [-0-9.]+' | tail -1 | awk '{ print $7, $8, $9 }')
  note "the boss: $(since | grep -oE 'spawning [^ ]+' | tail -1 | cut -d' ' -f2) at $bx $by $bz"
  expect 'npc hostile: now hostile' 20
  expect 'bosses: our boss [0-9]+ [^ ]+ \([a-z]+, type [0-9]+, [0-9]+ weak spots\) shared' 15
  spots=$(since | grep -oE 'bosses: our boss [0-9]+ [^ ]+ \([a-z]+, type [0-9]+, [0-9]+ weak spots\) shared' | tail -1 | grep -oE '[0-9]+ weak spots' | cut -d' ' -f1)
  bid=$(since | grep -oE 'bosses: our boss [0-9]+ [^ ]+ \([a-z]+, type [0-9]+, [0-9]+ weak spots\) shared' | tail -1 | awk '{ print $4 }')
  if [ -n "${BOSS_LATE:-}" ]; then
    # Alone with our V, Smasher's scripted takedown flatlined it through
    # god mode 15 m off (2026-12-01), and 80 m off took it 2 km away, the
    # boss then out of range and forgotten before the partner came (b30):
    # spawned hostile to the puppets only, it leaves our V be.
    # Down to 45 % before anyone joins: its phase moves on here alone.
    cmd boss health 45
    # (FloatToStringPrec drops a whole number's ".0": "45% health".)
    expect 'bosses: our boss [0-9]+ set to 45(\.0)?% health' 5
    pause 3 # settle: its phase moves on here alone before anyone joins; no line shows it
    partner_join
    me=$(psince | grep -oE 'in the session as player [0-9]+' | tail -1 | awk '{ print $NF }')
    pfile=$pmark_file pline=$pmark_line
    pcmd god immortal
  fi
  [ -n "$me" ] || fail "the partner's player number was not in its log"
  note "the partner is player $me"
  # The partner 3 m from it, our V 30 m back. The Chimera's body is wider:
  # sent 3 m from its middle, the partner's V was thrown out of it into the
  # air and landed 13 m off (boss-chimera, 2026-12-05: the host saw its
  # copy's air placement, then its landing), so it stands BOSS_NEAR m off.
  pat "$(awk -v x="$bx" -v d="${BOSS_NEAR:-3.0}" 'BEGIN { print x + d }') $by $bz"
  at "$bx $(awk -v y="$by" 'BEGIN { print y - 30.0 }') $bz"
  expect_partner 'bosses: proxy [0-9]+ [^ ]+ \([a-z]+, type [0-9]+, [0-9]+ weak spots\) here' 20
  # The same phase on both (its PhaseN effect: the ones its scripts read).
  query phase boss phase
  await_pvalue pphase = "$phase" 12 boss phase
  # The game's own boss bar on both HUDs, for a boss the game gives one
  # (rarity Boss or MaxTac: none is asked for another).
  local barless=''
  if since | grep -E 'bosses: our boss [0-9]+ has no boss bar in the game' >/dev/null; then
    barless=1
    note "this boss has no bar in the game: no bar asked on either"
  else
    expect_partner 'bosses: boss bar for proxy [0-9]+ [^ ]+ asked on our HUD' 30
    expect 'bosses: boss bar for our boss [0-9]+ [^ ]+ asked on our HUD' 30
    await_value bar = shown 12 boss bar
    await_pvalue pbar = shown 10 boss bar
    shot "$name-bar"
    pshot "$name-bar-partner"
  fi
  # A blow that landed before the marks below counts (Oda's six fell in the
  # 20 s before her AI event's mark, none after: boss-oda 2026-11-29).
  local hit_re="combat: npc hit applied to our V|shots: npc [0-9]+'s shot hit our V" early=''
  if psince | has -E "$hit_re"; then early=1; fi
  if [ -n "${BOSS_GRAB:-}" ]; then
    # Whom it attacks: the partner, 3 m off, first (our V 30 m back: one it
    # detects is hunted too, as vanilla hunts the player). Its attack, the
    # grab, is a finisher pair that kills (CerberusGrabAttackEffect01 or
    # Back, ForceKill: q305 is lost): it lands on the partner's game, the
    # pair's blow on its V (the owner hands it its grab at the puppet:
    # Shots.reds HandAttacks), which goes out, not dead, and gets up beside
    # ours (revive.md). Before the AI event and the cloak: an out V holds
    # no cloak.
    expect "bosses: our boss [0-9]+ targets player $me" 30
    # One grab, the owner's: handed to the partner's game, whose proxy
    # makes it at its V; the proxy's own are refused there
    # (combat::RefusesProxyGrab: boss-cerberus 2026-12-21 10:02, the
    # partner's proxy grabbed before the owner's boss started any grab).
    expect "shots: npc [0-9]+'s [^ ]+ at player $me handed to their game" 40
    expect_partner_from "$pfile" "$pline" "shots: npc [0-9]+'s [^ ]+ at us made by its proxy" 20
    expect_partner_from "$pfile" "$pline" "combat: npc hit applied to our V: .*a paired grab's blow" 40
    expect_partner_from "$pfile" "$pline" 'revive: our V is (out|down)' 15
    # Up beside ours once ours is out of combat 3 s, else 30 s out
    # (revive::RespawnWhy, kCalmFor, kOutFor), then its spot (2 s). Our
    # boss, out of its half as the partner goes out (#915), fights our V on:
    # the 30 s, not the 3 s with a boss stuck in its finisher
    # (boss-grab-owner 2026-12-21 14:11: up due 30.0 s after out, the
    # window closed at 29.9 s).
    expect_partner_from "$pfile" "$pline" 'revive: our V is up' 40
    if (pmark_file=$pfile pmark_line=$pline && psince) | has -E "threats: proxy [0-9]+'s own [^ ]+ refused"; then
      note "the partner's proxy tried its own grab, refused"
    fi
    if [ -n "${BOSS_GRAB_OWNER:-}" ]; then
      # Decided here: our sweep found the puppet's capsule (one grab, ours);
      # the partner's proxy made it at its V for V's half, as told.
      expect "grabs: npc [0-9]+'s grab landed on player $me's puppet here" 40
      expect_partner_from "$pfile" "$pline" "grabs: npc [0-9]+'s grab, decided on its owner's game, holds our V" 20
    fi
    shot "$name-grab"
    pshot "$name-grab-partner"
  fi
  if [ -n "${BOSS_AI_EVENT:-}" ]; then
    pmark
    cmd boss ai "$BOSS_AI_EVENT"
    expect "bosses: our npc [0-9]+'s AI event $BOSS_AI_EVENT to its proxies" 10
    expect_partner "bosses: proxy [0-9]+ hears its owner's AI event $BOSS_AI_EVENT" 10
    shot "$name-ai"
    pshot "$name-ai-partner"
  fi
  if [ -n "${BOSS_CAMO:-}" ]; then
    # Seen while cloaked is a detection begun before the cloak
    # (CerberusDetectionOpticalCamo: detected at 1 or more and cloaked; a
    # cloak turns a V's visible object off, as vanilla's SetInvisible). A
    # V the grab took out got up beside ours, 30 m back, where the boss
    # sees nobody (boss-cerberus 2026-12-21: the puppet at 0 % from then
    # on): the partner back BOSS_CAMO_NEAR m from it, cloaked as soon as
    # it detects them, before it runs in for another grab.
    if [ -n "${BOSS_GRAB:-}" ]; then
      local bat
      query bat boss at
      pat "$(awk -v d="${BOSS_CAMO_NEAR:-6.0}" '{ print $1 + d, $2, $3 }' <<<"$bat")"
      await_report 12 'bosses: camo check: puppet [0-9]+ cloaked false, detected ([1-9]|[0-9]{2,})' boss camo
    fi
    pmark
    pcmd boss cloak
    expect_partner 'bosses: our V cloaked' 5
    await_report 12 'bosses: camo check: puppet [0-9]+ cloaked true' boss camo
    # Seen cloaked (detected at 1 or more): CerberusDetectionOpticalCamo's
    # answer for the puppet, as vanilla's for the player.
    await_report 12 'bosses: camo check of our boss [0-9]+: a cloaked V seen true' boss camo
  fi
  # Whom it attacks: the partner, 3 m off, for a while; its attacks reach
  # the partner's V on the partner's game: a blow as the host's hit, a
  # shot as the partner's game decides it (Shots.reds: the host leaves a
  # shot's hit on a guest to the guest's game; the Animals' boss fires its
  # HMG).
  if [ -z "${BOSS_GRAB:-}" ]; then
    expect "bosses: our boss [0-9]+ targets player $me" 30
    if [ -n "$early" ]; then
      echo "  ok (partner): $hit_re (before the marks)"
    else
      expect_partner "$hit_re" 40
    fi
  fi
  await_value targets '~' "(^|,)$me:" 15 boss targets
  note "whom the boss attacked (player:seconds): $targets"
  # The partner's hits on its proxy are the host boss's.
  query health boss health
  [ -z "${BOSS_INVULNERABLE:-}" ] || pquery phealth boss health
  # (On the boss by its id: from BOSS_NEAR m, a passer-by's proxy may be
  # nearer to the partner than the boss.)
  pcmd npc punch 40 npc "$bid"
  pcmd npc punch 40 npc "$bid"
  pcmd npc punch 40 npc "$bid"
  # Its owner judges them: a protected boss's floor holds, or its
  # invulnerability leaves them none (TandemCombat.OwnerJudgesProtection).
  if [ -n "${BOSS_INVULNERABLE:-}" ]; then
    expect "outcomes: ($bid struck by player $me: 0(\.0+)? of |player $me's strike on $bid deals no damage here)" 15
  else
    # (More than 0 health: a hit that took none passed. Each real one took
    # 9 to 17 of some 14000, too little for the health in % below to show.)
    expect "outcomes: ($bid struck by player $me: (0\\.0*[1-9]|[1-9])[0-9.]* of |player $me's strike on $bid deals no damage here)" 15
  fi
  pause 2 # settle: the three punches landed before its health is noted; no line counts them
  query after boss health
  note "its health before the partner's hits: $health%, after: $after%"
  if [ -n "${BOSS_INVULNERABLE:-}" ]; then
    # Unhurt on both games: the owner's boss and the partner's proxy.
    expect_value "$after" = "$health"
    pquery pafter boss health
    expect_value "$pafter" = "$phealth"
  fi
  # A weak spot broken on the host breaks on the partner's proxy too.
  local hspots=''
  [ "${spots:-0}" -gt 0 ] && query hspots boss spots
  if [[ $hspots =~ ^0(,|$) ]]; then
    # Already broken before the partner came: Smasher's phase 2 (below 50 %)
    # breaks every weak spot, so `boss spot 0` changes nothing and no new
    # "lowered" line comes (boss-late-join, b32). The late proxy wears it.
    note "its weak spots were broken before the partner came ($hspots)"
    pquery pspots boss spots
    expect_value "$pspots" '~' '^0(,|$)'
  elif [ "${spots:-0}" -gt 0 ]; then
    pmark
    cmd boss spot 0
    expect 'bosses: our boss [0-9]+ now [0-9]+ effect\(s\) .*, weak spots 0' 10
    expect_partner 'bosses: proxy [0-9]+ wears its owner.s state: .* [1-9][0-9]* weak spot\(s\) lowered' 10
    pquery pspots boss spots
    expect_value "$pspots" '~' '^0(,|$)'
  else
    note "no weak spot on this boss: nothing to break"
  fi
  query phase boss phase
  pquery pphase boss phase
  expect_value "$pphase" = "$phase"
  pquery peffects boss effects
  note "its phase: $phase on both; effects it wears on the partner's: $peffects"
  shot "$name-fight"
  pshot "$name-fight-partner"
  if [ -n "${BOSS_SCRIPTED_KILL:-}" ]; then
    local ppos from
    pmark
    from=$(psettled_lines)
    cmd boss scripted-kill
    expect 'bosses: our npc [0-9]+.s scripted kill of player [0-9]+.s V: sent to their game' 10
    expect_partner 'bosses: npc [0-9]+.s scripted kill sends our V to -2174' 10
    await_pvalue ppos '~' '^-217[0-9]' 13 position
    # Wait until the partner's V stands there with the world running: past
    # the loading screen, the world streamed around it. Its position says
    # -2174 the moment the kill sends it. A teleport back sent 1.4 s later,
    # while that loading screen was still up, put V at the spot's x, y with
    # no ground streamed under it. V fell to z -101, and the game's rescue
    # put it back where it had stood before the kill, 4.7 m off
    # (boss-cerberus 2026-12-21 15:45).
    await_settled partner "$from" '' '' '' 60 >/dev/null || fail "the partner's V did not settle within 60 s of its scripted kill"
    # Back beside the boss for its death.
    pat "$(awk -v x="$bx" 'BEGIN { print x + 3.0 }') $by $bz"
    pause 3 # settle: the boss's proxy there again around the partner, back from afar, before its death; no line shows it
  fi
  # Its death on both, and both bars gone.
  pmark
  cmd boss kill
  expect 'bosses: our boss [0-9]+ [^ ]+ died here' 10
  expect_partner 'bosses: proxy [0-9]+ [^ ]+ died here' 15
  pquery state boss state
  expect_value "$state" = dead
  # Each game ends the bar it asked, as vanilla ends it on a boss's death
  # (bosses::BarFor: the notifier with combatEnded on its own V).
  if [ -z "$barless" ]; then
    expect 'bosses: boss bar for our boss [0-9]+ [^ ]+ let go \(died\)' 5
    expect_partner 'bosses: boss bar for proxy [0-9]+ [^ ]+ let go \(died\)' 5
  fi
  await_value bar = hidden 13 boss bar
  await_pvalue pbar = hidden 10 boss bar
  shot "$name-dead"
  pshot "$name-dead-partner"
  cmd god off
  pcmd god off
  reject_partner 'degraded: fallback boss state'
  reject 'watchdog: game thread silent'
  reject_partner 'watchdog: game thread silent'
}
# The partner's end of a scenario: no hook beside its tick, nothing degraded
# undeclared (as on_game_thread, no_silent_fallback); then it leaves.
partner_checks() {
  [ -n "$partnered" ] || return 0
  local names args=() id output status=0
  psynced
  names=$(psince | sed -n 's/.*threads: hook \([^ ]*\) ran beside the script tick.*/\1/p' | sort -u | tr '\n' ' ' || true)
  [ -z "$names" ] || fail "the partner's script hooks ran beside its script tick (testing.md): $names"
  for id in "${degraded_expected[@]}"; do args+=(--allow "$id"); done
  for id in "${degraded_allowed[@]}"; do args+=(--allow "$id"); done
  own_world_allowed
  output=$(pgame degraded "${args[@]}" 2>&1) || status=$?
  if [ "$status" != 0 ]; then
    while IFS= read -r line; do echo "  partner: $line"; done <<<"$output"
    fail "degraded on the partner: $(grep -m1 -E '^(unexpected|missing): ' <<<"$output" || echo 'its registry could not be read')"
  fi
  echo "  ok: nothing degraded on the partner that was not declared"
}

# A guest's leave puts its story back exactly (story.md, "Saves"). The
# session ends inside the scenario, after its other checks (the mock player
# stopped when our game joined it, the partner's coop leave in a two-game
# one), and the guest's log is read for a story not put back: any scenario
# that does not declare expect_story_lost fails on it, on either game.
# Before, both leaves came after the verdict (the next scenario's teardown,
# the partner's coop leave), and the next repair restarted a game left
# locked: every guest leave of the 2026-12-22 sweeps lost its story unseen.
story_lost=''
expect_story_lost() {
  story_lost=1
  echo "  declared: the guest's story may not be put back at the leave"
}
leave_checks() {
  local role ended='' lost lines='journal: restore mismatch|save: stays locked \(our story could not be put back'
  role=$(ensure_of "$scenario_file")
  role=${role%% *}
  if [ -n "$partnered" ] && grep -q '^# needs two games' "$scenario_file"; then
    pmark
    pgame cmd coop leave >/dev/null 2>&1 || true
    ended=1
  elif [ "$role" = join ] && peers_running; then
    pkill -x tandem-peer 2>/dev/null || true
    ended=1
  fi
  # (Ended here: the guest's story off, its leave's last line, 12 s at
  # most. Ended by the scenario itself, its mock player already gone: read
  # as it is.)
  for _ in $(seq 1 24); do
    [ -n "$ended" ] || break
    if [ "$role" = join ]; then
      synced
      probe_since | has 'story: off' && break
    else
      psynced
      psince | has 'story: off' && break
    fi
    sleep 0.5
  done
  synced
  [ -z "$partnered" ] || psynced
  [ -z "$story_lost" ] || return 0
  # (Ours since the scenario began: a leave of its own too.)
  lost=$(probe_since | grep -oE "($lines|journal: leave: not as before).*" | head -4 | tr '\n' '|' || true)
  [ -z "$lost" ] || fail "our story was not put back at the leave: $lost"
  if [ -n "$partnered" ]; then
    lost=$(psince | grep -oE "($lines|journal: leave: not as before).*" | head -4 | tr '\n' '|' || true)
    [ -z "$lost" ] || fail "the partner's story was not put back at the leave: $lost"
  fi
  echo "  ok: no story lost at a leave (ours$([ -z "$partnered" ] || echo ", the partner's"))"
}

# The last scenario's session ends in the game after its mock player stops:
# "player N left", "marker: player N removed" (host), "session ended",
# "save: leave cleaning -> solo" (guest). Those lines belong to the last
# scenario, not to the next one's mark: wait until a host's "left" or a
# guest's "cleaning -> solo" and 1 s without such a line, or 2 s without
# one, or nothing of it in the first 3 s; 8 s at most. Never fails.
teardown() {
  remote "bash -s -- '$dir'" <<'REMOTE' || true
cd "$1" || exit 0
f=$(ls -t red4ext/logs/tandem-*.log 2>/dev/null | head -1)
[ -n "$f" ] || exit 0
from=$(wc -l <"$f")
lines='session ended|player [0-9]+ left|left the session|save: leave |saves: |save: back from co-op|marker: player [0-9]+ removed|revive: (the session ended|we left)'
seen=0 last=0 still=0 done=0
for i in $(seq 1 16); do
  sleep 0.5
  new=$(tail -n +$((from + 1)) "$f")
  seen=$(grep -cE "$lines" <<<"$new" || true)
  grep -qE 'player [0-9]+ left|save: leave cleaning -> solo' <<<"$new" && done=1
  if [ "$seen" = "$last" ]; then still=$((still + 1)); else still=0; last=$seen; fi
  [ "$seen" = 0 ] && [ "$i" -ge 6 ] && break
  [ "$seen" -gt 0 ] && [ "$still" -ge 4 ] && break
  [ "$done" = 1 ] && [ "$still" -ge 2 ] && break
done
[ "$seen" = 0 ] || echo "the last session's end: $seen lines in $((i / 2)) s"
REMOTE
}

# What an earlier scenario can leave that test reset cannot undo, repaired
# before this one (each repair a "harness:" line): V dead on the death
# screen, saving locked after a story that could not be put back, or the
# game in the main menu (exit-host; all until a save loads: the game is
# stopped, the scenario's ensure starts it again); co-op left off (coop leave) in the role this scenario runs in,
# which ensure would not restart: hosted or joined again from the co-op
# menu, at tandem.ini's address.
# ensure_of FILE: its first `ensure` line's words (ROLE KEY=VALUE…), its own
# or that of a scenario it sources; boss_fight ensures a host for the
# scenarios that are only one. (`task scenarios:check`, trap "role":
# none has nothing.)
ensure_of() {
  local found from
  found=$(sed -nE 's/^[[:space:]]*ensure ((host|join|off)( .*)?)$/\1/p' "$1" | head -1)
  if [ -z "$found" ]; then
    from=$(sed -nE 's/^[[:space:]]*(source|\.) (tools\/scenarios\/[^ ]+).*/\2/p' "$1" | head -1)
    [ -z "$from" ] || [ ! -f "$from" ] || found=$(ensure_of "$from")
  fi
  [ -n "$found" ] || ! grep -q '^boss_fight ' "$1" || found=host
  echo "$found"
}
repair() {
  local want dead locked menu chosen started address why
  want=$(ensure_of "$1")
  # As tools/game.sh ensure writes .started: golden traces add their key
  # (without it a sweep's game left solo by hostworld-leave's trip home was
  # never joined again, and hostworld-crash found its story side off,
  # 2026-12-01).
  [ -z "$want" ] || [ "${TANDEM_GOLDEN:-0}" = 0 ] || want="$want golden=on"
  want=${want// /,}
  # (Since the last load, "playing": dead, locked, in the main menu; the
  # last session chosen; the role the game was started in; the join
  # address.)
  read -r dead locked menu chosen started address < <(remote "cd '$dir'; f=\$(ls -t red4ext/logs/tandem-*.log | head -1); \
    awk '/\\[script\\] playing/ { dead = 0; locked = 0; menu = 0 } /revive: our V dies: death screen/ { dead = 1 } \
      /save: stays locked/ { locked = 1 } /save: unlocked|saving unlocked/ { locked = 0 } \
      /\\[script\\] main menu world: not a game/ { menu = 1 } \
      /session: chosen / { sub(/.*session: chosen /, \"\"); chosen = \$1 } \
      END { printf \"%d %d %d %s \", dead, locked, menu, chosen == \"\" ? \"-\" : chosen }' \"\$f\"; \
    s=\$(sed 's/^[^ ]* //; s/,loadbegone=on$//' red4ext/plugins/tandem/.started 2>/dev/null); a=\$(sed -n 's/^address *= *//p' red4ext/plugins/tandem/tandem.ini); \
    echo \"\${s:--} \${a:--}\"") || return 0
  if [ "$dead" = 1 ] || [ "$locked" = 1 ] || [ "$menu" = 1 ]; then
    why="our V is dead on the death screen"
    [ "$locked" = 1 ] && why="saving stays locked (a story not put back)"
    [ "$menu" = 1 ] && why="the game is in the main menu"
    echo "  harness: $why since the last load: the game is stopped, ensure starts it again"
    $game stop >/dev/null 2>&1 || true
    return 0
  fi
  [ "$chosen" = off ] && [ "$started" = "$want" ] || return 0
  local words lines
  case ${want%%,*} in
  join)
    if [ "$address" = - ]; then
      echo "  harness: co-op is off as a guest and tandem.ini has no address: left as it is"
      return 0
    fi
    words="coop join $address:$port"
    echo "  harness: co-op was left off as a guest (an earlier scenario's coop leave): $words"
    ;;
  host)
    words="coop host"
    echo "  harness: co-op was left off as the host (an earlier scenario's coop leave): $words"
    ;;
  *) return 0 ;;
  esac
  lines=$(remote "cd '$dir'; wc -l <\"\$(ls -t red4ext/logs/tandem-*.log | head -1)\"") || return 0
  $game cmd "$words" >/dev/null 2>&1 || echo "  harness: $words not taken"
  # The new choice's session starts.
  remote "cd '$dir'; f=\$(ls -t red4ext/logs/tandem-*.log | head -1); \
    for i in \$(seq 1 20); do tail -n +$((lines + 1)) \"\$f\" | grep -q 'session: starting as' && exit 0; sleep 0.5; done; exit 1" ||
    echo "  harness: no session started within 10 s"
}

# No foreign player in our session when a scenario starts (its first
# ensure, the game running this build): its own mock
# players and partner are the only others it meets. One left over (a partner
# game that stayed, a mock player of another game on our port: a stale
# "partner-1" in instance a's session failed mock scenarios, 2026-11-29) is
# waited for 10 s (a stopped mock player's leave), then our session is left
# and started again (repair: hosted or joined anew, a harness: line), else
# the scenario fails.
others_now() {
  local from line i
  synced
  from=$(since | grep -cF 'test query: players = ' || true)
  $game cmd test query players >/dev/null || return 1
  for i in $(seq 1 100); do
    line=$(since | grep -F 'test query: players = ' | sed -n "$((from + 1))p" || true)
    if [ -n "$line" ]; then
      line=${line%$'\r'}
      echo "${line#*'test query: players = '}"
      return 0
    fi
    sleep 0.1
  done
  return 1
}
# The save a scenario starts from (its header, "# save:").
# save_ready FILE ours|partner: before its reset, that game has the save in its
# folder and plays it, or will at the start ensure is about to make.
save_place=''
save_of() { sed -nE "s/^# ${2:+partner }save: ([a-z][a-z0-9-]*)( fresh)?$/\1\2/p" "$1" | head -1; }
save_ready() {
  save_place=''
  [ "${TANDEM_USE_SAVES:-0}" = 1 ] || return 0
  local file=$1 who=$2 of=$instance folder=$dir play=$game want fresh='' now loaded log role=''
  if [ "$who" = partner ]; then
    of=$partner folder=$pdir play=pgame
    want=$(save_of "$file" partner)
  else
    want=$(save_of "$file")
  fi
  [ -n "$of" ] && [ "$of" != main ] || return 0
  if [ "${want#* }" = fresh ]; then fresh=1 want=${want% fresh}; fi
  if [ -n "$want" ] && ! tools/saves.sh have "$want"; then
    echo "  harness: save $want is not here (tools/saves.sh list): $who runs from the instance's own, staged as before"
    want='' fresh=''
  fi
  # In place now, loaded ("NAME LOG": of the log the game writes now, else
  # nothing is known of it: its own).
  read -r now loaded log < <(remote "cd '$folder'; r=../run; n=\$(head -1 \$r/save-now 2>/dev/null || true); read -r l f 2>/dev/null <\$r/save-loaded || true; \
    [ \"\${f:-}\" = \"\$(ls -t red4ext/logs/tandem-*.log 2>/dev/null | head -1)\" ] || l=own; echo \"\${n:-own} \${l:-own}\"") || true
  now=${now:-own} loaded=${loaded:-own}
  if [ -n "$want" ] && [ "$who" = ours ]; then
    save_place=$(tools/saves.sh field "$want" place)
    [ "$save_place" != none ] || save_place=''
  fi
  want=${want:-own}
  if [ "$now" != "$want" ]; then
    if [ "$want" = own ]; then
      TANDEM_INSTANCE=$of GAME_DIR=$folder tools/saves.sh back || fail "the own saves of $of were not put back"
    else
      TANDEM_INSTANCE=$of GAME_DIR=$folder tools/saves.sh put "$want" || fail "save $want was not put on $of"
    fi
  fi
  [ "$loaded" != "$want" ] || [ -n "$fresh" ] || return 0
  $play healthy >/dev/null 2>&1 || return 0 # (its start loads it)
  # About to start for another role or other keys: that start loads it.
  if [ "$who" = ours ]; then
    role=$(ensure_of "$file")
    [ "$(remote "sed 's/^[^ ]* //' '$dir/red4ext/plugins/tandem/.started' 2>/dev/null" || true)" = "${role// /,}" ] || return 0
  fi
  if ! $play load-save 2>&1 | sed "s/^/  harness: $who: /"; then
    echo "  harness: $who: save $want was not loaded in the running game: stopped, started with it"
    $play stop >/dev/null 2>&1 || true
  fi
}
# saves_back: both games' own saves in their folders again, a game that still
# plays a library save stopped. A sweep does it once, at its end
# (TANDEM_SAVES_KEEP).
saves_back() {
  [ "${TANDEM_USE_SAVES:-0}" = 1 ] && [ -z "${TANDEM_SAVES_KEEP:-}" ] || return 0
  local status=0
  $game saves-end || status=1
  [ -z "$partner" ] || pgame saves-end || status=1
  return "$status"
}
alone_checked='' scenario_file=''
alone() {
  local others i
  local start=$SECONDS
  # (Asked again at once, 10 s at most: was every 2 s.)
  while :; do
    others=$(others_now) || fail "no answer to 'test query players' within 10 s"
    [ "$others" != none ] || return 0
    ((SECONDS - start < 10)) || break
    sleep 0.25
  done
  echo "  harness: a foreign player in our session ($others): left, started again"
  $game cmd coop leave >/dev/null 2>&1 || true
  sleep 3
  repair "$scenario_file"
  sleep 3
  others=$(others_now) || fail "no answer to 'test query players' within 10 s"
  [ "$others" = none ] || fail "a foreign player in our session before the scenario: $others"
}

# The staging helpers' seconds and failures are the staging's (in_phase).
timed() { # PHASE FUNCTION…: each one wrapped, its body unchanged
  local name=$1 f
  shift
  for f in "$@"; do
    eval "$(declare -f "$f" | sed "1s/^$f /timed_$f /")"
    eval "$f() { in_phase $name timed_$f \"\$@\"; }"
  done
}
timed start ensure
timed join partner_join
# Our V at the save's own place, once: after the scenario's first ensure.
eval "$(declare -f ensure | sed '1s/^ensure /ensure_game /')"
ensure() {
  ensure_game "$@"
  local place=$save_place
  save_place=''
  [ -z "$place" ] || at "$place"
}
timed staging at pat moved find_spot find_glass at_device take_car pwalk pwalk_aside pfree stands partner_crowd

# spent NAME VERDICT: the run's phases to ~/.cache/tandem/run-times.tsv (when,
# scenario, game, verdict, seconds of before reset start join staging test
# end), its test's seconds to the list's.
tested_ms=0
spent() {
  local -a ms=()
  [ -s "$cache/phases" ] || return 0
  read -r -a ms <"$cache/phases" || true
  tested_ms=$((tested_ms + ${ms[5]:-0}))
  mkdir -p "$HOME/.cache/tandem"
  awk -v when="$(date '+%F %T')" -v name="$1" -v on="$instance" -v verdict="$2" \
    '{ printf "%s\t%s\t%s\t%s", when, name, on, verdict; for (i = 1; i <= NF; i++) printf "\t%.1f", $i / 1000; print "" }' \
    "$cache/phases" >>"$HOME/.cache/tandem/run-times.tsv"
}

# gave_up STATUS COMMAND: a command of a scenario failed that no `if`, `||` or
# `fail` looked at. One that does not exist, or a judge of its own (python3, a
# tool), ends the scenario: its status was the check. Any other is said and
# passed over: a search that finds nothing, a test at the end of a function
# (set -e would end some hundred scenarios on one of those). Not in a $(...),
# whose caller judges.
declare -A gave_up_at=()
gave_up() {
  local at="${BASH_SOURCE[1]##*/} line ${BASH_LINENO[0]}" what=${2%%$'\n'*}
  [ "$BASH_SUBSHELL" = "${run_depth:-1}" ] || return 0
  case $1:$what in
  12[67]:* | *:python3\ * | *:tools/*) fail "a command failed ($1) at $at: $what" ;;
  esac
  [ -z "${gave_up_at[$at]:-}" ] || return 0
  gave_up_at[$at]=1
  echo "  (went on past a status of $1 at $at: ${what:0:120})"
}
run() {
  local name=$1 file=${TANDEM_SCENARIO_DIR:-tools/scenarios}/$1.sh
  [ -f "$file" ] || {
    echo "no scenario $name" >&2
    return 2
  }
  out=.cache/scenarios/$name-$(date +%H%M%S)$suffix
  mkdir -p "$out" # there before the scenario's first line (gone again when nothing is put in it)
  echo "== $name: $(sed -n 's/^# //p;q' "$file")"
  # A test of the main menu, or of a save loaded from it, sees the title
  # screen and the loading screen's prompt as a player does: without Load
  # Begone, even in a run that has it (tools/instance.sh).
  local -x INSTANCE_LOADBEGONE=${INSTANCE_LOADBEGONE:-}
  ! grep -qE '^ *(menu_up|loaded|new_game)( |$)' "$file" || INSTANCE_LOADBEGONE=''
  local start=$SECONDS said
  golden_tmp=$cache/golden/$name
  if [ "${TANDEM_GOLDEN:-0}" != 0 ]; then
    rm -rf "$golden_tmp" && mkdir -p "$golden_tmp"
    $game golden-list >"$golden_tmp/.before" 2>/dev/null || true
  fi
  local runs_from=''
  if runs_on; then
    rm -rf "$golden_tmp" && mkdir -p "$golden_tmp"
    runs_from=$(remote 'date +%s%3N' 2>/dev/null) || runs_from=''
    [ ! -s "$cache/run-record.log" ] || echo "  (last $(tail -1 "$cache/run-record.log"))"
  fi
  # The first failed step ends the scenario: fail exits this subshell, and
  # gave_up looks at any other failing command. Not run as an if condition or on
  # the left of ||: bash runs no ERR trap there, in the whole subshell.
  local status
  rm -f "$cache/phases"
  set +e
  (
    set -E
    trap 'gave_up $? "$BASH_COMMAND"' ERR
    trap 'phase_report; early_stop; mirrors_stop; relay_stop' EXIT
    scenario_file=$file phase_ms=() phase_depth=0 phase_test=''
    phase before
    # The last scenario's player leaves, its session ends in the game, what
    # it left is repaired, and the game comes to its test state.
    local had_peer='' foreign
    peers_running && had_peer=1
    pkill -x tandem-peer 2>/dev/null || true
    # One of another harness would be a second player in this one's session.
    if foreign=$(foreign_peer); then
      echo "  FAIL: a mock player of another harness runs for $instance: pid $foreign: not stopped from here"
      exit 4
    fi
    if $game healthy >/dev/null 2>&1; then
      if [ -n "$had_peer" ]; then teardown | sed 's/^/  /'; fi
      repair "$file"
    fi
    # (After the last session's end: in the host's world a guest writes
    # its record every 5 s.)
    fresh_vrecord "$file"
    save_ready "$file" ours
    if [ -n "$partner" ] && grep -q '^# needs two games' "$file"; then save_ready "$file" partner; fi
    partner_early "$file"
    phase reset
    probe_file='' probe_line=0
    if $game healthy >/dev/null 2>&1; then
      mark
      probe_file=$mark_file probe_line=$mark_line
      reset
      # Golden traces: this scenario's engine-boundary segment from here.
      [ "${TANDEM_GOLDEN:-0}" = 0 ] || $game cmd golden cut >/dev/null 2>&1 || true
    fi
    referee_from=$(wc -l <"$peer_log" 2>/dev/null || echo 0)
    scenario_file=$file
    degraded_expected=() degraded_allowed=('look not received' 'stand-in look' 'rider upright')
    story_lost=''
    phase test
    # shellcheck source=/dev/null
    source "$file"
    phase end
    # What the mock player heard broke no protocol or authority rule.
    reject_peer 'referee: \[' "$referee_from"
    on_game_thread
    # And the game ran on no lesser path the scenario did not declare.
    no_silent_fallback
    partner_checks
    # (Before the leave: it moves the partner's mark.)
    judge_pass
    # The session ends here: the guest's story back as it was.
    leave_checks
    misses_end
    if says_happened "$file" && [ -z "$(happened_said)" ]; then
      no_verdict=1
      fail 'no verdict: the scenario ended without its count of what happened'
    fi
  )
  status=$?
  set -e
  rmdir "$out" 2>/dev/null || true
  # A scenario that spends its game ("# spends the game": what it changed
  # no test reset puts back, an applied co-op record's gains on V that the
  # session record of a later run reads as another V's): the next ensure
  # restarts the game (its build stamp forgotten).
  if grep -q '^# spends the game' "$file"; then
    remote "rm -f '$dir/red4ext/plugins/tandem/.started'" || true
    echo "  the game is spent: the next scenario restarts it"
  fi
  # The partner leaves our session: the next scenario's mock player is the
  # only other player.
  if [ -n "$partner" ] && grep -q '^# needs two games' "$file"; then
    pgame cmd coop leave >/dev/null 2>&1 || true
  fi
  if [ "$status" = 0 ]; then
    if [ "${TANDEM_GOLDEN:-0}" != 0 ]; then
      $game fetch-golden "$golden_tmp" "$golden_tmp/.before" | sed 's/^/  /' || true
      python3 tools/golden.py keep "$name" "$golden_tmp" | sed 's/^/  /' || true
    fi
    said=$(happened_said)
    echo "  PASS ($((SECONDS - start)) s): ${said:-its subject is not counted (happened N WHAT)}"
    spent "$name" PASS
    [ -z "$runs_from" ] || runs_keep "$name" pass "$runs_from" || true
    return 0
  fi
  if [ "$status" = 4 ]; then
    echo "  STAGING FAILED ($((SECONDS - start)) s)"
    spent "$name" STAGING
    [ -z "$runs_from" ] || runs_keep "$name" fail "$runs_from" || true
    return 4
  fi
  echo "  FAILED ($((SECONDS - start)) s)$([ "$(missed)" = 0 ] || echo ", $(missed) check(s) did not hold: $out/misses.txt")"
  spent "$name" FAIL
  [ -z "$runs_from" ] || runs_keep "$name" fail "$runs_from" || true
  [ "$status" = 3 ] && return 3
  return 1
}

case ${1:-list} in
list)
  for f in tools/scenarios/*.sh; do printf '%-16s %s\n' "$(basename "$f" .sh)" "$(sed -n 's/^# //p;q' "$f")"; done
  ;;
*)
  names=("$@")
  if [ "$1" = all ]; then
    # In tools/sweep.sh's order: grouped by ensure line (one restart per
    # role and tandem.ini keys), "# runs last" ones at the end; the pilot's
    # only with PILOT=1. By-hand ones too (tools/sweep.sh leaves them out).
    mapfile -t names < <(tools/sweep.sh --list --by-hand | awk '{ print $1 }')
  fi
  passed=0 total=0 failures=()
  for name in "${names[@]}"; do
    total=$((total + 1))
    status=0
    # (On the left of || a misspelt helper or a failed check was passed over
    # in all of it, set -e or not, until 2026-12-26.)
    set +e
    run "$name"
    status=$?
    set -e
    if [ "$status" = 0 ]; then passed=$((passed + 1)); else failures+=("$name"); fi
    [ "$status" = 3 ] && break
  done
  pkill -x tandem-peer 2>/dev/null || true
  saves_back || echo "harness: the instances' own saves are not all back (tools/saves.sh back)" >&2
  echo "== $passed/$total passed${failures:+, failed: ${failures[*]}}"
  [ "$tested_ms" = 0 ] || awk -v t="$tested_ms" -v s="$SECONDS" 'BEGIN { if (s < 1) s = 1; printf "== tested: %d s of %d s (%d %%)\n", t / 1000, s, t / 10 / s }'
  [ "$passed" = "$total" ]
  ;;
esac
