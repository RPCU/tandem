#!/usr/bin/env bash
# tools/scenario.sh's own steps on two folders that answer as games do (no
# game, no network): where the seconds of a run go, a staging failure told
# from a test's, a teleport that does not hold made again, the partner
# readied while our game resets. What scenarios find is not tested here.
#
# In CI only (the job "harness (stand-in games)"): it starts, stops and kills
# processes by the harness's own ways. Beside real games it ended instance
# a's mock player, and a's own harness, which can look into its box, stopped
# one of its (both 2026-12-24). TANDEM_HARNESS_TEST_BESIDE_GAMES=1 runs it
# elsewhere; refused, it ends with 78, before anything is started. There and
# here it runs in a process namespace of its own, under names no real
# instance can have (tools/instance.sh create).
set -euo pipefail
if [ "${GITHUB_ACTIONS:-}" != true ] && [ "${TANDEM_HARNESS_TEST_BESIDE_GAMES:-}" != 1 ]; then
  cat >&2 <<'NO'
tools_scenario: not run: this test runs in CI only.
Its stand-in games can meet the harness of a real one beside them: on 2026-12-24
it ended the mock player of instance a in the middle of a proof.
To have it run: push the branch, and read the job "harness (stand-in games)".
TANDEM_HARNESS_TEST_BESIDE_GAMES=1 runs it here all the same: for a machine none
of our games is played from, with the leave of whoever coordinates them.
NO
  exit 78
fi
if [ -z "${TANDEM_BOXED:-}" ]; then
  alone=(unshare --user --map-current-user --pid --fork --kill-child --mount-proc)
  if "${alone[@]}" true 2>/dev/null; then
    exec "${alone[@]}" env TANDEM_BOXED=1 bash "$0" "$@"
  fi
  [ "${GITHUB_ACTIONS:-}" = true ] || {
    echo "tools_scenario: no process namespace here (unshare --user --pid): not run, it could stop another game's processes" >&2
    exit 78
  }
fi
cd "$(dirname "$0")/.."
ours=fake-a theirs=fake-c
for name in "$ours" "$theirs"; do
  [[ $name == fake-* ]] || { echo "tools_scenario: $name could be a real instance" && exit 1; }
done
unset XDG_CACHE_HOME
box=$(mktemp -d)
games=() foreign=()
trap 'kill "${games[@]}" "${foreign[@]}" 2>/dev/null || true; [ -n "${KEEP:-}" ] || rm -rf "$box"' EXIT
mkdir -p "$box/bin" "$box/home" "$box/tree/build/windows/plugin" "$box/scenarios"
cp -r tools scripts tweaks dist "$box/tree/"
echo dll >"$box/tree/build/windows/plugin/tandem.dll"
cat >"$box/bin/ssh" <<'SSH'
#!/usr/bin/env bash
exec bash -c "${!#}"
SSH
printf '#!/usr/bin/env bash\necho "scp: none here" >&2\nexit 1\n' >"$box/bin/scp"
# (Nothing here is ever deployed: a run that wants to took a game for another
# build, a mistake of this test.)
printf '#!/usr/bin/env bash\necho "task $*: a stand-in game was to be deployed to" >&2\nexit 1\n' >"$box/bin/task"
chmod +x "$box/bin/"*
export HOME=$box/home PATH=$box/bin:$PATH TANDEM_SSH_MUX=0 TANDEM_INSTANCES=$box
export TANDEM_INSTANCE=$ours TANDEM_PARTNER=$theirs TANDEM_SCENARIO_DIR=$box/scenarios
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
      echo "[$(date '+%F %T.%3N')] [info    ] [   320] [tandem] joined (player 2, Rook)" >>"$box/$ours/game/red4ext/logs/tandem-2026-01-01-00-00-00.log"
      ;;
    # The save in place, loaded in the running game (tools/game.sh load-save):
    # how many the menu finds; Continue loads one.
    'exit menu anyway')
      line "[script] campaign: reading the metadata of $(find "$box/$me/compatdata" -name sav.dat | wc -l) save(s)"
      line '[script] coop: main menu closed'
      ;;
    'coop continue')
      line '[script] system attached'
      line 'session: starting as host on UDP 1'
      line '[script] playing'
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
for me in "$ours" "$theirs"; do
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
# Each game's own saves, and a library of two (tools/saves.sh).
own_saves=()
for me in "$ours" "$theirs"; do
  own_saves+=("$box/$me/compatdata/pfx/drive_c/users/steamuser/Saved Games/CD Projekt Red/Cyberpunk 2077")
  mkdir -p "${own_saves[-1]}/AutoSave-0" "${own_saves[-1]}/AutoSave-1"
  echo "own of $me" | tee "${own_saves[-1]}/AutoSave-0/sav.dat" >"${own_saves[-1]}/AutoSave-1/sav.dat"
