#!/usr/bin/env bash
# The trailer's edit with its tools from nixpkgs: ffmpeg, and the fonts
# (IBM Plex Sans SemiBold for the captions, IBM Plex Mono Bold for the
# typed titles, Orbitron Bold for the name, all SIL Open Font Licence 1.1).
# Arguments: trailer.py's.
#
#   tools/showcase/trailer.sh placeholders   stand-ins for the missing clips
#   tools/showcase/trailer.sh edit           .cache/showcase/out/*.mp4
#   tools/showcase/trailer.sh music OUT.wav  the bed alone
#   tools/showcase/trailer.sh cuts           where each shot starts
#   tools/showcase/trailer.sh sync ...       a split's IN_RIGHT from the two
#                                            games' logs (sync.py)
#   tools/showcase/trailer.sh soundsync A B  B's clip against A's, by their
#                                            sound (soundsync.py)
#   tools/showcase/trailer.sh marks VIDEO    the partner-marker faults in a
#                                            finished cut, full size (marks.py)
set -euo pipefail
cd "$(dirname "$0")/../.."
store() { nix build --no-link --print-out-paths "nixpkgs#$1" | tail -1; }
ffmpeg_bin=$(store ffmpeg.bin)
plex=$(store ibm-plex)
orbitron=$(store orbitron)
export SHOWCASE_FONT=${SHOWCASE_FONT:-$plex/share/fonts/truetype/IBMPlexSans-SemiBold.ttf}
export SHOWCASE_MONO_FONT=${SHOWCASE_MONO_FONT:-$plex/share/fonts/truetype/IBMPlexMono-Bold.ttf}
export SHOWCASE_TITLE_FONT=${SHOWCASE_TITLE_FONT:-$orbitron/share/fonts/truetype/Orbitron Bold.ttf}
if [ "${1:-}" = sync ]; then
  shift
  PATH=$ffmpeg_bin/bin:$PATH exec python3 -I tools/showcase/sync.py "$@"
fi
# While the games stand for film.sh (.cache/showcase/film/marks-later): its
# marks scan is left for the edit, which scans every take it uses at full
# size; a scan of a whole take holds the games for minutes.
if [ "${1:-}" = marks ] && [ -e .cache/showcase/film/marks-later ]; then
  echo "  raw text: not scanned here (marks-later: the edit scans the takes it uses)"
  exit 0
fi
if [ "${1:-}" = marks ] || [ "${1:-}" = soundsync ]; then
  script=$([ "$1" = marks ] && echo marks || echo soundsync)
  shift
  py=$(nix build --no-link --print-out-paths --impure --expr \
    'with import <nixpkgs> {}; python3.withPackages (p: [p.opencv4 p.numpy])' | tail -1)
  FFMPEG=$ffmpeg_bin/bin/ffmpeg exec "$py/bin/python3" -I "tools/showcase/$script.py" "$@"
fi
PATH=$ffmpeg_bin/bin:$PATH exec python3 -I tools/showcase/trailer.py "$@"
