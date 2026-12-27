#!/usr/bin/env bash
# A recording this build cannot read (tools/recordings.py, tools/scenario.sh's
# recording_fits, tools/sweep.sh): named with what is lost and what records it
# anew, before anything is played on it; the sweep plays that scenario first.
# The mock player is a stand-in; the real one's words are tests/peer_replay.sh's.
set -euo pipefail
cd "$(dirname "$0")/.."
box=$(mktemp -d)
trap 'rm -rf "$box"' EXIT
fail() {
  echo "tools_recordings: $*" >&2
  exit 1
}
export XDG_CACHE_HOME=$box/cache
mkdir -p "$box/cache/tandem/recordings"
# (This tree's own come first: none may be here for the test to mean anything.)
for file in recordings/npcs.rec recordings/play/drive.tplay; do
  [ ! -e "$file" ] || {
    echo "tools_recordings: not run: $file is in this tree"
    exit 0
  }
done
echo old >"$box/cache/tandem/recordings/npcs.rec"
echo good >"$box/cache/tandem/recordings/drive.tplay"
cat >"$box/peer" <<'PEER'
#!/usr/bin/env bash
[ "$1" = recording-check ] || exit 9
shift
for file in "$@"; do
  if [ "$(cat "$file")" = old ]; then
    echo "replay: $file is of another build: 40 of 40 NpcSpawn not readable; record it anew"
  else
    echo "replay: $file can be played"
  fi
done
PEER
chmod +x "$box/peer"
export TANDEM_PEER=$box/peer

got=$(python3 tools/recordings.py npcs-guest seat-moves combat-melee-guest smoke)
[ "$got" = 'recordings: recordings/npcs.rec, replayed by 2 of these, is of another build (40 of 40 NpcSpawn): record it anew with scenario npcs-host' ] || fail "the look: $got"
[ "$(python3 tools/recordings.py --makers npcs-guest seat-moves)" = npcs-host ] || fail 'the scenario that records it is not named'
[ -z "$(python3 tools/recordings.py seat-moves smoke)" ] || fail 'a recording of this build is named'
[ -z "$(python3 tools/recordings.py --makers npcs-host)" ] || fail 'the scenario that records it is taken for one that replays it'

# The sweep's order: what records it first, asked for or not, and once.
first() { tools/sweep.sh --list "$@" 2>/dev/null | awk '{ print $1 }' | paste -sd' ' -; }
[ "$(first smoke npcs-guest)" = 'npcs-host smoke npcs-guest' ] || [ "$(first smoke npcs-guest)" = 'npcs-host npcs-guest smoke' ] || fail "the order: $(first smoke npcs-guest)"
[ "$(first npcs-host npcs-guest)" = 'npcs-host npcs-guest' ] || fail "the order with it chosen: $(first npcs-host npcs-guest)"
[ "$(first smoke)" = smoke ] || fail "nothing to record: $(first smoke)"
echo good >"$box/cache/tandem/recordings/npcs.rec"
[ "$(first npcs-guest)" = npcs-guest ] || fail "a good recording made anew: $(first npcs-guest)"
# A mock player from before the check, or none: said, and the sweep goes on.
printf '#!/bin/sh\nexit 1\n' >"$box/peer"
[ "$(first npcs-guest)" = npcs-guest ] || fail 'an older mock player stops the list'
python3 tools/recordings.py npcs-guest 2>&1 | grep -q 'not looked at' || fail 'an older mock player is not said'

# A scenario stops there, its verdict naming the recording.
mkdir -p "$box/tree/build/linux/peer" "$box/tree/recordings" "$box/tree/tools/scenarios"
cp tools/scenarios/recordings.txt "$box/tree/tools/scenarios/"
sed -n '/^recording_fits() {$/,/^}$/p; /^recordings_here() {$/,/^}$/p' tools/scenario.sh >"$box/fits.sh"
cat >"$box/tree/build/linux/peer/tandem-peer" <<'PEER'
#!/usr/bin/env bash
[ "$(cat "$2")" = good ] || echo "replay: $2 is of another build: 40 of 40 NpcSpawn not readable; record it anew"
PEER
chmod +x "$box/tree/build/linux/peer/tandem-peer"
played() { # ARGS...: what recordings_here says of a mock player's arguments
  (
    cd "$box/tree"
    # shellcheck disable=SC2329 # (recording_fits calls it)
    fail() {
      echo "  FAIL: $1"
      exit 1
    }
    # shellcheck source=/dev/null
    . "$box/fits.sh"
    recordings_here "$@"
    echo played
  )
}
echo old >"$box/tree/recordings/npcs.rec"
got=$(played host --replay recordings/npcs.rec --mode idle || true)
[ "$got" = '  FAIL: replay: recordings/npcs.rec is of another build: 40 of 40 NpcSpawn not readable; record it anew with scenario npcs-host' ] || fail "the scenario: $got"
echo old >"$box/tree/recordings/other.rec"
got=$(played host --replay recordings/other.rec || true)
[[ $got == *'record it anew by hand (docs/architecture/recordings.md)' ]] || fail "one nobody records: $got"
echo good >"$box/tree/recordings/npcs.rec"
[ "$(played host --replay recordings/npcs.rec)" = played ] || fail 'a recording of this build is refused'
[ "$(played host --replay - --mode idle)" = played ] || fail 'no recording is refused'
echo "tools_recordings: passed"