done
export TANDEM_SAVES=$box/library TANDEM_SAVE_MANIFESTS=$box/manifests
mkdir -p "$box/manifests" "$box/library/spot/QuickSave-0" "$box/library/rich/QuickSave-0"
for name in spot rich; do
  echo "$name" >"$box/library/$name/QuickSave-0/sav.dat"
  printf 'place = %s\nsha256 = %s\n' "$([ "$name" = spot ] && echo '70 80 9' || echo none)" \
    "$(sha256sum "$box/library/$name/QuickSave-0/sav.dat" | cut -d' ' -f1)" >"$box/manifests/$name.save"
done
port_a=$("$box/tree/tools/instance.sh" port "$ours") port_c=$("$box/tree/tools/instance.sh" port "$theirs")
# (Two names with one port: the partner's is 100 above, as scenario.sh has it.)
[ "$port_c" != "$port_a" ] || port_c=$((port_a + 100))
printf 'role = host\nport = %s\n' "$port_a" >"$box/$ours/game/red4ext/plugins/tandem/tandem.ini"
printf 'role = off\nport = %s\n' "$port_c" >"$box/$theirs/game/red4ext/plugins/tandem/tandem.ini"
echo "$stamp host" >"$box/$ours/game/red4ext/plugins/tandem/.started"
echo "$stamp off" >"$box/$theirs/game/red4ext/plugins/tandem/.started"

sc() { printf '# %s\n#\n%s\n' "$1" "${3:-# (one game)}" >"$box/scenarios/$1.sh" && cat >>"$box/scenarios/$1.sh" && : "$2"; }
sc passes - <<'S'
ensure host
at "10 20 30"
staged
stands ours "10 20 30 0"
pause 1.5
S
# From a save of the library: loaded in the running game, V at its place; one
# that is not here; the partner's own.
sc save-loads - '# save: spot' <<'S'
ensure host
stands ours "70 80 9 0"
staged
S
sc save-absent - '# save: nowhere' <<'S'
ensure host
staged
S
sc save-of-partner - '# needs two games
# partner save: rich' <<'S'
ensure host
partner_join
staged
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
staged # (what comes before is no verdict)
S
# Checks that do not hold, in a run that goes on (TANDEM_GO_ON=1): the rest
# runs, and it fails at its end with all of them.
sc misses - <<'S'
ensure host
expect 'a first line that never comes' 1
expect_value 1 = 2
cmd test say a last word
expect 'a last word' 5
S
sc misses-one - <<'S'
ensure host
soft expect 'a line that never comes' 1
cmd test say a last word
expect 'a last word' 5
S
sc misses-hard - <<'S'
ensure host
expect 'a first line that never comes' 1
expect 'joined \(player [0-9]+' 1
note 'gone on'
S
# What a scenario is about, counted: none is no verdict, and so is a count
# that was never reached.
sc counts - <<'S'
ensure host
happened 4 'nodes that differed'
happened 17 'shots fired at it'
S
sc counts-none - <<'S'
ensure host
staged
happened 0 'nodes that differed'
S
sc counts-after-miss - <<'S'
ensure host
staged
expect 'a line that never comes' 1
happened 0 'nodes that differed'
S
sc counts-not - <<'S'
ensure host
if false; then
  happened 4 'nodes that differed'
fi
S
sc sources-it - <<'S'
source tools/scenarios/zz-before.sh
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
touch "$box/$ours.frozen"
\$game healthy && fail 'a frozen game was called healthy'
rm "$box/$ours.frozen"
sleep 0.5
cmd test say watchdog: game thread back
\$game healthy
S
# Frozen after its last line: an older registry in the log answers nothing.
sc freezes-at-the-end - <<S
ensure host
cmd degraded
expect 'degraded: registry end' 5
touch "$box/$ours.frozen"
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
sc meets-mock - <<'S'
# mock of another build
ensure host
peer join 192.0.2.1:27450 --mode idle
pgrep -x tandem-peer >/dev/null || fail 'no mock player runs'
S
sc hangs - <<S
ensure host
touch "$box/$ours.frozen"
cmd god on
S
sc dies - <<S
ensure host
d='$box/$ours/compatdata/pfx/drive_c/users/steamuser/AppData/Local/REDEngine/ReportQueue/Cyberpunk2077-20260101-000102-1-2'
mkdir -p "\$d/attch"
echo dump >"\$d/Cyberpunk2077.dmp"
echo save >"\$d/attch/sav.dat"
echo 'Expression: EXCEPTION_TEST' >"\$d/stacktrace.txt"
for p in \$(pgrep -f 'Cyberpunk2077.exe'); do
  tr '\\0' '\\n' <"/proc/\$p/environ" 2>/dev/null | grep -qx 'TANDEM_INSTANCE_ID=$box/$ours' && kill -9 "\$p"
