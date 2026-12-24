#!/usr/bin/env bash
# The trailer's recorder: one instance's own gamescope picture and its own
# sound, nothing of the desktop (tools/showcase/shots.txt, "Recording").
#
#   tools/showcase/record.sh desktop            the graphical session as it is
#                                               now (its Wayland display, Sway's
#                                               socket), read from the sockets
#   tools/showcase/record.sh prep NAME...       the shoot's settings in these
#                                               instances (stopped): 1920x1080,
#                                               textures High, English, sound
#                                               on, the game's music and radio off
#   tools/showcase/record.sh check NAME         what start would record from: the
#                                               gamescope stream, the sound sink,
#                                               the encoder
#   tools/showcase/record.sh start NAME CLIP    record NAME into CLIP (in the
#                                               background, on the game machine)
#   tools/showcase/record.sh stop NAME          end it (the file closed cleanly)
#   tools/showcase/record.sh fetch NAME CLIP    copy CLIP here:
#                                               .cache/showcase/clips/CLIP.mkv
#
# The picture: gamescope (nixpkgs, built with PipeWire) offers its screen
# as a PipeWire video node; GStreamer's pipewiresrc reads that node, so a
# headless instance (INSTANCE_DISPLAY=headless, no window anywhere) records
# the same as a nested one and nothing else of the desktop can get in. The
# sound: the instance's own null sink (INSTANCE_SOUND=null: tandem-NAME),
# its monitor. Both in one pipeline (one clock): H.264 (VA-API on the GPU,
# else x264 on the CPU) and FLAC in Matroska, the master the edit cuts.
#
# Environment: GAME_HOST (anya), SHOWCASE_ENCODER va | x264 (va),
# SHOWCASE_QP (16: near lossless, about 80 Mbit/s at 1080p60),
# SHOWCASE_FPS (60), SHOWCASE_SIZE (1920x1080), SHOWCASE_TEXTURES (High).
# shellcheck disable=SC2016,SC2029 # scripts written here for the game machine
set -euo pipefail
cd "$(dirname "$0")/../.."

host=${GAME_HOST:-anya}
verb=${1:-}
shift || true

remote() { ssh "$host" "$@"; }
# A script and its arguments, run by bash on the game machine (each word
# quoted: a settings path holds spaces).
rrun() {
  local script=$1
  shift
  # shellcheck disable=SC2029 # quoted here for the other side on purpose
  ssh "$host" "$(printf '%q ' bash -c "$script" _ "$@")"
}

# The instance's folder (its game is DIR/game).
instance_dir() {
  local game
  game=$(tools/instance.sh dir "$1") || exit 1
  echo "${game%/game}"
}

