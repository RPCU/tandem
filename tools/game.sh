#!/usr/bin/env bash
# Drive the game on the test machine for in-game tests, from this machine.
#
#   tools/game.sh start        launch through the running Steam, pass the title
#                              screen, Continue (latest save), confirm the mod
#                              warning, wait until tandem reports a loaded game
#   tools/game.sh stop         kill the game
#   tools/game.sh launches [N] start the game N times (default 5; the role's
#                              tandem.ini as it is), each until the save plays
#                              or the game crashes, then kill it: "N launches,
#                              0 crashes". The first thing to run after a
#                              script or plugin change that touches wraps.
#                              Fails too on a hook that ran beside the
#                              script tick (the thread probe, below), and names it
#   tools/game.sh threads      the thread probe (docs/architecture/testing.md):
#                              the newest log's "threads:" lines (asked of a
#                              running game first, cmd threads); fails when a
#                              script hook ran beside the script tick (on
#                              another thread while it ran)
#   tools/game.sh engine       engine access (plugin/src/engine/access.hpp): the
#                              newest log's "engine: N features on, M off: …"
#                              line (asked of a running game first, cmd
#                              engine); fails when a feature is off
#   tools/game.sh degraded [--expect ID]... [--allow ID]...
#                              what the game runs without
#                              (docs/architecture/degradations.md): its
#                              registry, asked of a running game (cmd
#                              degraded), every state that holds and every
#                              fallback taken since the last test reset;
#                              fails on one that is neither expected nor
#                              allowed, or on an expected one that is missing
#   tools/game.sh shot NAME    screenshot to .cache/shots/NAME.png
#   tools/game.sh key CODE...  press keys (Linux input codes: 57 Space, 28 Enter, 1 Esc)
#   tools/game.sh wheel up|down [N]  turn the mouse wheel N notches (1): the
#                              game's ChoiceScrollUp/Down, a dialogue hub's
#                              cursor (an instance only: its own X display)
#   tools/game.sh hold SECONDS CODE...  hold keys down together, then release
#                              (physical key codes; anya is AZERTY: 31 walked back,
#                              46 crouched, 17 opened the radio menu)
#   tools/game.sh log [N]      the last N lines of tandem's log (default 40)
#   tools/game.sh role [host | join [ADDRESS] | off | player]
#                              which tandem.ini the game reads (the player's
#                              own is kept as tandem.ini.player; player puts
#                              it back)
#   tools/game.sh ensure host|join [KEY=VALUE...]  this build running in this
#                              role (with these extra tandem.ini keys): deploys,
#                              hot-reloads scripts-only changes, restarts only
#                              when the DLL, tweaks or role changed
#   tools/game.sh healthy      the game plays and its game thread ticks (its run's
#                              logs say so, or it takes a command)
#                              (TANDEM_PARTS_STRETCH=20: then every body's
#                              parts handed to the engine 20 at a time)
#   tools/game.sh test-reset   one known state (cmd test reset: on foot, up, healed,
#                              at the test field, tests' leftovers gone); prints
#                              its result, fails unless "ready"
#   tools/game.sh bt           every game thread's backtrace (winedbg inside the
#                              game's container) to .cache/re/bt.txt, tandem's
#                              frames named from its .pdb. A game that "freezes"
#                              has often crashed: Proton's crash handler waits.
#                              Known crash sites in the game are named too.
#   tools/game.sh crash-evidence  what a game that takes no command left (process,
#                              threads' CPU and stacks, screenshot, the engine's
#                              dumps, kernel log) to ~/.cache/tandem/crash-evidence;
#                              status 1 when it answers. stop does it first.
#   tools/game.sh crash-dumps EPOCH  the engine's dumps written since, fetched there
#   tools/game.sh peer [ARGS]  (re)start the mock player here, in the background
#                              (default: join GAME_HOST, front mode, male body;
#                              log in .cache/peer.log)
#   tools/game.sh load-save    the save in the instance's folder now (tools/saves.sh)
#                              loaded in the running game, no restart
#   tools/game.sh saves-end    the instance's own saves back in their folder; a game
#                              that still plays a library save is stopped
#   tools/game.sh reload       hot-reload scripts and tweaks (RedHotTools)
#   tools/game.sh fetch-play NAME  a gameplay recording made in game (cmd record
#                              start NAME ... record stop) to recordings/play/NAME.tplay
#   tools/game.sh fetch-recordings [--since YYYYMMDD]  the recorder's segments
#                              (recorder = on) and their index to recordings/auto/
#   tools/game.sh fetch-runs DIR SINCE  the run records (run_record: on in a
#                              test game) written to since SINCE (epoch
#                              seconds), to DIR: only what is new of each
#   tools/game.sh fetch-observer  the observer's files (observer = on: story
#                              trails, captures, summaries) to .cache/observer/,
#                              then tools/observer-report.py reads them. Only
#                              reads: the Steam game's (the player's play)
#                              unless TANDEM_INSTANCE names an instance
#   tools/game.sh pilot ...    the test pilot plays our V without a human
#                              (tools/pilot, docs/architecture/autopilot.md):
#                              run ROUTINE [FLAGS] | record NAME ROUTINE |
#                              session NAME ROUTINE | dry ROUTINE | check |
#                              start [FLAGS] (hold the pad between routines,
#                              from before the game starts) | stop | status |
#                              pad [SECONDS] | build
#                              (ROUTINE: a name in tools/pilot/routines or a
#                              file; PILOT_FLAGS). Only on a game this script
#                              started, or with PILOT_INSTANCE=NAME on
#                              instance NAME of tools/instance.sh (its game
#                              folder, keys on its own gamescope display;
#                              cmd, log and fetch-play go to it too)
#   tools/game.sh cmd TEXT     a command for tandem in the running game:
#                              respawn | inspect | bodies | probe | probe stop | despawn |
#                              pose stream | pose loop [off] | vehicle probe [stop] |
#                              vehicle ride | vehicle unride | vehicle clear | where | npcs |
#                              npc count | npc anims | npc seek [range] | npc scale |
#                              markers |
#                              region (apart or grouped, leader, area owner) |
#                              region hold on | region hold off (a gig of ours here) |
#                              ride (our ride, the vehicle's seats, the others' rides) |
#                              ride hide | ride show (every puppet out of sight and back) |
#                              ride npc [RECORD] (an NPC into a free seat of our vehicle) |
#                              teleport home | teleport X Y Z [YAW] | test reset |
#                              record start NAME | record stop (our V's play, for
#                              tandem-peer --play) |
#                              proxy test [record] | proxy clear |
#                              pose hook | pose report | pose watch [3] | pose copy [off] |
#                              device (counts) | device near [KIND] | device goto [KIND] |
#                              device tell [KIND] | device open|close|lock|unlock|on|off|
#                              explode|distract|friendly|hostile [KIND] |
#                              device floor N|other | device station N
#                              (the nearest device of a KIND: door lift camera turret
#                              barrel ap radio any; near prints its id for
#                              tandem-peer --device, goto puts V beside it) |
#                              coop status | coop host [PORT] | coop join ADDRESS[:PORT] |
#                              coop address [ADDRESS[:PORT]] (Join by address's answer;
#                              empty: last_address) | coop set KEY VALUE | coop settings |
#                              coop leave | coop menu PAGE | coop pick TEXT
#                              (the co-op menu: in game any time; menu and pick drive
#                              an open main or pause menu, pages root coop host join save) |
#                              coop name [reset] (the name; reset: the menu asks again) |
#                              coop name answer TEXT | coop name cancel (the open name popup) |
#                              perf (the frame cost, queues and traffic now) |
#                              threads (the thread probe: hooks seen beside the
#                              script tick, inside it, between ticks; tools/game.sh
#                              threads reads it)
#   tools/game.sh where        this game's instance, folder, port and local
#                              cache folder, as shell assignments (for
#                              tools/scenario.sh and tools/sweep.sh)
#
# The game machine runs Steam in a Sway session (headless output for Sunshine)
# and ydotoold for input; GAME_HOST and GAME_DIR override the defaults.
#
# TANDEM_INSTANCE=NAME: instance NAME of tools/instance.sh instead of the
# Steam game (unset, 0 or main: the Steam game; PILOT_INSTANCE is the older
# name). Everything follows: its game folder (logs, tandem.cmd, tandem.ini,
# the deploy), its processes (found by the mark tools/instance.sh puts in
# their environment, the Steam game's by having none: never every
# Cyberpunk2077.exe by name), started and stopped by tools/instance.sh, its
# port (TANDEM_GAME_PORT, default its own: tools/instance.sh port NAME, a
# 27550, b 27650, c 27750; the Steam game's 27450), keys and
# screenshots on its own gamescope display, the mock player's log and
# screenshots under .cache/instances/NAME/. launches and threads are the
# Steam game's only. docs/architecture/two-instances.md, "Sweeps on two games".
# Commands in single quotes run, and expand, on the game machine.
# shellcheck disable=SC2016,SC2029
set -euo pipefail

host=${GAME_HOST:-anya}
dir=${GAME_DIR:-/data/Steam/steamapps/common/Cyberpunk 2077}
# Tests run on an instance (tools/instance.sh: its own install, prefix and
# saves), `a` unless named: the Steam game is the player's, and a hosting
# game autosaves (a day of tests overwrote the player's 20 autosave slots and
# a quick save, 2026-11-21). The Steam game only when asked in so many
# words: TANDEM_INSTANCE=main TANDEM_STEAM_GAME=1.
instance=${TANDEM_INSTANCE:-${PILOT_INSTANCE:-a}}
# fetch-observer only reads, and what it reads is the player's own play.
readonly_verb=''
if [ "${1:-}" = fetch-observer ]; then
  readonly_verb=1
  [ -n "${TANDEM_INSTANCE:-}${PILOT_INSTANCE:-}" ] || instance=main
fi
[ "$instance" != 0 ] || instance=main
if [ "$instance" = main ] && [ "${TANDEM_STEAM_GAME:-}" != 1 ] && [ -z "$readonly_verb" ]; then
  echo "tools/game.sh: the Steam game is the player's (its saves are theirs): tests run on an instance (TANDEM_INSTANCE=a); TANDEM_STEAM_GAME=1 with TANDEM_INSTANCE=main to use it anyway" >&2
  exit 2
fi
if [ "$instance" != main ] && [ -z "${GAME_DIR:-}" ]; then
  dir=$(tools/instance.sh dir "$instance") || exit 1
fi
# The mark in an instance's processes (TANDEM_INSTANCE_ID: its folder, the
# game folder's parent); the Steam game's carry none.
mark='' port=${TANDEM_GAME_PORT:-27450} cache=.cache
if [ "$instance" != main ]; then
  mark=$(dirname "$dir")
  port=${TANDEM_GAME_PORT:-$(tools/instance.sh port "$instance")}
  cache=.cache/instances/$instance
fi
shots=$cache/shots
# The mock players started for this game (own_peers, peer_started).
# shellcheck source=tools/peers.sh disable=SC1091 # (checked by itself)
source "$(dirname "$0")/peers.sh"