done
cmd god on
S
got=''
check() { # NAME WANT-REGEX... : the run's output has each
  local name=$1 want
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
check passes '^  PASS \([0-9]+ s\): its subject is not counted' '^  game: running this build as host' '^  time: before [0-9]+, reset [1-9][0-9]*, start [0-9]+, join 0, staging [0-9]+, test [1-4], end [0-9]+ s' '^== tested: [1-3] s of [0-9]+ s'
own_state() { (cd "$box" && find "${own_saves[@]}" -type f -exec sha256sum {} + | sort -k2); }
own_before=$(own_state)
# (Off: the header is not read.)
check save-of-partner '^  PASS \('
! grep -q 'harness: .*save' <<<"$got" || { echo "tools_scenario: a save was used without TANDEM_USE_SAVES" && exit 1; }
[ ! -e "$box/$theirs/run/save-loaded" ] && [ ! -e "$box/$theirs/run/saves-kept" ] || { echo "tools_scenario: something of the saves was written without TANDEM_USE_SAVES" && exit 1; }
export TANDEM_USE_SAVES=1
check save-absent 'harness: save nowhere is not here' '^  PASS \('
# (Each list ends with a game that plays a library save stopped.)
check save-loads '^saves: fake-a still plays spot: stopped' '^  harness: ours: save loaded in the running game: spot$' '^  at 70 80 9' '^  PASS \('
[ "$(own_state)" = "$own_before" ] || { echo "tools_scenario: a game's own saves are not as they were" && own_state && exit 1; }
exe "$ours"
# (In one list, as in a sweep: the next one without a save has its own loaded back.)
TANDEM_SAVES_KEEP=1 check save-loads 'save loaded in the running game: spot$' '^  PASS \('
check passes '^  harness: ours: save loaded in the running game: own$' '^  PASS \('
check save-of-partner '^saves: fake-c still plays rich: stopped' '^  harness: partner: save loaded in the running game: rich$' '^  PASS \('
[ "$(own_state)" = "$own_before" ] || { echo "tools_scenario: the partner's own saves are not as they were" && own_state && exit 1; }
unset TANDEM_USE_SAVES
exe "$theirs"
echo 1 >"$box/$ours.falls"
check falls-once 'ours V not at 10 20 30, settled at 510.00' '^  at 10 20 30' '^  PASS \('
echo 9 >"$box/$ours.falls"
check falls-same 'FAIL: our V did not come to 10 20 30 .*did not hold' '^  STAGING FAILED \('
echo 9 >"$box/$ours.falls" && touch "$box/$ours.under"
check under-the-map 'FAIL: .*settled at 10 20 -7.8.* \(16.8 m under the 9 asked\)' '^  STAGING FAILED \('
check lower-ground '^  at 10 20 9' '^  PASS \('
rm "$box/$ours.under"
echo 0 >"$box/$ours.falls"
# The landing guard gave up on the way: the mod's failure, never made again.
echo 1 >"$box/$ours.falls" && touch "$box/$ours.lost"
check falls-once "FAIL: ours V fell on its way .*landing lost" '^  FAILED \('
rm "$box/$ours.lost"
echo 0 >"$box/$ours.falls"
check test-fails '^  FAILED \('
check before-staged '^  STAGING FAILED \('
check counts '^  HAPPENED: 4 nodes that differed' '^  PASS \([0-9]+ s\): 4 nodes that differed; 17 shots fired at it$'
check counts-none '^  FAIL: no verdict, nothing happened to judge: 0 nodes that differed' '^  STAGING FAILED \('
TANDEM_GO_ON=1 check counts-after-miss "^  MISS 1: no 'a line that never comes'" '^  FAIL: no verdict, .* \(and 1 check\(s\) before it did not hold: ' '^  FAILED \('
check counts-not '^  FAIL: no verdict: the scenario ended without its count' '^  STAGING FAILED \('
check misses "FAIL: no 'a first line that never comes'" '^  FAILED \([0-9]+ s\)$'
[ "$(grep -c 'a last word' <<<"$got" || true)" = 0 ] || { echo 'tools_scenario: misses: went on without being asked to' && exit 1; }
TANDEM_GO_ON=1 check misses "^  MISS 1: no 'a first line that never comes'" "^  MISS 2: value '1', expected = '2'" 'ok: a last word' \
  "^  FAIL: 2 check\(s\) did not hold, the rest ran: no 'a first line that never comes' .* \| value '1', expected = '2'" '^  FAILED \([0-9]+ s\), 2 check\(s\) did not hold: '
check misses-one "^  MISS 1: no 'a line that never comes'" 'ok: a last word' '^  FAIL: 1 check\(s\) did not hold' '^  FAILED \('
TANDEM_GO_ON=1 check misses-hard '^  MISS 1: ' "^  FAIL: no 'joined .* \(and 1 check\(s\) before it did not hold: no 'a first line" '^  FAILED \('
! grep -q 'gone on' <<<"$got" || { echo 'tools_scenario: misses-hard: went on without a session' && exit 1; }
# A staging that fails ends it all the same.
TANDEM_GO_ON=1 check before-staged '^  STAGING FAILED \('
cp "$box/scenarios/before-staged.sh" "$box/tree/tools/scenarios/zz-before.sh"
check sources-it '^  STAGING FAILED \('
check not-there 'FAIL: staging: ours V does not stand at 10 20 30: 40.0 m off' '^  STAGING FAILED \('
check rotated 'ok: a last word' '^  PASS \('
check rotated-reject 'FAIL: unexpected: .*a bad word' '^  FAILED \('
check frozen '^  PASS \('
check picks '^  PASS \('
# Mock players: a scenario stops the one it started, by its process, and no
# other, whatever its name and its marks.
shell=$(command -v bash)
mkdir -p "$box/foreign" "$box/tree/build/linux/peer"
for where in "$box/foreign" "$box/tree/build/linux/peer"; do
  printf '#!%s\necho "$$" >>"%s/started"\nwhile sleep 0.2; do :; done\n' "$shell" "$where" >"$where/tandem-peer"
  chmod +x "$where/tandem-peer"
done
# (Marked as another game's: beside every run from here to the end. Never a
# real one's name: from outside, this box can be looked into, and the real
# a's harness, seeing one marked as its own, stopped it, 2026-12-24 07:09.)
TANDEM_PEER_OF=fake-b TANDEM_INSTANCE=fake-b "$box/foreign/tandem-peer" join 192.0.2.1:27450 &
foreign+=($!)
check meets-mock 'mock player: join' '^  PASS \('
own=$(cat "$box/tree/build/linux/peer/started")
if [ -z "$own" ] || kill -0 "$own" 2>/dev/null; then
  echo "tools_scenario: its own mock player (${own:-none}) still runs, or never did"
  exit 1
fi
# One marked as this very game's, of a harness that wrote it down elsewhere
# or nowhere (an older worktree's): the run ends before it starts, says so,
# and leaves it alone.
(cd "$box/foreign" && TANDEM_PEER_OF=$ours exec ./tandem-peer join 192.0.2.1:27450) &
other=$!
for _ in $(seq 50); do
  [ "$(cat "/proc/$other/comm")" != tandem-peer ] || break
  sleep 0.1
done
check meets-mock "FAIL: a mock player of another harness runs for $ours: pid $other, from $box/foreign: not stopped" '^  STAGING FAILED \('
kill -0 "$other" || { echo 'tools_scenario: the mock player of another harness was stopped' && exit 1; }
kill "$other"
# A game that takes no command keeps what it left, whatever its log says:
# one that hangs (its process alive), one that died with the engine's dump.
queue=$box/$ours/compatdata/pfx/drive_c/users/steamuser/AppData/Local/REDEngine/ReportQueue
# (The stand-in for ssh starts in the tree, the real one at home.)
owner=$box/tree/.cache/tandem/pilot/$ours/game.owner
owned() { mkdir -p "${owner%/*}" && echo "$1 1" >"$owner"; }
export CRASH_BT_SECONDS=5
# (Asked before any was ever kept here: nothing to tell, and no failure.)
[ ! -e "$HOME/.cache/tandem/crash-evidence" ] || { echo 'tools_scenario: crash evidence there too early' && exit 1; }
none=$(cd "$box/tree" && tools/game.sh crash-dumps "$(date +%s)") && [ -z "$none" ] || { echo "tools_scenario: crash-dumps with none: $none" && exit 1; }
# (Its ticks are told, not judged: silent is one that takes no command. The
# stand-in used one on a busy runner, 2026-12-24.)
owned 101
check hangs "FAIL: command not taken: god on" "our game is silent: $ours: process: [0-9]+, .* [0-9]+ ticks in 2 s" 'our game is silent: dumps: none' '^  FAILED \('
rm "$box/$ours.frozen"
hung=$(sed -n 's/^101-1 //p' "$box/tree/.cache/instances/$ours/crash-evidence.last")
for want in process.txt log-tail.txt summary.txt; do [ -s "$hung/$want" ] || { echo "tools_scenario: the hang left no $want in $hung" && ls -la "$hung" && exit 1; }; done
grep -q 'cpu ticks in 2 s, thread, state, name: ' "$hung/process.txt" || { echo "tools_scenario: no CPU of its threads" && cat "$hung/process.txt" && exit 1; }
kept=$HOME/.cache/tandem/crash-evidence
mkdir -p "$kept/20200101-000000-$ours"
export CRASH_WARN_MB=0
owned 102
check dies "FAIL: command not taken: god on|the game is not running" "our game is silent: $ours: process: gone\$" 'dumps: Cyberpunk2077-20260101-000102-1-2 *Expression: EXCEPTION_TEST' 'WARNING: .*crash-evidence holds [0-9]+ MB in [0-9]+ folders' '^  FAILED \('
[ -s "$HOME/.cache/tandem/crash-evidence/20260101-000102-$ours/Cyberpunk2077.dmp" ] || { echo 'tools_scenario: the dump was not fetched' && exit 1; }
[ ! -e "$HOME/.cache/tandem/crash-evidence/20260101-000102-$ours/attch/sav.dat" ] || { echo 'tools_scenario: a save was fetched' && exit 1; }
unset CRASH_WARN_MB
[ -d "$kept/20200101-000000-$ours" ] || { echo 'tools_scenario: older crash evidence went' && exit 1; }
rm "$owner"
exe "$ours"
check freezes-at-the-end "did not take 'degraded'" 'FAIL: degraded: the registry could not be read' '^  FAILED \('
rm "$box/$ours.frozen"
check pair 'partner \(while ours reset\): .*test reset: ready' '^  PASS \('
# The partner not readied (it takes nothing early): all of it again, as before.
TANDEM_PARTNER_EARLY=0 check pair '^  partner: .*test reset: ready' '^  PASS \('
check pair-car 'car_apart near: player 1.s car here 10.00 20.00 30.00, on the partner.s game 10.00 20.00 30.00: 0.0 m apart' '^  PASS \('
echo '55.00 20.00 30.00' >"$box/$theirs.car"
check pair-car 'FAIL: car_apart near: player 1.s car stands 45.0 m apart on the two games \(limit 10 m\)' '^  FAILED \('
rm "$box/$theirs.car"
[ "$(cut -f4 "$HOME/.cache/tandem/run-times.tsv" | sort | uniq -c | awk '{ print $2 $1 }' | tr '\n' ' ')" = 'FAIL12 PASS17 STAGING9 ' ] || {
  echo "tools_scenario: run-times.tsv:"
  cat "$HOME/.cache/tandem/run-times.tsv"
  exit 1
}
# texts_apart on what the game drew at 1280 x 720 (2026-12-24).
apart() { # RED|ok RECTS NAME...: what it says of them
  local want=$1 rects=$2 said
  shift 2
  # shellcheck disable=SC2317,SC2329 # (called by texts_apart)
  said=$(
    eval "$(sed -n '/^texts_apart() {/,/^}/p' tools/scenario.sh)"
    query() { printf -v "$1" '%s' "$rects"; }
    fail() { echo "FAIL: $*" && exit 1; }
    texts_apart "$@"
  ) || true
  grep -qF -- "$want" <<<"$said" || {
    echo "tools_scenario: texts_apart said '$said' of '$rects', not '$want'"
    exit 1
  }
}
# The first downed line, its places read off its picture, and as the game
# measured it (width 0); the first "REVIVING" under its seconds.
apart 'words lies over seconds' 'words 655 204 886 218|seconds 635 212 700 235|more 652 198 845 209' words
apart 'words has no size' 'words 655 204 655 204|seconds 635 212 635 212' words
apart 'words2 lies over time2' 'words2 37 123 73 133|time2 27 125 59 141' time
# As they are now: the entry's lines, and a line of 16 W on the game's bar.
apart '  ok:' 'name2 32 113 104 129|time2 32 136 98 152|distance2 47 152 60 164' name time
apart '  ok:' 'bar 136 34 703 117|name2 32 113 104 129' bar name
apart 'bar is not on screen' 'name2 32 113 104 129' bar name
echo "ok: texts over each other"
# A sweep: a staging that failed is tried once more, and both tries stay in
# the results (two falls at one place fail the first run, none the second).
cp "$box/scenarios/falls-same.sh" "$box/tree/tools/scenarios/zz-falls.sh"
(cd "$box/tree" && git init -q . && git add -A && git -c user.name=t -c user.email=t@example.com -c core.hooksPath=/dev/null commit -qm t) >/dev/null
# (And a dump the game wrote meanwhile, which no verdict tells, ends it.)
touch -d '+1 hour' "$queue/Cyberpunk2077-20260101-000102-1-2"
echo 2 >"$box/$ours.falls"
got=$(cd "$box/tree" && TANDEM_PARTNER='' TANDEM_SCENARIO_DIR=tools/scenarios TANDEM_PASSES=$box/passes timeout 300 tools/sweep.sh --out "$box/sweep" zz-falls 2>&1) || true
for want in 'zz-falls +staging failed, once more: our V did not come' 'zz-falls +PASS' '^== 1 staged again:' '^  zz-falls, then PASS: our V did not come' '^== the games crashed: 1 dump' "^  $ours Cyberpunk2077-20260101-000102-1-2: Expression: EXCEPTION_TEST"; do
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
sc fits-mock - <<'S'
ensure host
peer join 192.0.2.1:27450 --mode idle
S
commit() { # FILE: a commit that changes it; its name
  (cd "$box/tree" && mkdir -p "$(dirname "$1")" && echo "$RANDOM" >>"$1" && git add -A &&
    git -c user.name=t -c user.email=t@example.com -c core.hooksPath=/dev/null commit -qm "$1" && git rev-parse --short=7 HEAD)
}
mock() { # SHA: a mock player of that build
  mkdir -p "$box/tree/build/linux/peer"
  printf '#!%s\n# 0.4.0+%s\nwhile sleep 0.2; do :; done\n' "$shell" "$1" >"$box/tree/build/linux/peer/tandem-peer"
  chmod +x "$box/tree/build/linux/peer/tandem-peer"
  rm -f "$box/tree/.cache/instances/$ours/mock-build"
}
deployed() { # SHA: said in an older log than the game's own (one moved on at 10 MB)
  local log=$box/$ours/game/red4ext/logs/tandem-2026-01-01-00-00-00.0.log
  echo "[2026-01-01 00:00:00.000] [info    ] [     1] [tandem] tandem 0.4.0+$1 loaded (protocol 1)" >"$log"
  touch -d '2026-01-01' "$log"
}
core_old=$(commit core/a.cpp) core_new=$(commit core/a.cpp) docs=$(commit docs/ARCHITECTURE.md) peer=$(commit peer/a.cpp)
deployed "$core_new"
mock "$core_old"
check fits-mock "FAIL: the mock player is tandem 0.4.0\\+$core_old, the deployed DLL 0.4.0\\+$core_new: core or vendor differs" '^  STAGING FAILED \('
check meets-mock 'mock player: join' '^  PASS \('
mock "$core_new"
check fits-mock 'mock player: join' '^  PASS \('
mock "$docs"
check fits-mock "mock player 0.4.0\\+$docs, DLL 0.4.0\\+$core_new: the same core" '^  PASS \('
mock "$peer"
check fits-mock "mock player 0.4.0\\+$peer, DLL 0.4.0\\+$core_new: the same core" '^  PASS \('
deployed "$peer"
mock "$docs"
check fits-mock "peer differs and the mock's is not the later one" '^  STAGING FAILED \('
mock 0123456
check fits-mock 'a commit not known here' '^  STAGING FAILED \('
# (Last: each ends our game's process.)
check dies-at-the-end "FAIL: the game no longer plays at the scenario's end" '^  FAILED \('
exe "$ours"
check stops-it 'the game is not playing: its registry' '^  PASS \('
for pid in "${foreign[@]}"; do
  kill -0 "$pid" 2>/dev/null || { echo "tools_scenario: a mock player it did not start ($pid) was stopped" && exit 1; }
done
echo "ok: the mock players of others still run"
echo "tools_scenario: all passed"
