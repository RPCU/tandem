#!/usr/bin/env bash
# The trailer's edit with its tools from nixpkgs: ffmpeg, and the fonts
# (IBM Plex Sans SemiBold for the captions, Orbitron Bold for the title,
# both SIL Open Font Licence 1.1). Arguments: trailer.py's.
#
#   tools/showcase/trailer.sh placeholders   stand-ins for the missing clips
#   tools/showcase/trailer.sh edit           .cache/showcase/out/*.mp4
#   tools/showcase/trailer.sh music OUT.wav  the bed alone
#   tools/showcase/trailer.sh cuts           where each shot starts
#   tools/showcase/trailer.sh sync ...       a split's IN_RIGHT from the two
#                                            games' logs (sync.py)
set -euo pipefail
cd "$(dirname "$0")/../.."
store() { nix build --no-link --print-out-paths "nixpkgs#$1" | tail -1; }
ffmpeg_bin=$(store ffmpeg.bin)
plex=$(store ibm-plex)
orbitron=$(store orbitron)
export SHOWCASE_FONT=${SHOWCASE_FONT:-$plex/share/fonts/truetype/IBMPlexSans-SemiBold.ttf}
export SHOWCASE_TITLE_FONT=${SHOWCASE_TITLE_FONT:-$orbitron/share/fonts/truetype/Orbitron Bold.ttf}
if [ "${1:-}" = sync ]; then
  shift
  PATH=$ffmpeg_bin/bin:$PATH exec python3 -I tools/showcase/sync.py "$@"
fi
PATH=$ffmpeg_bin/bin:$PATH exec python3 -I tools/showcase/trailer.py "$@"