# One connection to the game machine for every call, this process's and
# the next ones' (a scenario makes a hundred or so, each its own handshake
# before): OpenSSH's multiplexing, the master kept 5 min after its last use
# (testing.md, "Sweeps"). TANDEM_SSH_MUX=0: a connection each.
ssh_mux=()
if [ "${TANDEM_SSH_MUX:-1}" != 0 ] && mkdir -p "$HOME/.cache/tandem"; then
  ssh_mux=(-o ControlMaster=auto -o "ControlPath=$HOME/.cache/tandem/ssh-%C" -o ControlPersist=300)
fi
remote() { ssh "${ssh_mux[@]}" "$host" "$@"; }

# For the game machine's shell: game_pids PGREP-ARGS, this game's processes
# among those pgrep finds (by the mark in their environment).
pids_fn="mark=$(printf %q "$mark"); "'game_pids() { local p; for p in $(pgrep "$@"); do [ "$(tr "\0" "\n" <"/proc/$p/environ" 2>/dev/null | sed -n "s/^TANDEM_INSTANCE_ID=//p" | head -1)" = "$mark" ] && echo "$p"; done; return 0; }; '

running() { remote "$pids_fn"'[ -n "$(game_pids -f "[C]yberpunk2077.exe")" ]'; }

# An instance's keys go to its own X server (gamescope's Xwayland, focused
# or not) as X keycodes: the Linux code + 8, Esc by name (a lone 9 would be
# the digit's keysym). Physical keys, as ydotool's; what the instance's
# keymap makes of them is not anya's AZERTY session's (two-instances.md).
xkey() { if [ "$1" = 1 ]; then echo Escape; else echo $(($1 + 8)); fi; }

keys() {
  local args=()
  if [ "$instance" != main ]; then
    for code in "$@"; do args+=("$(xkey "$code")"); done
    tools/instance.sh xdo "$instance" key "${args[@]}" >/dev/null
    return
  fi
  for code in "$@"; do args+=("$code:1" "$code:0"); done
  remote "YDOTOOL_SOCKET=/run/ydotoold/socket ydotool key ${args[*]}"
}

# The mouse wheel (X buttons 4 up, 5 down), N notches 0.3 s apart: a
# dialogue hub's cursor moves one option per notch (ChoiceScrollUp/Down).
# An instance only (tests run there); the Steam game's ydotool is not wired.
wheel() {
  local button
  case ${1:-} in
  up) button=4 ;;
  down) button=5 ;;
  *)
    echo "wheel up|down [N]" >&2
    return 2
    ;;
  esac
  if [ "$instance" = main ]; then
    echo "wheel: an instance only (TANDEM_INSTANCE)" >&2
    return 2
  fi
  tools/instance.sh xdo "$instance" click --repeat "${2:-1}" --delay 300 "$button" >/dev/null
}

# The newest tandem log, then wait until it shows a line matching $1 (ERE),
# for at most $2 seconds. Prints the matching line.
# wait_log PATTERN SECONDS OLD: PATTERN in the newest tandem log that is not
# OLD (the log of the game before this launch: a killed game's log can be
# written in the very second of the launch, so times cannot tell them apart).
wait_log() {
  local pattern=$1 timeout=$2
  remote "cd '$dir'; for i in \$(seq 1 $timeout); do f=\$(ls -t red4ext/logs/tandem-*.log 2>/dev/null | head -1); \
    if [ -n \"\$f\" ] && [ \"\$f\" != '$3' ] && grep -m1 -E '$pattern' \"\$f\"; then exit 0; fi; sleep 1; done; exit 1"
}

# wait_start PATTERN LIMIT CAP OLD: as wait_log, LIMIT seconds, then on
# while the game makes progress, CAP seconds at most: its process used at
# least 0.1 s of CPU in each of the last 60 s (a frozen or crashed game
# under Proton sits at none). Says on stderr why it gave up.
wait_start() {
  local pattern=$1 limit=$2 cap=$3
  remote "$pids_fn cd '$dir'; last=0 still=0; for i in \$(seq 1 $cap); do \
    f=\$(ls -t red4ext/logs/tandem-*.log 2>/dev/null | head -1); \
    if [ -n \"\$f\" ] && [ \"\$f\" != '$4' ] && grep -m1 -E '$pattern' \"\$f\"; then exit 0; fi; \
    p=\$(game_pids -f '^[A-Z]:.*Cyberpunk2077[.]exe' | head -1); t=0; \
    [ -z \"\$p\" ] || t=\$(awk '{ print \$14 + \$15 }' /proc/\$p/stat 2>/dev/null || echo 0); \
    if [ \"\$t\" -gt \$((last + 10)) ]; then still=0; else still=\$((still + 1)); fi; last=\$t; \
    if [ \$i -gt $limit ] && [ \$still -ge 60 ]; then echo \"the game made no progress for 60 s, \$i s after its launch\" >&2; exit 1; fi; \
    [ \$i != $((limit + 1)) ] || echo \"past $limit s: the game still works, waiting on (up to $cap s)\" >&2; \
    sleep 1; done; exit 1"
}

# ---- whose game it is ----
# Each game this script starts (start, launches) is recorded as soon as its
# process exists: its pid and kernel start time (together they never name
# another process) in ~/.cache/tandem/pilot/INSTANCE/game.owner on the game
# machine, never in the game's folder; stop removes the record once the game
# is gone. The test pilot (below) refuses a running game that is not the one
# written there; tools/instance.sh takes the Steam game written there, and
# the launchers it runs under, for a test game. Any other game is the
# player's (tools/instance.sh who).
pilot_dir=.cache/tandem/pilot/$instance # on the game machine, under $HOME
pilot_bin=build/linux/pilot/tandem-pilot

# The game's own process (Wine's "Z:\...\Cyberpunk2077.exe", not the
# launchers around it), waited for up to 90 s.
own() {
  remote "$pids_fn mkdir -p $pilot_dir; for i in \$(seq 1 90); do p=\$(game_pids -f '^[A-Z]:.*Cyberpunk2077[.]exe' | head -1); [ -z \"\$p\" ] || break; sleep 1; done; [ -n \"\$p\" ] || exit 1; \
    echo \"\$p \$(sed 's/.*) //' /proc/\$p/stat | awk '{ print \$20 }')\" > $pilot_dir/game.owner.new && mv -f $pilot_dir/game.owner.new $pilot_dir/game.owner"
}
unown() { remote "rm -f $pilot_dir/game.owner" || true; }

# (keep_pilot: start's own stop leaves a serving pilot up, with its pad:
# the game about to start must see it.) Only this game's processes: an
# instance's through tools/instance.sh (its scope, its marked processes,
# gamescope too), the Steam game's by pid, those without a mark (Steam runs
# one game of the app at a time). The record goes once the game is gone: a
# game still dying stays a test game for tools/instance.sh.
stop() {
  [ -n "${keep_pilot:-}" ] || pilot_stop >/dev/null 2>&1 || true
  # One that takes no command, or died by itself since its start: its
  # evidence first, whatever its log says (freeze 2026-12-23 20:03, instance
  # c: the next start emptied its stall.log, and no stack was taken).
  evidence quiet >&2 || true
  if [ "$instance" != main ]; then
    local was=''
    running && was=1
    tools/instance.sh stop "$instance" >/dev/null 2>&1 || return 1
    unown
    [ -z "$was" ] || echo "game stopped"
    return 0
  fi
  if running; then
    remote "$pids_fn"'kill -KILL $(game_pids -f "[C]yberpunk2077.exe") 2>/dev/null; for i in $(seq 1 15); do [ -n "$(game_pids -f "[C]yberpunk2077.exe")" ] || exit 0; sleep 1; done; exit 1'
    echo "game stopped"
  fi
  unown
}

# Through the running Steam, in its session; an instance outside Steam, by
# tools/instance.sh (beside a Steam game only when own recorded that one).
launch() {
  if [ "$instance" != main ]; then
    tools/instance.sh start "$instance"
    return
  fi
  remote 'pid=$(pgrep -f "steam.sh" | head -1)
    eval "$(tr "\0" "\n" < /proc/$pid/environ | grep -E "^(DISPLAY|WAYLAND_DISPLAY|XDG_RUNTIME_DIR|DBUS_SESSION_BUS_ADDRESS|SWAYSOCK)=" | sed "s/^/export /")"
    nohup steam steam://rungameid/1091500 >/dev/null 2>&1 &'
}

# A start that never reached the menu (the engine's 120 s watchdog under
# load ends it before "system attached", two-instances.md blocker 2) is
# stopped and launched again, TANDEM_START_RETRIES times (1); a redscript
# error, or a save that does not load, is not retried.
start() {
  local attempt=0 rc=0
  while :; do
    rc=0
    start_once || rc=$?
    [ "$rc" = 2 ] || return "$rc"
    attempt=$((attempt + 1))
    if [ "$attempt" -gt "${TANDEM_START_RETRIES:-1}" ]; then
      echo "the game did not start, $attempt times" >&2
      exit 1
    fi
    echo "start retried ($attempt): the game did not reach the menu" >&2
  done
}

start_once() {
  keep_pilot=1 stop
  local since
  since=$(remote "cd '$dir'; ls -t red4ext/logs/tandem-*.log 2>/dev/null | head -1")
  # Beside another game (TANDEM_PARALLEL): one start at a time, until it
  # plays. A start under load passed the engine's 120 s watchdog
  # (two-instances.md); the lock goes with this process.
  if [ -n "${TANDEM_PARALLEL:-}" ]; then
    mkdir -p .cache
    exec 9>.cache/game-start.lock
    echo "waiting for the other games' starts" >&2
    flock 9
  fi
  launch || exit 1 # (start_once runs under ||: errexit is off inside)
  echo "launched, loading the latest save"
  # Scripts compile within a minute of launch; a compile error disables
  # every script, so stop at once instead of waiting for lines that will
  # never come.
  local launched
  launched=$(remote 'date +%s')
  # Its process comes within seconds: a test game from then on, for the
  # pilot and for tools/instance.sh (a sweep's other games).
  own || echo "the game's process was not found: the pilot and tools/instance.sh take it for the player's" >&2
  if remote "cd '$dir/r6/logs'; for i in \$(seq 1 90); do \
      if [ -f redscript_rCURRENT.log ] && [ \$(stat -c %Y redscript_rCURRENT.log) -ge $launched ]; then \
        sleep 2; grep -q '\[ERROR' redscript_rCURRENT.log && exit 0; exit 1; fi; sleep 1; done; exit 1"; then
    echo "redscript compile errors (every script is off):" >&2
    remote "grep -A4 '\[ERROR' '$dir/r6/logs/redscript_rCURRENT.log' | cut -c1-200 | head -30" >&2 || true
    exit 1
  fi

  # The Steam game's Load Begone (Nexus 8144; Mod Settings' user.ini, section
  # [LoadBegone.LoadBegoneConfig]: enabled, skipRecapVideos) skips the intro,
  # the title screen, the mod warning and the load screen's prompt. When it
  # does not load the save within 25 s of the menu, Continue by keys.
  # (Solo logs neither: only "playing (solo)".)
  # (An instance: 3.5 min to the menu beside another game, two-instances.md.)
  # A cold start (the first after the machine's reboot: 9 min to the menu on
  # instance a, 2026-11-29) goes on past that while the game works: up to
  # 15 min, as long as its process keeps the CPU busy (wait_start).
  local menu=240
  [ "$instance" = main ] || menu=360
  if ! wait_start 'main menu world|in game|\] playing' "$menu" 900 "$since" >/dev/null; then
    echo "the game did not start (redscript error?):" >&2
    if remote "grep -q '\\[ERROR' '$dir/r6/logs/redscript_rCURRENT.log'"; then
      remote "grep -A4 '\\[ERROR' '$dir/r6/logs/redscript_rCURRENT.log' | head -20" >&2 || true
      exit 1
    fi
    [ -z "${TANDEM_PARALLEL:-}" ] || flock -u 9
    return 2
  fi
  if [ "$instance" != main ]; then
    # Its own mouse and keys: a click on Continue, Space at the loading screen.
    tools/instance.sh load "$instance" || exit 1
    note_save
    [ -z "${TANDEM_PARALLEL:-}" ] || flock -u 9
    echo "in game"
    return
  fi
  if ! wait_log 'in game' 25 "$since" >/dev/null; then
    start_by_keys
  fi
  # "in game" comes as the save loads; "playing" once the world runs, past
  # the loading screen, whose last prompt Space answers.
  local tries=0
  until wait_log 'script. playing' 8 "$since" >/dev/null; do
    keys 57
    tries=$((tries + 1))
    if [ "$tries" -gt 30 ]; then
      echo "the save did not finish loading in 4 minutes" >&2
      exit 1
    fi
  done
  [ -z "${TANDEM_PARALLEL:-}" ] || flock -u 9
  echo "in game"
}

