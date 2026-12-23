#!/usr/bin/env bash
# The trailer's shoot on two instances (tools/showcase/shots.txt): instance
# a hosts (Nova), instance c joins (Rook). Only with the user's go-ahead for
# the games (AGENTS.md, "The game machine"); our own instances only.
#
#   tools/showcase/shoot.sh prep          both instances stopped, the shoot's
#                                         settings written (record.sh prep)
#   tools/showcase/shoot.sh SHOT [TAKE]   one shot (tools/showcase/shots/SHOT.sh)
#                                         set up, recorded, its clips fetched
#   tools/showcase/shoot.sh all           every shot of the cut, in order
#   tools/showcase/shoot.sh done          the instances back to the tests'
#                                         settings (720p, 30 fps, no sound)
#
# The instances start headless at 1920x1080 and 60 fps, each with its own
# null sink (the sound recorded is its game's alone). SHOWCASE_SIZE and
# SHOWCASE_FPS lower both when two games at 1080p60 do not keep up
# (tools/instance.sh stats NAME: the frame rate each holds).
set -euo pipefail
cd "$(dirname "$0")/../.."
host_instance=${SHOWCASE_HOST:-a}
partner_instance=${SHOWCASE_PARTNER:-c}
size=${SHOWCASE_SIZE:-1920x1080}
fps=${SHOWCASE_FPS:-60}
export INSTANCE_DISPLAY=headless INSTANCE_SIZE=$size INSTANCE_FPS=$fps INSTANCE_SOUND=null
export SHOWCASE_SIZE=$size SHOWCASE_FPS=$fps

stop_both() {
  local name
  for name in "$host_instance" "$partner_instance"; do
    TANDEM_INSTANCE=$name tools/game.sh stop || true
  done
}

case ${1:-} in
prep)
  stop_both
  tools/showcase/record.sh prep "$host_instance" "$partner_instance"
  ;;
done)
  stop_both
  for name in "$host_instance" "$partner_instance"; do
    INSTANCE_SIZE=1280x720 INSTANCE_TEXTURES=Low INSTANCE_VOLUME=0 tools/instance.sh settings "$name"
  done
  ;;
all)
  for shot in arrive ride call optics hackpair hackfight fight revive gunfight; do
    "$0" "$shot" "${2:-1}" || echo "shoot: $shot failed, the next one"
  done
  ;;
'' | -h | --help)
  sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'
  ;;
*)
  [ -f "tools/showcase/shots/$1.sh" ] || {
    echo "no shot $1 (tools/showcase/shots)" >&2
    exit 1
  }
  SHOWCASE_TAKE=${2:-1} TANDEM_INSTANCE=$host_instance TANDEM_PARTNER=$partner_instance \
    TANDEM_SCENARIO_DIR=tools/showcase/shots tools/scenario.sh "$1"
  ;;
esac
