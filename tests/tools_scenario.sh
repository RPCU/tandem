#!/usr/bin/env bash
# tools/scenario.sh's own steps on two folders that answer as games do (no
# game, no network): where the seconds of a run go, a staging failure told
# from a test's, a teleport that does not hold made again, the partner
# readied while our game resets. What scenarios find is not tested here.
set -euo pipefail
cd "$(dirname "$0")/.."
box=$(mktemp -d)
games=()
trap 'kill "${games[@]}" 2>/dev/null || true; [ -n "${KEEP:-}" ] || rm -rf "$box"' EXIT
mkdir -p "$box/bin" "$box/home" "$box/tree/build/windows/plugin" "$box/scenarios"
cp -r tools scripts tweaks dist "$box/tree/"
echo dll >"$box/tree/build/windows/plugin/tandem.dll"
cat >"$box/bin/ssh" <<'SSH'
#!/usr/bin/env bash
exec bash -c "${!#}"
SSH
printf '#!/usr/bin/env bash\necho "scp: none here" >&2\nexit 1\n' >"$box/bin/scp"
chmod +x "$box/bin/"*
export HOME=$box/home PATH=$box/bin:$PATH TANDEM_SSH_MUX=0 TANDEM_INSTANCES=$box
export TANDEM_INSTANCE=a TANDEM_PARTNER=c TANDEM_SCENARIO_DIR=$box/scenarios
unset GAME_DIR TANDEM_GOLDEN GAME_HOST
stamp=$(cd "$box/tree" && cat build/windows/plugin/tandem.dll scripts/tandem/*.reds tweaks/tandem/*.tweak dist/exceptions.txt | sha256sum | cut -c1-16)

game() { # NAME: a game's side: its commands taken, their lines said
  local me=$1 dir=$box/$1/game log cmd text at='-900.00 1800.00 36.00 0' falls players=none x y z
  log=$dir/red4ext/logs/tandem-2026-01-01-00-00-00.log cmd=$dir/red4ext/plugins/tandem/tandem.cmd
  line() { echo "[$(date '+%F %T.%3N')] [info    ] [   320] [tandem] $*" >>"$log"; }
  line "[script] playing"
  while [ -d "$box" ]; do
    [ -e "$cmd" ] || {
      sleep 0.03
      continue
    }
    text=$(<"$cmd")
    rm -f "$cmd"
    # (Frozen: the plugin's thread takes the file, the game never the command.)
    while [ -e "$box/$me.frozen" ]; do sleep 0.05; done
    line "command: $text"
    case $text in
    'test reset') sleep 1 && line '[script] test reset: ready (on foot, at the test field)' ;;
    'test choice') line '[script] test choice: 0 hub(s) up, no call' ;;
    'test query world') line '[script] test query: world = running' ;;
    'test query world sim') line "[script] test query: world sim = $(date +%s.%N | cut -c6-13)" ;;
    'test query players') line "[script] test query: players = $players" ;;
    'test query position') line "[script] test query: position = $at" ;;
    'test say '*) line "${text#test say }" ;;
    # (As the game's logger at 10 MB. "playing" again: a second rotation here
    # takes the .1.log that said it, a game's goes on to a .2.log.)
    'test rotate') mv "$log" "${log%.log}.1.log" && line rotated && line '[script] playing' ;;
    'test query car player 1') line "[script] test query: car player 1 = $(cat "$box/$me.car" 2>/dev/null || echo '10.00 20.00 30.00')" ;;
    degraded) line 'degraded: registry: 0 states, 0 fallbacks' && line 'degraded: registry end' ;;
    teleport*)
      read -r x y z _ <<<"${text#teleport }"
      [ "$text" != 'teleport home' ] || x=-915.0 y=1879.5 z=36.19
      line "[script] teleport: ($x, $y, $z) yaw 0"
      falls=$(cat "$box/$me.falls" 2>/dev/null || echo 0)
      if [ "$falls" -gt 0 ] && [ "$text" != 'teleport home' ]; then
        echo $((falls - 1)) >"$box/$me.falls"
        at="510.00 20.00 3.00 0"
        [ ! -e "$box/$me.under" ] || at="$x $y $(awk -v z="$z" 'BEGIN { print z - 16.8 }') 0"
        [ ! -e "$box/$me.lost" ] || line 'degraded: fallback landing lost: no ground under our V after 8.0 s'
      else
        at="$x $y $z 0"
      fi
      line "[script] teleport: settled at ${at% *} after 1.0 s"
      ;;
    'coop join'*)
      players=1
      line '[script] in the session as player 2'
      line '[script] arrival: beside player 1 already'
      echo "[$(date '+%F %T.%3N')] [info    ] [   320] [tandem] joined (player 2, Rook)" >>"$box/a/game/red4ext/logs/tandem-2026-01-01-00-00-00.log"
      ;;
    'coop leave')
      players=none
      line '[script] story: off'
      ;;
    esac
  done
}
exe() { # NAME: a game's process, by its name and its mark
  (
    export TANDEM_INSTANCE_ID=$box/$1
    exec -a 'Z:\game\Cyberpunk2077.exe' bash -c 'while sleep 2; do :; done'
  ) &
  games+=($!)
}
for me in a c; do
  plugin=$box/$me/game/red4ext/plugins/tandem
  mkdir -p "$plugin" "$box/$me/game/red4ext/logs"
  : >"$box/$me/.tandem-instance"
  mkdir -p "$box/tree/.cache/instances/$me"
  : >"$box/tree/.cache/instances/$me/peer.log"
  # The process the tools look for, with the instance's mark.
  exe "$me"
  game "$me" &
  games+=($!)
done
port_a=$("$box/tree/tools/instance.sh" port a) port_c=$("$box/tree/tools/instance.sh" port c)
printf 'role = host\nport = %s\n' "$port_a" >"$box/a/game/red4ext/plugins/tandem/tandem.ini"
printf 'role = off\nport = %s\n' "$port_c" >"$box/c/game/red4ext/plugins/tandem/tandem.ini"
echo "$stamp host" >"$box/a/game/red4ext/plugins/tandem/.started"
echo "$stamp off" >"$box/c/game/red4ext/plugins/tandem/.started"

sc() { printf '# %s\n#\n%s\n' "$1" "${3:-# (one game)}" >"$box/scenarios/$1.sh" && cat >>"$box/scenarios/$1.sh" && : "$2"; }
sc passes - <<'S'
ensure host
at "10 20 30"
staged
stands ours "10 20 30 0"
pause 1.5
S
sc falls-once - <<'S'
ensure host
at "10 20 30"
S
sc falls-same - <<'S'
ensure host
at "10 20 30"
S
sc under-the-map - <<'S'
ensure host
at "10 20 9"
S
sc lower-ground - <<'S'
ensure host
at "10 20 9" lower
S
sc test-fails - <<'S'
ensure host
at "10 20 30"
staged
expect 'a line that never comes' 1
S
sc before-staged - <<'S'
ensure host
expect 'a line that never comes' 1
staged
S
sc not-there - <<'S'
ensure host
at "10 20 30"
cmd teleport 50 20 30
sleep 0.5
stands ours "10 20 30"
S
sc pair - '# needs two games' <<'S'
ensure host
partner_join
staged
pause 1
S
# The log rotates in mid-run: old lines answer nothing after a new mark, new
# ones are found, an earlier mark still holds; the same once the stream is
# gone and each read goes to the game machine.
sc rotated - <<'S'
ensure host
mark
old_file=$mark_file old_line=$mark_line
cmd test say an old word
expect 'an old word' 5
cmd test rotate
mark
not_old() { ! await 'an old word' 1 >/dev/null || fail 'an old line answered'; }
not_old
cmd test say a new word
expect 'a new word' 5
expect_from "$old_file" "$old_line" 'an old word' 5
kill "${mirror_pid[$dir/$mark_file]}"
sleep 0.3
not_old
expect 'a new word' 2
expect_from "$old_file" "$old_line" 'an old word' 5
mark
! await 'a new word' 1 >/dev/null || fail 'a line before the mark answered'
cmd test say a last word
expect 'a last word' 5
expect_from "$old_file" "$old_line" 'a new word' 5
S
sc rotated-reject - <<'S'
ensure host
cmd test rotate
mark
cmd test say a bad word
kill "${mirror_pid[$dir/$mark_file]}"
sleep 0.3
reject 'a bad word'
S
# The car's place asked of both games at once (car_apart), with the log
# mirrors mark and pmark start running: within the limit, then 45 m apart.
sc pair-car - '# needs two games' <<'S'
ensure host
partner_join
staged
mark
pmark
car_apart near 10 1
S
# The game gone after the last line a scenario waits for: no pass, unless the
# scenario stops it itself.
sc dies-at-the-end - <<'S'
ensure host
staged
remote "$pids_fn"'kill $(game_pids -f "[C]yberpunk2077.exe")'
S
sc stops-it - <<'S'
ensure host
staged
# (As $game stop does.)
remote "$pids_fn"'kill $(game_pids -f "[C]yberpunk2077.exe")'
[ -n "$dir" ] || $game stop
S
# A game whose thread stands still takes no command, though the file goes.
sc frozen - <<S
ensure host
cmd test say watchdog: game thread silent
touch "$box/a.frozen"
\$game healthy && fail 'a frozen game was called healthy'
rm "$box/a.frozen"
sleep 0.5
cmd test say watchdog: game thread back
\$game healthy
S
# Frozen after its last line: an older registry in the log answers nothing.
sc freezes-at-the-end - <<S
ensure host
cmd degraded
expect 'degraded: registry end' 5
touch "$box/a.frozen"
S
# Which pick on the main menu did something (cmd's way back from the title
# screen sends the others again).
sc picks - <<'S'
ensure host
page='[x] [tandem] [script] coop: main menu page' pick='[x] [tandem] command: coop pick continue' closed='[x] [tandem] [script] coop: main menu closed (page save)'
did() { printf '%s\n' "$@" | picked 'coop pick continue'; }
did "$page save: [Continue]" "$pick" "$closed" || fail 'a save loading was no pick'
did "$page join: [Nova]" "$pick" "$page save: [Continue]" || fail 'another page was no pick'
! did "$page save: [Back]" "$pick" "$page save: [Continue] [Back]" || fail 'the same page built again was a pick'
! did "$closed" "$page save: [Continue]" "$pick" || fail 'a menu closed before it was a pick'
! did "$page save: [Continue]" "$closed" || fail 'no pick at all was one'
# The page it was taken on known from the closing line alone, or not at all.
! did "$closed" "$pick" "$page save: [Continue]" || fail 'the page the menu came back on was a pick'
did "$closed" "$pick" "$page join: [Nova]" || fail 'another page than the one it closed with was no pick'
! did "$pick" "$page save: [Continue]" || fail 'a page nothing is known of was a pick'
did "$pick" "$page save: [Continue]" "$page join: [Nova]" || fail 'the second page after it was no pick'
S
check() { # NAME WANT-REGEX... : the run's output has each
  local name=$1 want got
  shift
  got=$(cd "$box/tree" && timeout 120 tools/scenario.sh "$name" 2>&1) || true
  for want in "$@"; do
    grep -qE -- "$want" <<<"$got" || {
      echo "tools_scenario: $name: no '$want' in:"
      echo "$got"
      exit 1
    }
  done
  echo "ok: $name"
}
check passes '^  PASS \(' '^  game: running this build as host' '^  time: before [0-9]+, reset [1-9][0-9]*, start [0-9]+, join 0, staging [0-9]+, test [1-4], end [0-9]+ s' '^== tested: [1-3] s of [0-9]+ s'
echo 1 >"$box/a.falls"
check falls-once 'ours V not at 10 20 30, settled at 510.00' '^  at 10 20 30' '^  PASS \('
echo 9 >"$box/a.falls"
check falls-same 'FAIL: our V did not come to 10 20 30 .*did not hold' '^  STAGING FAILED \('
echo 9 >"$box/a.falls" && touch "$box/a.under"
check under-the-map 'FAIL: .*settled at 10 20 -7.8.* \(16.8 m under the 9 asked\)' '^  STAGING FAILED \('
check lower-ground '^  at 10 20 9' '^  PASS \('
rm "$box/a.under"
echo 0 >"$box/a.falls"
# The landing guard gave up on the way: the mod's failure, never made again.
echo 1 >"$box/a.falls" && touch "$box/a.lost"
check falls-once "FAIL: ours V fell on its way .*landing lost" '^  FAILED \('
rm "$box/a.lost"
echo 0 >"$box/a.falls"
check test-fails '^  FAILED \('
check before-staged '^  STAGING FAILED \('
check not-there 'FAIL: staging: ours V does not stand at 10 20 30: 40.0 m off' '^  STAGING FAILED \('
check rotated 'ok: a last word' '^  PASS \('
check rotated-reject 'FAIL: unexpected: .*a bad word' '^  FAILED \('
check frozen '^  PASS \('
check picks '^  PASS \('
check freezes-at-the-end "did not take 'degraded'" 'FAIL: degraded: the registry could not be read' '^  FAILED \('
rm "$box/a.frozen"
check pair 'partner \(while ours reset\): .*test reset: ready' '^  PASS \('
# The partner not readied (it takes nothing early): all of it again, as before.
TANDEM_PARTNER_EARLY=0 check pair '^  partner: .*test reset: ready' '^  PASS \('
check pair-car 'car_apart near: player 1.s car here 10.00 20.00 30.00, on the partner.s game 10.00 20.00 30.00: 0.0 m apart' '^  PASS \('
echo '55.00 20.00 30.00' >"$box/c.car"
check pair-car 'FAIL: car_apart near: player 1.s car stands 45.0 m apart on the two games \(limit 10 m\)' '^  FAILED \('
rm "$box/c.car"
[ "$(cut -f4 "$HOME/.cache/tandem/run-times.tsv" | sort | uniq -c | awk '{ print $2 $1 }' | tr '\n' ' ')" = 'FAIL5 PASS9 STAGING4 ' ] || {
  echo "tools_scenario: run-times.tsv:"
  cat "$HOME/.cache/tandem/run-times.tsv"
  exit 1
}
# A sweep: a staging that failed is tried once more, and both tries stay in
# the results (two falls at one place fail the first run, none the second).
cp "$box/scenarios/falls-same.sh" "$box/tree/tools/scenarios/zz-falls.sh"
(cd "$box/tree" && git init -q . && git add -A && git -c user.name=t -c user.email=t@example.com -c core.hooksPath=/dev/null commit -qm t) >/dev/null
echo 2 >"$box/a.falls"
got=$(cd "$box/tree" && TANDEM_PARTNER='' TANDEM_SCENARIO_DIR=tools/scenarios TANDEM_PASSES=$box/passes timeout 300 tools/sweep.sh --out "$box/sweep" zz-falls 2>&1) || true
for want in 'zz-falls +staging failed, once more: our V did not come' 'zz-falls +PASS' '^== 1 staged again:' '^  zz-falls, then PASS: our V did not come'; do
  grep -qE -- "$want" <<<"$got" || {
    echo "tools_scenario: the sweep: no '$want' in:"
    echo "$got"
    cat "$box"/sweep/*.log
    exit 1
  }
done
[ -s "$box/sweep/zz-falls.staging.log" ] || {
  echo "tools_scenario: the sweep kept no output of the first try"
  exit 1
}
! grep -q zz-falls "$box/passes" 2>/dev/null || {
  echo "tools_scenario: a pass after a staging made again was noted: later sweeps would skip it"
  exit 1
}
echo "ok: a sweep's second try"
# The mock player is of the deployed DLL's build: refused before it starts
# when its core is not the DLL's, whatever the names say of scripts and docs.
sc meets-mock - <<'S'
ensure host
peer join 192.0.2.1:27450 --mode idle
S
sc meets-old-mock - <<'S'
# mock of another build
ensure host
peer join 192.0.2.1:27450 --mode idle
S
commit() { # FILE: a commit that changes it; its name
  (cd "$box/tree" && mkdir -p "$(dirname "$1")" && echo "$RANDOM" >>"$1" && git add -A &&
    git -c user.name=t -c user.email=t@example.com -c core.hooksPath=/dev/null commit -qm "$1" && git rev-parse --short=7 HEAD)
}
mock() { # SHA: a mock player of that build
  mkdir -p "$box/tree/build/linux/peer"
  printf '#!/usr/bin/env bash\n# 0.4.0+%s\n' "$1" >"$box/tree/build/linux/peer/tandem-peer"
  chmod +x "$box/tree/build/linux/peer/tandem-peer"
  rm -f "$box/tree/.cache/instances/a/mock-build"
}
deployed() { # SHA: said in an older log than the game's own (one moved on at 10 MB)
  local log=$box/a/game/red4ext/logs/tandem-2026-01-01-00-00-00.0.log
  echo "[2026-01-01 00:00:00.000] [info    ] [     1] [tandem] tandem 0.4.0+$1 loaded (protocol 1)" >"$log"
  touch -d '2026-01-01' "$log"
}
core_old=$(commit core/a.cpp) core_new=$(commit core/a.cpp) docs=$(commit docs/ARCHITECTURE.md) peer=$(commit peer/a.cpp)
deployed "$core_new"
mock "$core_old"
check meets-mock "FAIL: the mock player is tandem 0.4.0\\+$core_old, the deployed DLL 0.4.0\\+$core_new: core or vendor differs" '^  STAGING FAILED \('
check meets-old-mock 'mock player: join' '^  PASS \('
mock "$core_new"
check meets-mock 'mock player: join' '^  PASS \('
mock "$docs"
check meets-mock "mock player 0.4.0\\+$docs, DLL 0.4.0\\+$core_new: the same core" '^  PASS \('
mock "$peer"
check meets-mock "mock player 0.4.0\\+$peer, DLL 0.4.0\\+$core_new: the same core" '^  PASS \('
deployed "$peer"
mock "$docs"
check meets-mock "peer differs and the mock's is not the later one" '^  STAGING FAILED \('
mock 0123456
check meets-mock 'a commit not known here' '^  STAGING FAILED \('
# (Last: each ends our game's process.)
check dies-at-the-end "FAIL: the game no longer plays at the scenario's end" '^  FAILED \('
exe a
check stops-it 'the game is not playing: its registry' '^  PASS \('
echo "tools_scenario: all passed"