# The cheap crash check: N launches, each until tandem logs "playing" (the
# save loaded and the world runs, then 20 s more) or the game crashes while
# it starts or loads (REDGraph's "[crash] thread" line in
# red4ext/logs/redgraph-*.log, or CrashReporter.exe), 240 s at most. It found
# the heap corruption of 2026-11-20 (wraps on job threads while the save
# loaded: 5 launches in 6 with them, 0 in 7 without). Load Begone passes the
# menus; Space answers the loading screen's prompt. A launch whose log names
# a hook that ran beside the script tick (the thread probe) fails the check too.
launches() {
  steam_game_only launches
  local n=${1:-5} crashes=0 playing=0 neither=0 i result t0 off=''
  for i in $(seq 1 "$n"); do
    keep_pilot=1 stop >/dev/null
    remote "$pids_fn"'kill -KILL $(game_pids -f "[C]rashReporter.exe") 2>/dev/null; sleep 3; true'
    t0=$(remote 'date +%s')
    launch
    own >/dev/null || true
    result=$(remote "$pids_fn cd '$dir/red4ext/logs' || exit 1; t0=$t0; "'
      crashed() {
        rg=$(find . -name "redgraph-*.log" -newermt "@$t0" | head -1)
        { [ -n "$rg" ] && grep -q "\[crash\] thread" "$rg"; } || [ -n "$(game_pids -f "[C]rashReporter.exe")" ]
      }
      res=neither
      for i in $(seq 1 120); do
        sleep 2
        if crashed; then res=crash; break; fi
        tl=$(find . -name "tandem-*.log" -newermt "@$t0" | head -1)
        [ -n "$tl" ] || continue
        if grep -q "\] playing" "$tl"; then
          sleep 20
          if crashed; then res=crash; else res=playing; fi
          break
        fi
        if [ $((i % 4)) -eq 0 ] && grep -q "in game" "$tl"; then
          YDOTOOL_SOCKET=/run/ydotoold/socket ydotool key 57:1 57:0 >/dev/null 2>&1
        fi
      done
      echo "$res after $(($(date +%s) - t0)) s"
      [ "$res" = crash ] && [ -n "$rg" ] && grep -m3 "\[crash\]" "$rg" | cut -c1-200
      tl=$(find . -name "tandem-*.log" -newermt "@$t0" | head -1)
      [ -n "$tl" ] && sed -n "s/.*threads: hook \([^ ]*\) ran beside the script tick.*/beside the tick: \1/p" "$tl"
      true')
    echo "launch $i: $result"
    off+=$(sed -n 's/^beside the tick: / /p' <<<"$result" | tr -d '\n')
    case $result in
    crash*) crashes=$((crashes + 1)) ;;
    playing*) playing=$((playing + 1)) ;;
    *) neither=$((neither + 1)) ;;
    esac
  done
  keep_pilot=1 stop >/dev/null
  remote "$pids_fn"'kill -KILL $(game_pids -f "[C]rashReporter.exe") 2>/dev/null; true'
  echo "$n launches, $crashes crashes ($playing playing, $neither neither within 240 s)"
  if [ -n "$off" ]; then
    echo "hooks that ran beside the script tick (queue them, testing.md):$(tr ' ' '\n' <<<"$off" | sort -u | tr '\n' ' ')"
    return 1
  fi
  [ "$crashes" -eq 0 ] && [ "$playing" -gt 0 ]
}

# launches and threads check the Steam game, alone on the machine.
steam_game_only() {
  [ "$instance" = main ] && [ -z "${TANDEM_PARALLEL:-}" ] && return 0
  echo "$1: the Steam game's only, alone (not TANDEM_INSTANCE=$instance, not in a sweep beside others)" >&2
  exit 2
}

# The thread probe (plugin/src/threads.hpp): what the newest log says of the
# script hooks' threads, a running game asked first.
threads() {
  steam_game_only threads
  if running; then
    cmd threads >/dev/null || true
    sleep 1
  fi
  local lines
  lines=$(remote "cd '$dir'; grep -h 'threads: ' \"\$(ls -t red4ext/logs/tandem-*.log | head -1)\"" | sed 's/^.*threads: /threads: /' || true)
  if [ -z "$lines" ]; then
    echo "no threads: line in the newest log (no script tick yet, or a plugin without the probe)" >&2
    return 1
  fi
  echo "$lines"
  ! grep -qE 'ran beside the script tick|[1-9][0-9]* hooks beside the script tick' <<<"$lines"
}

# Engine access (plugin/src/engine/access.hpp): which of the features that go
# by an address or a measured layout this game turned off, a running game
# asked first. The line is written at the first frame of every launch.
engine() {
  if running; then
    cmd engine >/dev/null || true
    sleep 1
  fi
  local line
  line=$(remote "cd '$dir'; grep -h 'engine: [0-9]* features on' \"\$(ls -t red4ext/logs/tandem-*.log | head -1)\"" | tail -1 | sed 's/^.*engine: /engine: /' || true)
  if [ -z "$line" ]; then
    echo "no engine: line in the newest log (the game has not reached its first frame, or co-op is blocked)" >&2
    return 1
  fi
  echo "$line"
  grep -q ' features on, 0 off' <<<"$line"
}

# No silent fallback (docs/architecture/degradations.md): the registry of
# what the game runs without, written to its log by `cmd degraded` and read
# back by tools/degraded.py: fails on an entry that is neither expected nor
# allowed (--expect ID: must be there; --allow ID: may be).
degraded() {
  if running; then
    # (Not taken: the last registry in the log is an older one's.)
    cmd degraded >/dev/null || {
      echo "the game did not take 'degraded' (frozen?): its registry was not written" >&2
      return 2
    }
    sleep 1
  fi
  remote "cd '$dir'; grep -ah 'degraded: ' \"\$(ls -t red4ext/logs/tandem-*.log | head -1)\"" | tools/degraded.py registry "$@"
}

# Without Load Begone: through the title screen and the menu with keys.
start_by_keys() {
  echo "still on the menu: Continue by keys"
  keys 57 # the title screen's "press Space", if Load Begone did not pass it
  sleep 5
  # (Not Esc for a "changes in patch" popup: on the bare menu it asks to quit.)
  # The menu starts in mouse mode with nothing selected: an arrow key switches
  # it to keyboard selection, and Up from anywhere ends on Continue (the top).
  keys 103 103 103 103
  sleep 1
  keys 28 # Continue (latest save)
  sleep 3
  keys 28 # "this save was made with mods": confirm (nothing when skipped)
}

hold() {
  local seconds=${1:?hold SECONDS CODE...}
  shift
  local down=() up=()
  if [ "$instance" != main ]; then
    for code in "$@"; do down+=("$(xkey "$code")"); done
    tools/instance.sh xdo "$instance" keydown "${down[@]}" sleep "$seconds" keyup "${down[@]}" >/dev/null
    return
  fi
  for code in "$@"; do
    down+=("$code:1")
    up+=("$code:0")
  done
  remote "export YDOTOOL_SOCKET=/run/ydotoold/socket; ydotool key ${down[*]}; sleep $seconds; ydotool key ${up[*]}"
}

# The Steam game's output (grim, Sway's headless output); an instance's own
# screen (gamescope takes it: tools/instance.sh shot, in its run/ folder).
shot() {
  local name=${1:?shot NAME} file=/tmp/tandem-shot.png
  mkdir -p "$shots"
  if [ "$instance" != main ]; then
    file=$(tools/instance.sh shot "$instance" tandem-shot.png) && [ -n "$file" ] || return 1
  else
    remote 'XDG_RUNTIME_DIR=/run/user/$(id -u) WAYLAND_DISPLAY=wayland-1 grim -s 0.5 /tmp/tandem-shot.png'
  fi
  scp -q ${TANDEM_BWLIMIT:+-l $((TANDEM_BWLIMIT * 8))} "$host:$file" "$shots/$name.png"
  echo "$shots/$name.png"
}

# RedHotTools watches these files next to its DLL: touching one recompiles
# the scripts / reloads the tweak records in the running game.
reload() {
  running || {
    echo "the game is not running" >&2
    exit 1
  }
  # RedHotTools logs "Scripts reload completed" when the new scripts run; a
  # compile error leaves the old ones running and shows in redscript's log.
  remote "cd '$dir'; [ -d red4ext/plugins/RedHotTools ] || { echo 'RedHotTools is not installed: no hot reload' >&2; exit 1; }; \
    rht=\$(ls -t red4ext/plugins/RedHotTools/RedHotTools-*.log 2>/dev/null | head -1); [ -n \"\$rht\" ] || exit 1; \
    before=\$(grep -c 'reload completed' \"\$rht\"); \
    touch red4ext/plugins/RedHotTools/.hot-tweaks; sleep 1; touch red4ext/plugins/RedHotTools/.hot-scripts; \
    for i in \$(seq 1 30); do sleep 1; \
      if [ \$(grep -c 'reload completed' \"\$rht\") -gt \$before ]; then echo 'scripts and tweaks reloaded'; exit 0; fi; \
      if [ r6/logs/redscript_rCURRENT.log -nt red4ext/plugins/RedHotTools/.hot-scripts ] && grep -q ERROR r6/logs/redscript_rCURRENT.log; then \
        echo 'compile error, the old scripts still run:' >&2; grep -A6 ERROR r6/logs/redscript_rCURRENT.log | cut -c1-200 >&2; exit 1; fi; \
    done; echo 'no answer from RedHotTools' >&2; exit 1"
}

