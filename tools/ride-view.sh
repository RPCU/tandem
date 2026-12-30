#!/usr/bin/env bash
# A ride as its passenger or a watching partner sees it, to a video with its
# numbers, from a replay's CSV (docs/architecture/testing.md, "Seeing a ride").
#
#   tools/ride-view.sh RIDE.csv                          the numbers only
#   tools/ride-view.sh RIDE.csv --video OUT.mp4 [--view passenger|partner]
#       [--fps 60] [--from S] [--to S] [--name TEXT] [--camera-late FRAMES]
#   tools/ride-view.sh RIDE.csv --picture OUT.ppm@SECONDS
#   tools/ride-view.sh --beside A.csv B.csv --video OUT.mp4 [the same options]
#       two rides, or one ride drawn two ways, side by side in time
#
# ffmpeg: from PATH, else from nixpkgs (nix-shell, on the first video).
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cache=${XDG_CACHE_HOME:-$HOME/.cache}/tandem/ride-view
source=$root/tools/ride-view/view.cpp
view=${TANDEM_RIDE_VIEW:-$cache/view-$(sha256sum "$source" | cut -c1-12)}
if [ ! -x "$view" ]; then
  mkdir -p "$cache"
  "${CXX:-g++}" -std=c++20 -O2 -o "$view.$$" "$source"
  mv "$view.$$" "$view"
fi

with_ffmpeg() {
  if command -v ffmpeg >/dev/null; then
    "$@"
  else
    nix-shell -p ffmpeg --run "$(printf '%q ' "$@")"
  fi
}

[ "${1:-}" = --beside ] || {
  case " $* " in
  *" --video "*) with_ffmpeg "$view" "$@" ;;
  *) "$view" "$@" ;;
  esac
  exit
}
shift
[ $# -ge 4 ] || {
  sed -n '2,14s/^# \{0,1\}//p' "$0" >&2
  exit 2
}
one=$1 two=$2 out='' rest=()
shift 2
while [ $# -gt 0 ]; do
  if [ "$1" = --video ]; then
    out=$2
    shift 2
  else
    rest+=("$1")
    shift
  fi
done
[ -n "$out" ] || {
  echo "ride-view: --beside needs --video OUT.mp4" >&2
  exit 2
}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
with_ffmpeg "$view" "$one" --video "$work/one.mp4" --name "$(basename "$one" .csv)" "${rest[@]}"
with_ffmpeg "$view" "$two" --video "$work/two.mp4" --name "$(basename "$two" .csv)" "${rest[@]}"
with_ffmpeg ffmpeg -v error -y -i "$work/one.mp4" -i "$work/two.mp4" -filter_complex hstack=inputs=2 \
  -c:v libx264 -preset fast -crf 20 -pix_fmt yuv420p -movflags +faststart "$out"