# A script run on the game machine with GStreamer, PipeWire's tools and jq
# from nixpkgs (none of them installed there for this), its plugin path
# set by hand (nix shell runs no setup hook).
nix_env='
# shellcheck disable=SC2016,SC2029 # scripts written here for the game machine
set -euo pipefail
export XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}
pkgs="gst_all_1.gstreamer gst_all_1.gstreamer.out gst_all_1.gst-plugins-base gst_all_1.gst-plugins-good gst_all_1.gst-plugins-bad gst_all_1.gst-plugins-ugly pipewire pipewire.out jq"
paths=$(for p in $pkgs; do nix build --no-link --print-out-paths "nixpkgs#$p"; done | sort -u)
PATH=$(printf "%s/bin:" $paths)$PATH
GST_PLUGIN_SYSTEM_PATH_1_0=$(printf "%s/lib/gstreamer-1.0:" $paths)
export PATH GST_PLUGIN_SYSTEM_PATH_1_0
# The gamescope of instance $name: the one process of that name in the
# instance'"'"'s systemd scope (tools/instance.sh: tandem-instance-NAME.scope).
gamescope_pid() {
  local cg
  cg=$(systemctl --user show -p ControlGroup --value "tandem-instance-$name.scope" 2>/dev/null || true)
  [ -n "$cg" ] && [ -r "/sys/fs/cgroup$cg/cgroup.procs" ] || { echo "no scope tandem-instance-$name (INSTANCE_SCOPE=0?)" >&2; return 1; }
  local pid
  for pid in $(cat "/sys/fs/cgroup$cg/cgroup.procs"); do
    case $(cat "/proc/$pid/comm" 2>/dev/null) in gamescope*) echo "$pid"; return 0 ;; esac
  done
  echo "no gamescope in tandem-instance-$name (INSTANCE_DISPLAY=window?)" >&2
  return 1
}
# Its PipeWire video node: the node of a client whose process is that
# gamescope (its object.serial, which pipewiresrc target-object takes).
gamescope_node() {
  local pid=$1
  pw-dump | jq -r --argjson pid "$pid" "
    (map(select(.type == \"PipeWire:Interface:Client\" and ((.info.props[\"application.process.id\"] // \"\") | tostring) == (\$pid | tostring)) | .id)) as \$clients
    | map(select(.type == \"PipeWire:Interface:Node\" and (.info.props[\"media.class\"] // \"\") == \"Video/Source\"
        and ((.info.props[\"client.id\"] // -1) as \$c | \$clients | index(\$c)) != null))
    | .[0].info.props[\"object.serial\"] // empty"
}
encoder() {
  local qp=${SHOWCASE_QP:-16}
  if [ "${SHOWCASE_ENCODER:-va}" = va ] && gst-inspect-1.0 vah264enc >/dev/null 2>&1; then
    echo "vapostproc ! video/x-raw(memory:VAMemory),format=NV12 ! vah264enc rate-control=cqp qpi=$qp qpp=$((qp + 2)) qpb=$((qp + 4)) key-int-max=60"
  else
    echo "videoconvert ! video/x-raw,format=I420 ! x264enc speed-preset=veryfast pass=quant quantizer=$qp key-int-max=60 threads=4"
  fi
}
'

case $verb in
desktop)
  # A Sway restart (04:34 one morning) leaves older processes with a dead
  # WAYLAND_DISPLAY in their environment (Steam's, which tools/instance.sh
  # session_env reads first): the live one is the socket Sway listens on.
  rrun '
    ss -xlpH 2>/dev/null | grep "\"sway\"" | grep -oE "/run/user/[0-9]+/(wayland-[0-9]+|sway-ipc\.[^ ]+\.sock)" | sort -u |
      while read -r s; do case $s in */wayland-*) echo "WAYLAND_DISPLAY=${s##*/}" ;; *) echo "SWAYSOCK=$s" ;; esac; done
    pid=$(pgrep -nx sway || true)
    [ -n "$pid" ] && echo "sway: pid $pid, started $(ps -o lstart= -p "$pid")" || echo "sway: not running"'
  ;;
prep)
  [ $# -gt 0 ] || {
    echo "prep NAME..." >&2
    exit 1
  }
  for name in "$@"; do
    root=$(instance_dir "$name")
    # Stopped: the game writes its settings back when it quits.
    if remote "pgrep -f '$root/game/bin/x64/Cyberpunk2077.exe' >/dev/null"; then
      echo "prep: $name is running: stop it first (TANDEM_INSTANCE=$name tools/game.sh stop)" >&2
      exit 1
    fi
    INSTANCE_SIZE=${SHOWCASE_SIZE:-1920x1080} INSTANCE_TEXTURES=${SHOWCASE_TEXTURES:-High} INSTANCE_VOLUME=100 \
      INSTANCE_LANGUAGE=en-us tools/instance.sh settings "$name"
    # The game's own music and both radios silent (no licensed music in
    # the clips: the trailer's bed is ours, music.py); its effects and
    # voices as they are. An option the file does not have is left alone.
    file="$root/compatdata/pfx/drive_c/users/steamuser/AppData/Local/CD Projekt Red/Cyberpunk 2077/UserSettings.json"
    rrun "$nix_env"'
      f=$1
      jq ".data |= map(.options |= map(if (.name == \"MusicVolume\" or .name == \"CarRadioVolume\" or .name == \"RadioportVolume\") then .value = 0 else . end))" "$f" >"$f.new" && mv "$f.new" "$f"
      jq -r ".data[].options[] | select(.name | test(\"Volume$|^Resolution$|^TextureQuality$|^OnScreen$\")) | \"  \(.name) = \(.value)\"" "$f"' "$file"
  done
  ;;
check | start)
  name=${1:?NAME}
  clip=${2:-}
  [ "$verb" = check ] || [ -n "$clip" ] || {
    echo "start NAME CLIP" >&2
    exit 1
  }
  root=$(instance_dir "$name")
  rrun "name=$name; $nix_env"'
    root=$1 clip=$2 verb=$3 fps=$4 size=$5
    pid=$(gamescope_pid)
    node=$(gamescope_node "$pid")
    [ -n "$node" ] || { echo "no PipeWire node of gamescope $pid (built without PipeWire? its launch log: $root/run/launch.log)" >&2; exit 1; }
    sink=tandem-$name
    pactl list short sources | grep -q "[[:space:]]$sink.monitor[[:space:]]" || { echo "no sink $sink: start the instance with INSTANCE_SOUND=null" >&2; exit 1; }
    enc=$(encoder)
    w=${size%x*} h=${size#*x}
    if [ "$verb" = check ]; then
      echo "picture: gamescope $pid, PipeWire node serial $node"
      echo "sound:   $sink.monitor"
      echo "encoder: $enc"
      exit 0
    fi
    out=$root/run/showcase
    mkdir -p "$out"
    [ ! -e "$out/rec.pid" ] || ! kill -0 "$(cat "$out/rec.pid")" 2>/dev/null || { echo "$name records already" >&2; exit 1; }
    # -e: an interrupt ends the streams (EOS), so the file closes whole.
    # videorate: gamescope sends a frame when the screen changes; the clip
    # keeps a constant rate. The game draws at the instance'"'"'s fps.
    nohup gst-launch-1.0 -e \
      pipewiresrc target-object="$node" do-timestamp=true always-copy=true keepalive-time=100 \
      ! videoconvert ! videoscale ! videorate ! "video/x-raw,width=$w,height=$h,framerate=$fps/1" \
      ! queue max-size-buffers=0 max-size-time=2000000000 max-size-bytes=0 ! $enc ! h264parse ! queue ! mux. \
      pulsesrc device="$sink.monitor" do-timestamp=true ! "audio/x-raw,rate=48000,channels=2" ! audioconvert \
      ! queue max-size-time=2000000000 ! flacenc ! queue ! mux. \
      matroskamux name=mux ! filesink location="$out/$clip.mkv" >"$out/$clip.log" 2>&1 &
    echo $! >"$out/rec.pid"
    sleep 2
    kill -0 "$(cat "$out/rec.pid")" 2>/dev/null || { echo "the recorder stopped at once:" >&2; tail -5 "$out/$clip.log" >&2; exit 1; }
    # Back only once pictures reach the file: the first frame came up to
    # 5 s after the start (listen take 1 began at the hub, its lines
    # before it lost; the world split'"'"'s halves 5.4 s apart).
    for _ in $(seq 75); do
      [ "$(stat -c %s "$out/$clip.mkv" 2>/dev/null || echo 0)" -gt 262144 ] && break
      sleep 0.2
    done
    [ "$(stat -c %s "$out/$clip.mkv" 2>/dev/null || echo 0)" -gt 262144 ] || echo "no picture in the file 15 s on: recording anyway" >&2
    echo "recording $name into $out/$clip.mkv"' "$root" "$clip" "$verb" "${SHOWCASE_FPS:-60}" "${SHOWCASE_SIZE:-1920x1080}"
  ;;
stop)
  name=${1:?NAME}
  root=$(instance_dir "$name")
  rrun '
    out=$1/run/showcase
    [ -e "$out/rec.pid" ] || { echo "nothing records" >&2; exit 0; }
    pid=$(cat "$out/rec.pid")
    kill -INT "$pid" 2>/dev/null || true
    for _ in $(seq 50); do kill -0 "$pid" 2>/dev/null || break; sleep 0.2; done
    kill -0 "$pid" 2>/dev/null && { echo "the recorder did not close in 10 s: killed (the file may be cut)" >&2; kill "$pid"; }
    rm -f "$out/rec.pid"
    ls -l "$out"/*.mkv | tail -1' "$root"
  ;;
fetch)
  name=${1:?NAME}
  clip=${2:?CLIP}
  root=$(instance_dir "$name")
  mkdir -p .cache/showcase/clips
  scp -q "$host:$root/run/showcase/$clip.mkv" ".cache/showcase/clips/$clip.mkv"
  echo ".cache/showcase/clips/$clip.mkv"
  ;;
*)
  sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'
  exit 1
  ;;
esac