peer() {
  # The old one must be gone, and its port free, before the new one binds.
  # shellcheck disable=SC2046 # a list of pids
  kill $(own_peers -x tandem-peer) 2>/dev/null || true
  for _ in $(seq 1 30); do
    [ -n "$(own_peers -x tandem-peer)" ] || break
    sleep 0.1
  done
  local args
  mapfile -t args < <(on_port "$@")
  if [ ${#args[@]} -eq 0 ]; then
    # ENet speaks IPv4; the name does not always resolve to it here: ask the
    # game machine for its own address then.
    local address
    address=$(getent ahostsv4 "$host" | awk 'NR == 1 { print $1 }')
    [ -n "$address" ] || address=$(remote "ip -4 -o route get 1.1.1.1" | awk '{ for (i = 1; i < NF; i++) if ($i == "src") print $(i + 1) }')
    args=(join "$address:$port" --mode front --body female)
  fi
  # Golden traces (tools/scenario.sh with TANDEM_GOLDEN=1): its endpoint's.
  [ -z "${TANDEM_GOLDEN_TRACE:-}" ] || args+=(--trace "$TANDEM_GOLDEN_TRACE")
  mkdir -p "$cache"
  nohup build/linux/peer/tandem-peer "${args[@]}" >"$cache/peer.log" 2>&1 &
  peer_started $!
  echo "mock player: ${args[*]} ($cache/peer.log)"
}

# The mock player's arguments for this game's port, one per line: the
# scenarios name the Steam game's (ADDRESS:27450); a mock host binds this
# game's (--port, unless given). The Steam game's: as they are.
on_port() {
  local arg host_mode='' last='' given='' first=1
  for arg in "$@"; do
    [ "$port" = 27450 ] || arg=${arg/%:27450/:$port}
    if [ "$arg" = host ] && { [ -n "$first" ] || [ "$last" = --role ]; }; then host_mode=1; fi
    [ "$arg" != --port ] || given=1
    printf '%s\n' "$arg"
    last=$arg first=''
  done
  [ "$port" = 27450 ] || [ -z "$host_mode" ] || [ -n "$given" ] || printf '%s\n' --port "$port"
}

# For the game machine's shell, in the game's folder: tandem_cmd TRIES [new]
# gives the game the command on its input and waits (TRIES looks, 0.05 s
# apart) until its game thread took it: the log's "command: …" line. (Not
# the file gone: a thread of the plugin's takes the file within 20 ms and
# keeps the command until the game thread asks, #1097. A frozen game, or
# one on its title screen, seemed to take every command: coop-menu-walk,
# 2026-12-24.) One at a time: it waits for the last one's file to go;
# with `new`, one still there means the game takes none. Written aside and
# renamed, or one created but not yet written is taken as an empty command.
# (A join code is cut in the log of a game without `test = on`: `coop join`
# is known by those two words. `pilot beat` is never logged, so it would
# never count as taken here: the pilot writes the file itself.)
# shellcheck disable=SC2016 # (expanded there)
cmd_fn='tandem_cmd() { local f=red4ext/plugins/tandem/tandem.cmd t k l s i; t=$(head -n 1 | sed "s/[ \r]*\$//"); \
  case $t in "coop join "*) k="coop join " ;; *) k=$t ;; esac; \
  for i in $(seq 1 100); do [ -e "$f" ] || break; sleep 0.05; done; if [ -e "$f" ] && [ -n "$2" ]; then return 1; fi; \
  l=$(ls -t red4ext/logs/tandem-*.log 2>/dev/null | head -1); s=$(stat -c %s "$l" 2>/dev/null || echo 0); \
  printf "%s\n" "$t" > "$f.new" && mv -f "$f.new" "$f"; \
  for i in $(seq 1 "$1"); do if [ ! -e "$f" ]; then \
    if [ "$(stat -c %s "$l" 2>/dev/null || echo 0)" -lt "$s" ]; then return 0; fi; \
    if tail -c "+$((s + 1))" "$l" 2>/dev/null | grep -F "] command: $k" >/dev/null; then return 0; fi; fi; sleep 0.05; done; return 1; }; '

cmd() {
  running || {
    echo "the game is not running" >&2
    exit 1
  }
  # (Up to 30 s: a command that starts a loading screen is taken only once
  # the world runs again.)
  printf '%s\n' "$*" | remote "$cmd_fn cd '$dir' && tandem_cmd 600 || { echo 'not taken (in a game?)' >&2; exit 1; }" || return 1
  echo "sent: $*"
}

# A recording of our V's play (plugin/src/net_thread.cpp writes it next
# to the DLL) to recordings/play/, where scenarios and tandem-peer --play
# find it.
fetch_play() {
  local name=${1:?a recording name}
  mkdir -p recordings/play
  scp -q ${TANDEM_BWLIMIT:+-l $((TANDEM_BWLIMIT * 8))} "$host:$dir/red4ext/plugins/tandem/recordings/$name.tplay" "recordings/play/$name.tplay"
  echo "recordings/play/$name.tplay ($(du -h "recordings/play/$name.tplay" | cut -f1))"
  build/linux/peer/tandem-peer play-info "recordings/play/$name.tplay" 2>/dev/null || true
}

# The recorder's segments (plugin/src/recording.hpp), newer than those we
# have (or than --since YYYYMMDD), and its index, to recordings/auto/.
fetch_recordings() {
  local since=''
  if [ "${1:-}" = --since ]; then since=${2:?--since YYYYMMDD}; fi
  mkdir -p recordings/auto
  local from="$dir/red4ext/plugins/tandem/recordings/auto"
  local have newest=''
  have=$(find recordings/auto -maxdepth 1 \( -name '*.tsession' -o -name '*.tplay' \) -printf '%f\n' | sort | tail -1)
  [ -n "$have" ] && newest=${have%%.*}
  [ -n "$since" ] && newest=$since
  local list
  list=$(remote "cd '$from' 2>/dev/null && find . -maxdepth 1 \( -name '*.tsession' -o -name '*.tplay' \) -printf '%f\n' | sort" || true)
  local copied=0
  while IFS= read -r name; do
    [ -n "$name" ] || continue
    # Names are times: newer than what we have (the newest again: it may
    # have grown since).
    if [ -z "$newest" ] || [[ ${name%%.*} > $newest ]] || [ "${name%%.*}" = "$newest" ]; then
      scp -q ${TANDEM_BWLIMIT:+-l $((TANDEM_BWLIMIT * 8))} "$host:$from/$name" "recordings/auto/$name" && copied=$((copied + 1))
    fi
  done <<<"$list"
  scp -q ${TANDEM_BWLIMIT:+-l $((TANDEM_BWLIMIT * 8))} "$host:$from/index.jsonl" recordings/auto/index.jsonl 2>/dev/null || true
  echo "recordings/auto: $copied segment(s) copied, $(find recordings/auto -maxdepth 1 -name '*.ts*' -o -name '*.tplay' | wc -l) here"
}

# Golden traces (tandem.ini golden = on: plugin/src/net_thread.cpp,
# recordings/golden/): `golden-list` names those there; `fetch-golden DIR
# [LIST-FILE]` copies to DIR those not named in LIST-FILE (an earlier
# golden-list's output), and the newest session's trace whatever it is (a
# session that began before: its replay starts at its start).
golden_list() {
  remote "cd '$dir/red4ext/plugins/tandem/recordings/golden' 2>/dev/null && ls -1 | sort" || true
}
fetch_golden() {
  local to=${1:?a folder} before=${2:-} name copied=0
  local from="$dir/red4ext/plugins/tandem/recordings/golden" list newest
  mkdir -p "$to"
  list=$(golden_list)
  newest=$(grep '\.ttrace$' <<<"$list" | tail -1 || true)
  while IFS= read -r name; do
    [ -n "$name" ] || continue
    if [ "$name" != "$newest" ] && [ -n "$before" ] && grep -qxF "$name" "$before"; then continue; fi
    scp -q ${TANDEM_BWLIMIT:+-l $((TANDEM_BWLIMIT * 8))} "$host:$from/$name" "$to/game-$name" && copied=$((copied + 1))
  done <<<"$list"
  echo "golden: $copied file(s) from the game to $to"
}

# The run records (plugin/src/run_record.hpp, recordings/runs/) this game
# wrote to since SINCE (epoch seconds, its machine's clock), to DIR. A session
# goes on through many scenarios and its files only grow: what DIR has of one
# is kept, the rest added.
fetch_runs() {
  local to=${1:?a folder} since=${2:?epoch seconds} list
  local from="$dir/red4ext/plugins/tandem/recordings/runs"
  list=$(remote "cd '$from' 2>/dev/null && find . -maxdepth 1 -type f \( -name '*.ttrace' -o -name '*.tframes' \) -newermt '@$since' -printf '%f\n'" || true)
  [ -n "$list" ] || return 0
  mkdir -p "$to"
  # (-s: the game's folder has a space in it.)
  rsync -tzs --append ${TANDEM_BWLIMIT:+--bwlimit="$TANDEM_BWLIMIT"} -e "ssh ${ssh_mux[*]}" \
    --files-from=- "$host:$from/" "$to/" <<<"$list"
}

# The observer's files (plugin/src/observer.hpp): every session-*.tsv,
# summary-*.txt and captures/ of this game's observer/ folder, copied here
# (the game machine's side is only read).
fetch_observer() {
  local from="$dir/red4ext/plugins/tandem/observer" to=$cache/observer
  if ! remote "test -d '$from'"; then
    echo "no $from on $host (tandem.ini observer = on?)" >&2
    exit 1
  fi
  mkdir -p "$to"
  remote "cd '$from' && tar cf - ." | tar xf - -C "$to"
  echo "$to: $(find "$to" -maxdepth 1 -name 'session-*.tsv' | wc -l) session(s), $(find "$to/captures" -type f 2>/dev/null | wc -l) capture(s); tools/observer-report.py $to"
}

# ---- the test pilot ----
# tandem-pilot is built here (a static binary), copied with the routine to
# the pilot's cache folder on the game machine and run there, next to the
# game: its control loop reads the plugin's state file and holds a virtual
# gamepad with no network in between. It exists there only while it runs.

pilot_build() {
  mkdir -p "$(dirname "$pilot_bin")"
  CGO_ENABLED=0 go build -C tools/pilot -trimpath -o "$PWD/$pilot_bin" ./cmd/tandem-pilot
}

# A routine by name (tools/pilot/routines/NAME.pilot) or by file.
pilot_routine() {
  if [ -f "$1" ]; then
    echo "$1"
  elif [ -f "tools/pilot/routines/$1.pilot" ]; then
    echo "tools/pilot/routines/$1.pilot"
  else
    echo "no routine $1 (a file, or a name in tools/pilot/routines)" >&2
    return 1
  fi
}

# The Sway session's environment on the game machine (the pilot asks sway
# which window has the focus), as start takes it for Steam.
session_env='pid=$(pgrep -f "steam.sh" | head -1); eval "$(tr "\0" "\n" < /proc/$pid/environ | grep -E "^(DISPLAY|WAYLAND_DISPLAY|XDG_RUNTIME_DIR|DBUS_SESSION_BUS_ADDRESS|SWAYSOCK)=" | sed "s/^/export /")"'

# pilot_run ROUTINE [FLAGS]: the routine on the game's V; its log on stdout,
# its result as the exit status. -tt: Ctrl-C here, or a lost connection,
# reaches the pilot as a hang-up: it releases the pad and stops.
pilot_run() {
  local routine
  routine=$(pilot_routine "${1:?pilot run ROUTINE [FLAGS]}")
  shift
  pilot_build
  "$pilot_bin" check "$routine" >/dev/null
  running || {
    echo "the game is not running" >&2
    exit 1
  }
  remote "mkdir -p $pilot_dir"
  rsync -t "$pilot_bin" "$routine" "$host:$pilot_dir/"
  # (Line by line, -u: a scenario waits for a line of a routine that runs.)
  ssh -tt "$host" "$session_env; cd $pilot_dir && exec ./tandem-pilot run --instance '$instance' --game-dir '$dir' ${PILOT_FLAGS:-} $* '$(basename "$routine")'" </dev/null | sed -u 's/\r$//'
}

# pilot_start [FLAGS]: a pilot that stays up between routines, holding the
# pad (tandem-pilot serve): start it before the game when the game only
# takes a pad it saw at launch. "pilot run" then goes through it, with these
# flags. It ends on "pilot stop", "stop", or 15 minutes without a routine.
pilot_start() {
  pilot_build
  remote "mkdir -p $pilot_dir"
  rsync -t "$pilot_bin" "$host:$pilot_dir/"
  remote "$session_env; cd $pilot_dir && nohup ./tandem-pilot serve --instance '$instance' --game-dir '$dir' ${PILOT_FLAGS:-} $* >serve.log 2>&1 & sleep 3; cat $pilot_dir/serve.log"
}

# The pilot of this instance, if one runs: asked to stop (it releases the
# pad), then killed.
pilot_stop() {
  # An instance's keys: let go of anything a pilot killed outright held.
  if [ "$instance" != main ] && [ -x "$pilot_bin" ]; then
    remote "$session_env; cd $pilot_dir 2>/dev/null && ./tandem-pilot release --instance '$instance' --game-dir '$dir' ${PILOT_FLAGS:-}" || true
  fi
  remote "p=\$(cat $pilot_dir/lock 2>/dev/null); [ -n \"\$p\" ] && [ \"\$(cat /proc/\$p/comm 2>/dev/null)\" = tandem-pilot ] || { echo 'no pilot runs'; exit 0; }; \
    kill \$p; for i in \$(seq 1 30); do [ -e /proc/\$p ] || { echo 'pilot stopped'; exit 0; }; sleep 0.1; done; kill -KILL \$p; echo 'pilot killed'"
}

# pilot_release: on an instance whose pilot is not running, let go of
# every key it may have left down on the game's display, saying only what
# was still down (a held W kept V walking off after each teleport of the
# next scenarios, pair-marker-distance 2026-12-22). Each test reset runs it.
pilot_release() {
  [ "$instance" != main ] || return 0
  local said
  said=$(remote "$session_env; cd $pilot_dir 2>/dev/null && [ -x tandem-pilot ] || exit 0; \
    p=\$(cat lock 2>/dev/null); [ -n \"\$p\" ] && [ \"\$(cat /proc/\$p/comm 2>/dev/null)\" = tandem-pilot ] && exit 0; \
    ./tandem-pilot release --instance '$instance' --game-dir '$dir' ${PILOT_FLAGS:-} 2>&1" 2>/dev/null) || true
  case $said in *'still down'*) echo "$said" ;; esac
}

pilot_status() {
  remote "$session_env; cd $pilot_dir 2>/dev/null || { echo 'no pilot was ever installed here'; exit 0; }; \
    p=\$(cat lock 2>/dev/null); if [ -n \"\$p\" ] && [ \"\$(cat /proc/\$p/comm 2>/dev/null)\" = tandem-pilot ]; then echo \"a pilot runs (pid \$p)\"; else echo 'no pilot runs'; fi; \
    ./tandem-pilot owner --instance '$instance' --game-dir '$dir' 2>&1; ./tandem-pilot state --game-dir '$dir' 2>&1; true"
}

# pilot_record NAME ROUTINE: a gameplay recording with no human (a session
# is needed: role host records alone): recordings/play/NAME.tplay.
pilot_record() {
  local name=${1:?pilot record NAME ROUTINE} status=0
  shift
  cmd "record start $name" >/dev/null
  pilot_run "$@" || status=$?
  cmd "record stop" >/dev/null
  sleep 1
  fetch_play "$name"
  return "$status"
}

# pilot_session NAME ROUTINE: a recorded host session with no human: the
# recording guest joins from here, out of sight, while the pilot plays the
# host's V: recordings/session/NAME.tsession.
pilot_session() {
  local name=${1:?pilot session NAME ROUTINE} status=0 address guest
  shift
  address=$(getent ahostsv4 "$host" | awk 'NR == 1 { print $1 }')
  mkdir -p recordings/session "$cache"
  build/linux/peer/tandem-peer join "$address:$port" --mode watch --name watcher \
    --record-session "recordings/session/$name.tsession" >"$cache/pilot-session.log" 2>&1 &
  guest=$!
  peer_started "$guest"
  for _ in $(seq 1 20); do
    grep -q 'recording the session' "$cache/pilot-session.log" && break
    sleep 0.5
  done
  if ! grep -q 'recording the session' "$cache/pilot-session.log"; then
    kill "$guest" 2>/dev/null || true
    echo "the recording guest did not join ($cache/pilot-session.log)" >&2
    exit 1
  fi
  cmd "ride hide" >/dev/null
  pilot_run "$@" || status=$?
  kill -INT "$guest" 2>/dev/null || true
  wait "$guest" 2>/dev/null || true
  cmd "ride show" >/dev/null
  grep 'session saved' "$cache/pilot-session.log" || echo "no session saved ($cache/pilot-session.log)" >&2
  return "$status"
}

pilot() {
  local what=${1:-}
  [ $# -gt 0 ] && shift
  case $what in
  build) pilot_build && echo "$pilot_bin" ;;
  check)
    pilot_build
    if [ $# -eq 0 ]; then set -- tools/pilot/routines/*.pilot; fi
    "$pilot_bin" check "$@"
    ;;
  dry)
    pilot_build
    "$pilot_bin" dry "$(pilot_routine "${1:?pilot dry ROUTINE}")"
    ;;
  run) pilot_run "$@" ;;
  start) pilot_start "$@" ;;
  record) pilot_record "$@" ;;
  session) pilot_session "$@" ;;
  stop) pilot_stop ;;
  status) pilot_status ;;
  pad)
    pilot_build
    remote "mkdir -p $pilot_dir"
    rsync -t "$pilot_bin" "$host:$pilot_dir/"
    ssh -tt "$host" "cd $pilot_dir && exec ./tandem-pilot pad --instance '$instance' ${PILOT_FLAGS:-} ${1:-10}" </dev/null | sed -u 's/\r$//'
    ;;
  *)
    echo "pilot: run ROUTINE [FLAGS] | record NAME ROUTINE | session NAME ROUTINE | dry ROUTINE | check [ROUTINE...] | start [FLAGS] | stop | status | pad [SECONDS] | build" >&2
    exit 2
    ;;
  esac
}

log() {
  remote "cd '$dir'; tail -n ${1:-40} \"\$(ls -t red4ext/logs/tandem-*.log | head -1)\""
}

# winedbg from the game's own Proton, run in the game's pressure-vessel
# namespaces (its wineserver and libraries); attaches, dumps, detaches.
# This game's process and wineserver (each game has its own), into
# $cache/re/bt.txt.
bt() {
  local file=$cache/re/bt.txt
  mkdir -p "$cache/re"
  {
    echo "$pids_fn"
    cat
  } <<'REMOTE' | remote 'bash -s' >"$file"
p=$(game_pids -f "^[A-Z]:.*Cyberpunk2077[.]exe" | head -1)
[ -n "$p" ] || { echo "no game" >&2; exit 1; }
w=$(dirname "$(readlink -f "/proc/$(game_pids -x wineserver | head -1)/exe")")
# The game's whole environment (its prefix, libraries, sync mode), in its
# namespaces and root: the same wineserver as the game.
env=()
while IFS= read -r -d "" kv; do
  case $kv in WINESERVERSOCKET=* | LD_PRELOAD=* | WINELOADERNOEXEC=*) ;; *) env+=("$kv") ;; esac
done <"/proc/$p/environ"
run() { timeout 120 nsenter --preserve-credentials -U -m -r -t "$p" /usr/bin/env -i "${env[@]}" WINEDEBUG=-all "$w/wine" winedbg "$@"; }
pid=$(run --command "info process" 2>/dev/null | awk '/Cyberpunk2077.exe/ {print $1}')
[ -n "$pid" ] || { echo "winedbg does not see the game" >&2; exit 1; }
printf 'attach 0x%s\nbt all\ndetach\nquit\n' "$pid" | run 2>&1 |
  grep -v "could not attach\|can.t debug several\|Either .detach"
REMOTE
  echo "$file: $(grep -c '^Backtracing' "$file") threads"
  grep -n ' in tandem ' "$file" | grep -v 'enet_\|Session::Poll\|Endpoint::Update\|NetThread\|stop_token\|_Invoke\|thread.cpp\|vector:' | head -20 || true
  bt_known "$file"
}

# Known crash sites (game 2.51) among a backtrace's game frames: the
# function's range in the exe (first, last byte, as offsets) and what it is
# (docs/research/engine/re.md §13.8, §13.98). Mapped from 2.50's through
# each function's address-library hash, its .pdata chunks merged; the crash
# handler's wait (no hash on 2.51) is inlined in the function that logs
# "Timed out flushing log" [2.51-offline].
bt_known() {
  awk '
    BEGIN {
      n = 0
      site(0x379f2b0, 0x379f5f8, "the game'\''s crash handler, waiting: this is a crash, not a deadlock (§13.8)")
      site(0x22e9bf0, 0x22ea2e7, "transform update of an expired entity (null + 0x2E0): the transform guard was off or missed it (§13.98)")
      site(0x22da930, 0x22daa30, "the transform job that passes an expired entity on (§13.98)")
      site(0x248f0b0, 0x248f11e, "AI workspot: the spot user'\''s end, its actor gone (§13.98)")
      site(0x248f430, 0x248f4ed, "AI workspot: its result to the actor'\''s motion planner, its actor gone (§13.98)")
      site(0x2786490, 0x2786a44, "population pooling: a registration whose entity stub was freed, a body deleted before it existed (§13.140)")
      site(0x238c450, 0x238c4c5, "dismemberment component told of a mask change after its own detach: the dismemberment guard was off (§13.142)")
    }
    function site(first, last, what) { lo[n] = first; hi[n] = last; name[n++] = what }
    /^Backtracing for thread/ { thread = $4 }
    / in cyberpunk2077 \(\+0x/ {
      match($0, /\(\+0x[0-9a-f]+\)/)
      at = strtonum("0x" substr($0, RSTART + 4, RLENGTH - 5))
      for (i = 0; i < n; i++)
        if (at >= lo[i] && at <= hi[i])
          printf "known crash site: thread %s, frame %s (+0x%x): %s\n", thread, $1 == "=>0" ? 0 : $1, at, name[i]
    }' "$1"
}

# This machine's address on the route to the game machine (for role join).
here() {
  local to='' i
  # The name may not resolve for a moment (getent answered nothing:
  # arms-guest's ensure join failed on "inet prefix is expected",
  # 2026-11-29): asked again, 5 s at most.
  for i in 1 2 3 4 5; do
    to=$(getent ahostsv4 "$host" | awk 'NR == 1 { print $1 }')
    [ -z "$to" ] || break
    sleep 1
  done
  [ -n "$to" ] || {
    echo "tools/game.sh: $host does not resolve" >&2
    return 1
  }
  ip -4 -o route get "$to" | awk '{ for (i = 1; i < NF; i++) if ($i == "src") print $(i + 1) }'
}

# Which tandem.ini the game reads: host | join [ADDRESS] | player (the
# player's own, kept aside as tandem.ini.player the first time we switch).
role() {
  local ini="$dir/red4ext/plugins/tandem/tandem.ini" text
  case ${1:-} in
  # log = debug: the scenarios read per-puppet, per-hit lines (log.hpp).
  # host_world = off: a guest keeps its own world and leaves in place; the
  # hostworld-* scenarios turn it on (ensure ROLE host_world=on).
  # The test Vs' names: a hosting game's V is Nova, a joining game's Rook.
  # test = on: a test game, whatever its saves (ensure ROLE saves=on keeps
  # it): test-only code runs (NewGameTest.reds); never in a player's game.
  host) text="role = host"$'\n'"port = $port"$'\nname = Nova\nlog = debug\nsaves = off\ntest = on\nhost_world = off\nping_tip = off\n' ;;
  # (off: the partner of two-game scenarios, which joins: Rook, as a
  # joining game; Nova, it was renamed "Nova (2)" in every session.)
  off) text="role = off"$'\n'"port = $port"$'\nname = Rook\nlog = debug\nsaves = off\ntest = on\nhost_world = off\nping_tip = off\n' ;;
  join)
    local address=${2:-}
    [ -n "$address" ] || address=$(here)
    text="role = join"$'\n'"address = $address"$'\n'"port = $port"$'\nname = Rook\nlog = debug\nsaves = off\ntest = on\nhost_world = off\nping_tip = off\n'
    ;;
  player)
    # Testing is over: no pilot, no pad left behind.
    pilot_stop >/dev/null 2>&1 || true
    remote "[ -e '$ini.player' ] && mv '$ini.player' '$ini'; head -1 '$ini'"
    return
    ;;
  "")
    remote "head -2 '$ini'"
    return
    ;;
  *)
    echo "role: host | join [ADDRESS] | off | player" >&2
    exit 1
    ;;
  esac
  # Extra keys for a test (ensure ROLE KEY=VALUE...): one per line. A value
  # may hold spaces (an `exception` line): the keys come one per line, never
  # split at spaces (story-exception-stale's line was cut to its first word,
  # 2026-12-21).
  local extra
  while IFS= read -r extra; do
    [ -z "$extra" ] || text+="${extra%%=*} = ${extra#*=}"$'\n'
  done <<<"${ini_extra:-}"
  printf '%s' "$text" | remote "[ -e '$ini.player' ] || cp '$ini' '$ini.player'; cat > '$ini'"
  echo "role: ${text%%$'\n'*}"
}

# What is deployed: a hash of the DLL, scripts, tweaks and the exception file
# (read at the plugin's load) (local side).
stamp() { cat build/windows/plugin/tandem.dll scripts/tandem/*.reds tweaks/tandem/*.tweak dist/exceptions.txt | sha256sum | cut -c1-16; }

# The running game loaded the DLL that is deployed now: its log's
# "tandem BUILD loaded" names a build the deployed tandem.dll holds (its
# build string, NUL-ended). A DLL put into a running instance by hand
# (tools/remote.sh, tools/build.sh) is not loaded until a restart, and the
# stamps said nothing changed: pilot-street ran on 0a54512 after a
# ca970c8f build (2026-12-21). No such line (a log cut short): as loaded.
dll_loaded() {
  local loaded
  loaded=$(remote "cd '$dir'; f=\$(ls -t red4ext/logs/tandem-*.log 2>/dev/null | head -1); \
    [ -n \"\$f\" ] && sed -n 's/.*\] tandem \([^ ]*\) loaded (protocol.*/\1/p' \"\$f\" | head -1" || true)
  loaded=${loaded%$'\r'}
  [ -n "$loaded" ] || return 0
  # Its printable runs, one a line (NUL ends the build string): one that
  # ends with the build, nothing of a build's own characters before it.
  if remote "LC_ALL=C tr -c '\\40-\\176' '\\n' < '$dir/red4ext/plugins/tandem/tandem.dll' | grep -F -- '$loaded' || true" |
    awk -v b="$loaded" 'length($0) >= length(b) && substr($0, length($0) - length(b) + 1) == b &&
      (length($0) == length(b) || substr($0, length($0) - length(b), 1) !~ /[0-9A-Za-z.+_-]/) { f = 1 }
      END { exit !f }'; then
    return 0
  fi
  echo "game: it runs tandem $loaded, the deployed tandem.dll is another build: restarting"
  return 1
}

# The save the game plays: the one in place at its load (tools/saves.sh now),
# noted with the log it plays in, for tools/scenario.sh ("# save: NAME").
note_save() {
  [ "${TANDEM_USE_SAVES:-0}" = 1 ] && [ "$instance" != main ] || return 0
  remote "cd '$dir'; now=\$(head -1 '$mark/run/save-now' 2>/dev/null || echo own); \
    echo \"\$now \$(ls -t red4ext/logs/tandem-*.log | head -1)\" >'$mark/run/save-loaded'"
}
# saves_end: the instance's own saves in their folder again, and a game that
# still plays one of the library's stopped: the next start plays its own V,
# whoever makes it.
saves_end() {
  [ "$instance" != main ] || return 0
  TANDEM_INSTANCE=$instance GAME_DIR=$dir tools/saves.sh back || return 1
  local loaded log
  read -r loaded log < <(remote "cat '$mark/run/save-loaded' 2>/dev/null; echo own -" | head -1) || true
  [ "$loaded" != own ] && running && [ "$log" = "$(remote "cd '$dir'; ls -t red4ext/logs/tandem-*.log | head -1")" ] || return 0
  echo "saves: $instance still plays $loaded: stopped, its next start plays its own save"
  stop || return 1
  remote "echo own - >'$mark/run/save-loaded'"
}
# load_save: the save in place now, loaded in the running game: out to the main
# menu and the game's own Continue (its newest), by commands (about 30 s; a
# start is 105 s, median). Any step not done: status 1, the caller starts the
# game anew.
load_save() {
  [ "$instance" != main ] || {
    echo "load-save: never on the Steam game" >&2
    return 1
  }
  healthy || return 1
  local log from saves='' i one role
  log=$(remote "cd '$dir'; ls -t red4ext/logs/tandem-*.log | head -1")
  lines() { remote "wc -l <'$dir/$log'"; }
  # line PATTERN SECS: the last such line since $from, waited for.
  line() {
    remote "cd '$dir'; for i in \$(seq 1 $(($2 * 4))); do l=\$(tail -n +$((from + 1)) '$log' | grep -E '$1' | tail -1); \
      [ -z \"\$l\" ] || { echo \"\$l\"; exit 0; }; sleep 0.25; done; exit 1"
  }
  from=$(lines)
  cmd exit menu anyway >/dev/null || return 1
  saves=$(line 'campaign: reading the metadata of [0-9]+ save' 40) || {
    echo "load-save: no main menu" >&2
    return 1
  }
  # 2.51 closes its first menu for the title screen, whose Space opens it again
  # (tools/scenario.sh menu_up).
  line 'coop: main menu closed' 10 >/dev/null || true
  one=''
  for i in 1 2 3 4 5 6; do
    if echo 'coop status' | remote "$cmd_fn cd '$dir' && tandem_cmd 100"; then
      one=1
      break
    fi
    keys 57
    sleep 3
  done
  [ -n "$one" ] || {
    echo "load-save: the main menu took no command" >&2
    return 1
  }
  # A library save is alone in its folder: any other count is a list the game
  # read before it was put there.
  saves=$(line 'campaign: reading the metadata of [0-9]+ save' 5) || true
  if [ "$(remote "cat '$mark/run/save-now' 2>/dev/null | head -1")" != '' ] && [[ $saves != *' of 1 save'* ]]; then
    echo "load-save: the game does not see the one save put there (${saves##*campaign: })" >&2
    return 1
  fi
  from=$(lines)
  cmd coop continue >/dev/null || return 1
  line 'system attached' 20 >/dev/null || {
    echo "load-save: Continue loaded nothing" >&2
    return 1
  }
  i=0
  until line 'script\] playing' 8 >/dev/null; do
    keys 57
    i=$((i + 1))
    [ "$i" -le 20 ] || {
      echo "load-save: the save did not finish loading" >&2
      return 1
    }
  done
  role=$(remote "sed -n 's/^role *= *//p' '$dir/red4ext/plugins/tandem/tandem.ini'")
  case $role in
  host | join)
    line 'session: starting as' 30 >/dev/null || {
      echo "load-save: no session started after it" >&2
      return 1
    }
    ;;
  esac
  note_save
  echo "save loaded in the running game: $(remote "cut -d' ' -f1 '$mark/run/save-loaded'")"
}

# why_start STARTED WANT PORT-CHANGED DLL: why ensure starts the game (a third
# of the game time of 2026-12-24 to 26 was starts, and nothing said why); the
# first reason that holds. A sweep counts them ("== starts").
why_start() {
  local was=${1#* } tweaks
  running || {
    echo "no game runs"
    return
  }
  healthy 2>/dev/null || {
    echo "the game does not play"
    return
  }
  [ -n "$1" ] || {
    echo "the game is spent, or not ours"
    return
  }
  if [ "${was%%,*}" != "${2%%,*}" ]; then
    echo "the role: ${was%%,*} -> ${2%%,*}"
  elif [ "$was" != "$2" ]; then
    echo "the tandem.ini keys: $was -> $2"
  elif [ -n "$3" ]; then
    echo "the port"
  elif [ "$(remote "cat '$dir/red4ext/plugins/tandem/.started-dll' 2>/dev/null" || true)" != "$4" ]; then
    echo "another DLL"
  else
    tweaks=$(cat tweaks/tandem/*.tweak | sha256sum | cut -c1-16)
    if [ "$(remote "cat '$dir/red4ext/plugins/tandem/.started-tweaks' 2>/dev/null" || true)" != "$tweaks" ]; then
      echo "other tweaks"
    elif [ "${1%% *}" != "$(stamp)" ]; then
      echo "other scripts, not reloaded in the running game"
    else
      echo "it runs an older DLL than the deployed one"
    fi
  fi
}

# A running game with this build and this role, restarting only when needed:
#   ensure host|join  deploy if the build changed; reload scripts when only
#                     scripts did (RedHotTools); restart when the DLL, the
#                     tweaks or the role changed, or the game is not playing.
#   ensure ROLE KEY=VALUE...  the same with these keys in tandem.ini (the
#                     plugin reads it at start: other keys mean a restart).
ensure() {
  local role_name=$1 want started now
  shift
  # One key a line (role: a value may hold spaces).
  ini_extra=$(printf '%s\n' "$@")
  # Golden traces (TANDEM_GOLDEN=1, docs/architecture/recordings.md): a key
  # of its own, so the game restarts into it and out of it.
  [ "${TANDEM_GOLDEN:-0}" = 0 ] || ini_extra="${ini_extra:+$ini_extra$'\n'}golden=on"
  # The role and its extra keys, as one word.
  want="$role_name${ini_extra:+,${ini_extra//$'\n'/,}}"
  # Load Begone is a key of its own too: a game with it is no game without
  # (INSTANCE_LOADBEGONE=1, tools/instance.sh).
  [ "$instance" = main ] || [ "${INSTANCE_LOADBEGONE:-}" != 1 ] || want="$want,loadbegone=on"
  now=$(stamp)
  started=$(remote "cat '$dir/red4ext/plugins/tandem/.started' 2>/dev/null" || true)
  local before=$started
  local current_role
  # Not installed yet: the first deploy brings tandem and its tandem.ini.
  remote "[ -e '$dir/red4ext/plugins/tandem/tandem.ini' ]" || {
    back_in
    remote "[ -e '$dir/red4ext/plugins/tandem/tandem.ini' ]" || deploy
  }
  current_role=$(remote "sed -n 's/^role *= *//p' '$dir/red4ext/plugins/tandem/tandem.ini'")
  # The port too: an ini set by hand (tools/instance.sh role) hosted on
  # another port than this game's, and no mock player could join.
  local current_port restart_for_port=''
  current_port=$(remote "sed -n 's/^port *= *//p' '$dir/red4ext/plugins/tandem/tandem.ini'")
  [ "$current_port" = "$port" ] || restart_for_port=1
  if [ "$current_role" != "$role_name" ] || [ "${started#* }" != "$want" ] || [ -n "$restart_for_port" ]; then
    role "$role_name" >/dev/null
    [ -z "$restart_for_port" ] || started=''
  fi
  if [ "$started" = "$now $want" ] && running && healthy && dll_loaded; then
    echo "game: running this build as $want"
    return
  fi
  # Only scripts changed, same DLL, tweaks and role: hot reload.
  local dll
  dll=$(sha256sum build/windows/plugin/tandem.dll | cut -c1-16)
  if running && healthy && dll_loaded && [ "${started#* }" = "$want" ] &&
    [ "$(remote "cat '$dir/red4ext/plugins/tandem/.started-dll' 2>/dev/null" || true)" = "$dll" ] &&
    [ "$(remote "cat '$dir/red4ext/plugins/tandem/.started-tweaks' 2>/dev/null" || true)" = "$(cat tweaks/tandem/*.tweak | sha256sum | cut -c1-16)" ]; then
    deploy
    if reload 2>/dev/null; then
      remote "echo '$now $want' > '$dir/red4ext/plugins/tandem/.started'"
      return
    fi
  fi
  echo "game: starting: $(why_start "$before" "$want" "$restart_for_port" "$dll")"
  deploy
  start
  remote "cd '$dir/red4ext/plugins/tandem'; echo '$now $want' > .started; echo '$dll' > .started-dll; \
    echo '$(cat tweaks/tandem/*.tweak | sha256sum | cut -c1-16)' > .started-tweaks"
  # The save loads as the player left it (in a car, mid-mission, wanted...).
  test_reset || echo "the game is not in its test state" >&2
}

# One known state for a test (scripts/tandem/TestReset.reds): V on foot,
# up, healed, at the test field, the tests' leftovers gone. Prints the
# game's answer; fails unless it is "ready".
test_reset() {
  local before line
  pilot_release
  before=$(remote "cd '$dir'; grep -cE 'test reset: (ready|failed)' \"\$(ls -t red4ext/logs/tandem-*.log | head -1)\"" || true)
  cmd test reset >/dev/null
  # (Looked for every 0.2 s on the game machine: taken as it comes.)
  line=$(remote "cd '$dir'; f=\$(ls -t red4ext/logs/tandem-*.log | head -1); for i in \$(seq 1 225); do \
    if [ \"\$(grep -cE 'test reset: (ready|failed)' \"\$f\")\" -gt ${before:-0} ]; then \
    grep -E 'test reset: (ready|failed)' \"\$f\" | tail -1; exit 0; fi; sleep 0.2; done; exit 1") || {
    echo "test reset: no answer within 45 s" >&2
    return 1
  }
  echo "${line#*] }"
  case $line in *'test reset: ready'*)
    skip_choices || return 1
    # A run with the parts guard at work on every body (engine/partsguard.hpp).
    [ -z "${TANDEM_PARTS_STRETCH:-}" ] || cmd test parts stretch "$TANDEM_PARTS_STRETCH" >/dev/null
    return 0
    ;;
  esac
  return 1
}

# A dialogue's choices on screen after the reset (the save may load on a
# call that waits for one, its quest holding the save and a holocall up):
# ChoiceApply (F, key code 33, the same on AZERTY) picks the first option,
# until none is up, 20 at most. In memory only: the tests write no save.
# A pick that opened a menu (a vendor's, a ripperdoc's) is closed with
# Escape and the reset fails: the world stands still under a menu, and
# Viktor's first option, his ripperdoc's, opened again at each pick kept a
# partner paused through its next join (pair-listen-romance, 2026-12-21).
# Still up after 20 picks: failed too (a hub whose first option leads back
# to it).
skip_choices() {
  local i before n answer
  for i in $(seq 1 20); do
    before=$(remote "cd '$dir'; grep -c 'test choice: ' \"\$(ls -t red4ext/logs/tandem-*.log | head -1)\"" || true)
    cmd test choice >/dev/null
    answer=$(remote "cd '$dir'; f=\$(ls -t red4ext/logs/tandem-*.log | head -1); for i in \$(seq 1 50); do \
      if [ \"\$(grep -c 'test choice: ' \"\$f\")\" -gt ${before:-0} ]; then \
      grep -o 'test choice: .*' \"\$f\" | tail -1; exit 0; fi; sleep 0.1; done; echo 'test choice: 0 hub(s) up, no call'") ||
      answer='test choice: 0 hub(s) up, no call'
    n=$(echo "$answer" | grep -o '[0-9]*' | head -1)
    if [[ $answer == *', a menu open'* ]]; then
      # Escape only for a menu `test choice` saw, once; then asked again.
      keys 1
      sleep 1
      local after
      cmd test choice >/dev/null
      sleep 1
      after=$(remote "cd '$dir'; grep -o 'test choice: .*' \"\$(ls -t red4ext/logs/tandem-*.log | head -1)\" | tail -1" || true)
      if [[ $after == *', a menu open'* ]]; then
        echo "test reset: failed (a menu is open over the world after $((i - 1)) pick(s): still open after Escape)" >&2
      else
        echo "test reset: failed (a menu was open over the world after $((i - 1)) pick(s): closed with Escape)" >&2
      fi
      return 1
    fi
    if [ "${n:-0}" -gt 0 ]; then
      echo "test reset: a dialogue choice is up: ChoiceApply ($i)"
      keys 33
    elif [[ $answer == *'a call up'* ]]; then
      echo "test reset: a call is up: waiting for its end ($i)"
    else
      return 0
    fi
    sleep 3
  done
  echo "test reset: failed (a dialogue choice still up after 20 picks)" >&2
  return 1
}

# TANDEM_PREBUILT=1: install the DLL already in build/ (tools/remote.sh
# built it on the game machine) instead of building it here.
# Into this game's folder. Beside another game (TANDEM_PARALLEL): one deploy
# at a time (a build, scripts:check's copy of the game's scripts).
# An instance whose tandem a test took out and never put back
# (tools/no-tandem-check.sh killed): stopped, and tandem put back.
back_in() {
  [ "$instance" != main ] || return 0
  # (Its reader's DLL, beside tandem's, went with no deploy.)
  remote "rm -f '$dir/red4ext/plugins/tandem/tandem_reader.dll'; [ -d '${dir%/game}/without-tandem' ]" || return 0
  echo "tandem was taken out of $instance by a test: put back first" >&2
  tools/instance.sh stop "$instance" >&2 || true
  tools/instance.sh with "$instance" >&2
}

deploy() {
  back_in
  if [ -n "${TANDEM_PARALLEL:-}" ]; then
    mkdir -p .cache
    exec 8>.cache/deploy.lock
    flock 8
  fi
  if [ -n "${TANDEM_PREBUILT:-}" ]; then
    # A DLL built before the last change of its natives (plugin, core, the
    # *Natives.reds): RED4ext refuses every script it names and closes the
    # game (a rerun deployed new natives on an old DLL, 2026-11-21).
    local built changed
    built=$(stat -c %Y build/windows/plugin/tandem.dll 2>/dev/null || echo 0)
    changed=$(git log -1 --format=%ct -- plugin core scripts/tandem/*Natives.reds 2>/dev/null || echo 0)
    if [ "$built" -lt "$changed" ]; then
      echo "the DLL predates the last change of its natives ($(git log -1 --format='%h %s' -- plugin core scripts/tandem/*Natives.reds | cut -c1-80)): build first" >&2
      [ -z "${TANDEM_PARALLEL:-}" ] || flock -u 8
      return 1
    fi
    GAME_DIR=$dir task deploy:files >/dev/null
  else
    GAME_DIR=$dir task deploy >/dev/null
  fi
  [ -z "${TANDEM_PARALLEL:-}" ] || flock -u 8
}

# Which game this is, for tools/scenario.sh and tools/sweep.sh (eval).
where() {
  printf '%s=%q\n' instance "$instance" dir "$dir" port "$port" cache "$cache" mark "$mark" pids_fn "$pids_fn" run_log "$run_log" cmd_fn "$cmd_fn"
}

# The newest run's log, its files oldest first: a log of 10 MB rotates
# (tandem-STAMP.N.log older, tandem-STAMP.log the newest), and a churn
# filled one in minutes (instance c 2026-12-23: its "playing" line in the
# oldest file, healthy looked at the newest alone and the harness stopped a
# living game): run_log, for the remote shell in the game's directory, writes
# them all. (That shell is zsh: a glob that matches nothing cancels its
# command, and $files is one word. A list of them, given to cat, was empty
# rotated or not, and log_healthy said no of every living game.)
run_log='run_log() { local f r; f=$(ls -t red4ext/logs/tandem-*.log 2>/dev/null | head -1); [ -n "$f" ] || return 1; r=${f##*/}; r=${r%.log}; r=${r%.[0-9]*}; find red4ext/logs -maxdepth 1 \( -name "$r.log" -o -name "$r.[0-9]*.log" \) -printf "%T@ %p\n" | sort -n | cut -d" " -f2- | tr "\n" "\0" | xargs -0 cat; }; '

# What the run's log says: the game plays and its game thread ticks (no
# watchdog line since the last "back", see plugin/src/runtime.hpp).
log_healthy() {
  remote "$run_log cd '$dir'; last=\$(run_log | grep 'watchdog:' | tail -1); \
    case \"\$last\" in *silent*|*paused*) exit 1 ;; esac; run_log | grep 'script. playing' >/dev/null"
}

# The game takes a command (test query world) within 10 s: alive, whatever
# its log says (a solo game is quiet for a minute at a time). One not taken
# is removed, never left for a later start to take.
answers() {
  running || return 1
  echo 'test query world' | remote "$cmd_fn cd '$dir' && tandem_cmd 200 new || { rm -f red4ext/plugins/tandem/tandem.cmd; exit 1; }"
}

# The game runs and plays: its log says so, or else it takes a command.
healthy() {
  running || return 1
  log_healthy && return 0
  answers || return 1
  echo "game.sh: its log says it does not tick, yet it took a command: alive" >&2
}

# A game that takes no command, dead or frozen: what it left, kept before
# anything stops it, one folder per crash in
# ~/.cache/tandem/crash-evidence/TIME-INSTANCE (game memory: never in git).
# record-drain's game (2026-12-24 05:34) died at once, no watchdog line said
# so, and it was stopped as one that plays: its dump was found by hand.
crash_home=${XDG_CACHE_HOME:-$HOME/.cache}/tandem/crash-evidence
# The engine's own dumps, a folder each (Cyberpunk2077-DATE-TIME-PID-TID).
if [ "$instance" != main ]; then
  report_queue=$mark/compatdata
else
  report_queue=$(dirname "$(dirname "$dir")")/compatdata/1091500
fi
report_queue+=/pfx/drive_c/users/steamuser/AppData/Local/REDEngine/ReportQueue
remote_for() { timeout "$1" ssh "${ssh_mux[@]}" "$host" "$2" </dev/null; }
# dumps_since EPOCH: the names of those written since, oldest first.
dumps_since() { remote_for 20 "find '$report_queue' -mindepth 1 -maxdepth 1 -type d -newermt '@$1' -printf '%f\n' 2>/dev/null | sort" || true; }
dump_folder() { # NAME: where it is kept here
  local at
  at=$(sed -nE 's/^Cyberpunk2077-([0-9]{8})-([0-9]{6})-.*/\1-\2/p' <<<"$1")
  echo "$crash_home/${at:-$1}-$instance"
}
# Nothing here removes any: a person does, told the size once it is large.
crash_size() {
  local mb
  [ -d "$crash_home" ] || return 0
  mb=$(du -sm "$crash_home" 2>/dev/null | cut -f1)
  [ "${mb:-0}" -lt "${CRASH_WARN_MB:-500}" ] ||
    echo "WARNING: $crash_home holds $mb MB in $(find "$crash_home" -mindepth 1 -maxdepth 1 -type d | wc -l) folders: remove those no longer needed"
}
# (Not the save and its picture the engine puts beside it; nothing over 20 MB.)
dump_fetch() { # NAME: into its folder, once
  local to
  to=$(dump_folder "$1")
  [ ! -s "$to/stacktrace.txt" ] || return 0
  mkdir -p "$to"
  remote_for 60 "cd '$report_queue/$1' && find . -type f -size -20M ! -name sav.dat ! -name screenshot.png ! -name 'metadata.*' -print0 | tar -cf - --null -T -" 2>/dev/null | tar -xf - -C "$to" 2>/dev/null || true
}
# crash-dumps EPOCH: each dump written since, fetched, a line each (the end
# of a sweep: a crash the scenario's own verdict does not tell).
crash_dumps() {
  local name to
  while read -r name; do
    [ -n "$name" ] || continue
    dump_fetch "$name"
    to=$(dump_folder "$name")
    echo "$instance $name: $(grep -m1 -aE '^Expression: ' "$to/stacktrace.txt" 2>/dev/null | tr -d '\r' || echo 'not fetched'): $to"
  done < <(dumps_since "${1:?crash-dumps EPOCH}")
  crash_size >&2
}
# crash-evidence [quiet]: status 1, nothing kept, when the game takes a
# command, or none was running and it left no dump. quiet (stop): one in a
# menu or on a loading screen neither. Once for each run of the game.
evidence() {
  local quiet=${1:-} alive='' owner since names name='' out='' playing=0 last said='' stacks=0
  if running; then
    ! answers || return 1
    alive=1
  fi
  # (This run: its pid and start, and when it was noted: own.)
  read -r since owner < <(remote_for 20 "[ -s $pilot_dir/game.owner ] && echo \"\$(stat -c %Y $pilot_dir/game.owner) \$(tr ' ' - <$pilot_dir/game.owner)\"" || true) || true
  names=$(dumps_since "${since:-$(($(date +%s) - 600))}")
  name=$(tail -1 <<<"$names")
  [ -n "$alive$owner$name" ] || return 1
  # (Stopped since, and its dump kept: not this one's.)
  [ -n "$alive$owner" ] || [ ! -s "$(dump_folder "$name")/summary.txt" ] || return 1
  if [ -n "$owner" ] && [ "$(cut -d' ' -f1 "$cache/crash-evidence.last" 2>/dev/null)" = "$owner" ]; then
    out=$(cut -d' ' -f2- "$cache/crash-evidence.last")
    echo "crash-evidence: $out"
    echo "kept already: $(sed -n 1p "$out/summary.txt" 2>/dev/null)"
    return 0
  fi
  local tail
  tail=$(remote_for 30 "$run_log cd '$dir'; run_log | tail -300" 2>/dev/null || true)
  # (It plays by its log, or 300 lines say neither; not on a loading screen.)
  playing=$(awk 'BEGIN { p = 2 } /\[script\] playing/ { p = 1; s = 0 } /revive: our V dies: death screen|\[script\] main menu world: not a game/ { p = 0 }
    /watchdog: game thread paused/ { s = 1 } /watchdog: game thread (back|silent)/ { s = 0 }
    END { if (p == 2) p = NR >= 300; print p && !s ? 1 : 0 }' <<<"$tail")
  [ -z "$quiet" ] || [ "$playing" = 1 ] || [ -n "$name" ] || return 1
  if [ -n "$name" ]; then out=$(dump_folder "$name"); else out=$crash_home/$(date +%Y%m%d-%H%M%S)-$instance; fi
  mkdir -p "$out" "$cache"
  printf '%s\n' "$tail" >"$out/log-tail.txt"
  while read -r name; do [ -z "$name" ] || dump_fetch "$name"; done <<<"$names"
  # The process, and what each of its threads used in 2 s.
  {
    echo "$pids_fn"
    cat <<'REMOTE'
date '+%F %T'
p=$(game_pids -f "^[A-Z]:.*Cyberpunk2077[.]exe" | head -1)
if [ -z "$p" ]; then
  echo "process: gone"
else
  echo "process: $p, $(ps -o stat=,etime=,pcpu=,rss= -p "$p" | tr -s " ")"
  ticks() { for t in /proc/"$p"/task/*; do printf '%s %s %s\n' "${t##*/}" "$(sed 's/.*) //' "$t/stat" 2>/dev/null | awk '{ print $12 + $13, $1 }')" "$(tr ' ' _ <"$t/comm" 2>/dev/null)"; done; }
  a=$(ticks)
  sleep 2
  printf '%s\n--\n%s\n' "$a" "$(ticks)" | awk '$1 == "--" { b = 1; next } !b { was[$1] = $2; next } { d = $2 - was[$1]; all += d; print d, $1, $3, $4 }
    END { print all + 0, "all threads" }' | sort -k1,1nr | sed 's/^/cpu ticks in 2 s, thread, state, name: /' | head -60
fi
[ -z "$(game_pids -f "[C]rashReporter.exe")" ] || echo "CrashReporter.exe runs"
uptime
free -m | sed -n 2p
REMOTE
  } | timeout 40 ssh "${ssh_mux[@]}" "$host" 'bash -s' >"$out/process.txt" 2>&1 || true
  remote_for 20 "journalctl -k -n 120 --no-pager 2>/dev/null || dmesg | tail -120" >"$out/kernel.txt" 2>&1 || true
  remote_for 20 "cat '$dir/red4ext/plugins/tandem/stall.log'" >"$out/stall.log" 2>/dev/null || true
  remote_for 20 "cd '$dir'; grep -a '\\[crash\\]' \"\$(ls -t red4ext/logs/redgraph-*.log | head -1)\"" >"$out/redgraph.txt" 2>/dev/null || true
  # (A nested call each: a time limit takes a program, not a function.)
  local self=(env TANDEM_INSTANCE="$instance" GAME_DIR="$dir" TANDEM_GAME_PORT="$port" timeout -k 5)
  if [ -n "$alive" ]; then
    "${self[@]}" 25 tools/game.sh shot crash-evidence </dev/null >/dev/null 2>&1 && cp "$shots/crash-evidence.png" "$out/screen.png" || true
    if [ "$playing" = 1 ] || [ -n "$names" ]; then
      rm -f "$cache/re/bt.txt"
      "${self[@]}" "${CRASH_BT_SECONDS:-150}" tools/game.sh bt </dev/null >/dev/null 2>&1 || said='backtrace not whole'
      cp "$cache/re/bt.txt" "$out/bt.txt" 2>/dev/null || true
    fi
  fi
  find "$out" -maxdepth 1 -type f -empty -delete
  last=$(tail -1 <<<"$tail" | cut -c1-160)
  [ ! -s "$out/bt.txt" ] || stacks=$(grep -c '^Backtracing' "$out/bt.txt" || true)
  {
    echo "$instance: $(grep -m1 '^process: ' "$out/process.txt" || echo 'process: not read')$(sed -n 's/^cpu ticks in 2 s, thread, state, name: \([0-9]*\) all threads$/, \1 ticks in 2 s/p' "$out/process.txt")${said:+, $said}"
    echo "dumps: $(tr '\n' ' ' <<<"${names:-none}")$(grep -m1 -aE '^Expression: ' "$out/stacktrace.txt" 2>/dev/null | tr -d '\r')"
    echo "backtrace: $stacks threads; last log line: $last"
  } >"$out/summary.txt"
  [ -z "$owner" ] || echo "$owner $out" >"$cache/crash-evidence.last"
  echo "crash-evidence: $out"
  cat "$out/summary.txt"
  crash_size
}

case ${1:-} in
start) start ;;
stop) stop ;;
load-save) load_save ;;
saves-end) saves_end ;;
crash-evidence) evidence || exit $? ;;
crash-dumps) crash_dumps "${2:-}" ;;
launches) launches "${2:-5}" ;;
threads) threads ;;
engine) engine ;;
degraded)
  shift
  degraded "$@"
  ;;
shot) shot "${2:-}" ;;
key)
  shift
  keys "$@"
  ;;
hold)
  shift
  hold "$@"
  ;;
wheel)
  shift
  wheel "$@"
  ;;
log) log "${2:-}" ;;
bt) bt ;;
role)
  shift
  role "$@"
  ;;
ensure)
  shift
  ensure "${@:?host or join}"
  ;;
healthy) healthy && echo healthy ;;
test-reset) test_reset ;;
reload) reload ;;
fetch-play) fetch_play "${2:-}" ;;
fetch-recordings)
  shift
  fetch_recordings "$@"
  ;;
fetch-observer) fetch_observer ;;
golden-list) golden_list ;;
fetch-golden)
  shift
  fetch_golden "$@"
  ;;
fetch-runs)
  shift
  fetch_runs "$@"
  ;;
peer)
  shift
  peer "$@"
  ;;
pilot)
  shift
  pilot "$@"
  ;;
cmd)
  shift
  cmd "$@"
  ;;
where) where ;;
*)
  sed -n '2,21p' "$0" >&2
  exit 2
  ;;
esac
