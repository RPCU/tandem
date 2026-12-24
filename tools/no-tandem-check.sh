#!/usr/bin/env bash
# A save written with tandem, loaded once without it: what our V holds must
# read the same (docs/architecture/progression.md, "Save progression").
#
#   TANDEM_INSTANCE=a tools/no-tandem-check.sh
#
# On an instance only, never the player's game. Its own saves are copied
# first and put back at the end, tandem taken out of its folder
# (tools/instance.sh without) and put back, whatever happens; killed
# outright, the next run, and tools/game.sh ensure for tandem, do it.
#
#   1. hostworld-saved-home (saves = on): a session's gains (a carry shard, a
#      permanent food, an upgraded weapon, a new one with parts, a spec) given
#      at home and saved by the game. Skipped with SKIP_SCENARIO=1: the
#      instance's newest save as it is.
#   2. That save loaded with tandem: the reader (tools/reader, its native in
#      plugin/reader) writes what V holds.
#   3. tandem taken out, the same save loaded: the reader writes it again.
#   4. The two compared, line by line. `no-tandem-check: PASS` or what differs.
#
# Needs build/windows/plugin/tandem_reader.dll (CI's artifact, beside
# tandem.dll). Evidence: .cache/no-tandem/TIME/ (both reads, both screens).
set -euo pipefail
cd "$(dirname "$0")/.."

game=tools/game.sh
instance='' dir='' cache='' # `where` says them
eval "$("$game" where)"
[ "$instance" != main ] || {
  echo "no-tandem-check: on an instance only (TANDEM_INSTANCE)" >&2
  exit 2
}
host=${GAME_HOST:-anya}
reader=build/windows/plugin/tandem_reader.dll
[ -f "$reader" ] || {
  echo "no-tandem-check: no $reader (the CI run's artifact holds it)" >&2
  exit 2
}
home=${dir%/game}
saves="$home/compatdata/pfx/drive_c/users/steamuser/Saved Games/CD Projekt Red/Cyberpunk 2077"
kept="$home/saves-before-no-tandem"
out=.cache/no-tandem/$(date +%m%d-%H%M%S)
mkdir -p "$out"
# shellcheck disable=SC2029 # the paths expand here on purpose
remote() { ssh "$host" "$@"; }

restore_saves() {
  remote "[ ! -d '$kept' ] || { rsync -a --delete '$kept/' '$saves/' && rm -rf '$kept' && echo '  its saves put back'; }"
}
remove_reader() { remote "rm -rf '$dir/r6/scripts/tandem_reader' '$dir/red4ext/plugins/tandem_reader'"; }
clean() {
  local status=$?
  trap - EXIT
  set +e
  "$game" stop >/dev/null 2>&1
  tools/instance.sh with "$instance" || echo "no-tandem-check: tandem NOT put back: tools/instance.sh with $instance" >&2
  remove_reader
  restore_saves || echo "no-tandem-check: saves NOT put back: they are in $kept" >&2
  exit "$status"
}

# read_v NAME: waits for the reader's third read, keeps it, sorted (the
# game lists items in no order of its own).
read_v() {
  local log text lines
  for _ in $(seq 1 60); do
    # shellcheck disable=SC2016
    log=$(remote "ls -t '$dir'/red4ext/logs/tandem_reader-*.log 2>/dev/null | head -1")
    if [ -n "$log" ] && text=$(remote "cat '$log'") && grep -q 'reader: end 3 ' <<<"$text"; then
      sed -n '/reader: begin 3/,/reader: end 3 /p' <<<"$text" | sed 's/^.*reader: //; s/\r$//' >"$out/$1.raw"
      lines=$(sed -n 's/^end 3 //p' "$out/$1.raw")
      grep -v '^begin \|^end ' "$out/$1.raw" | sort >"$out/$1.txt"
      # Short of a line, it compares nothing.
      [ "$(wc -l <"$out/$1.txt")" = "$lines" ] || {
        echo "no-tandem-check: FAIL: $1: $(wc -l <"$out/$1.txt") lines read, $lines said" >&2
        exit 1
      }
      echo "  $1: $lines lines; $(grep '^carry\|^foods' "$out/$1.txt" | paste -sd' ')"
      return 0
    fi
    sleep 2
  done
  echo "no-tandem-check: FAIL: $1: the reader said nothing in 2 minutes" >&2
  exit 1
}

"$game" stop >/dev/null 2>&1 || true
tools/instance.sh with "$instance" # a run killed before
restore_saves
trap clean EXIT
remote "cp -a --reflink=auto '$saves' '$kept'"

if [ "${SKIP_SCENARIO:-0}" != 1 ]; then
  echo "== 1. a session's gains, given at home and saved"
  tools/scenario.sh hostworld-saved-home | tee "$out/scenario.txt"
  grep -q 'PASS' "$out/scenario.txt" || {
    echo "no-tandem-check: FAIL: hostworld-saved-home did not pass: nothing to load" >&2
    exit 1
  }
  "$game" stop >/dev/null 2>&1 || true
fi

remote "mkdir -p '$dir/r6/scripts/tandem_reader' '$dir/red4ext/plugins/tandem_reader'"
scp -q tools/reader/TandemReader.reds "$host:$dir/r6/scripts/tandem_reader/"
scp -q "$reader" "$host:$dir/red4ext/plugins/tandem_reader/"

echo "== 2. that save with tandem"
"$game" ensure host saves=off
read_v with
"$game" shot no-tandem-with >/dev/null && cp "$cache"/shots/no-tandem-with.png "$out/" || echo "  (no picture)"
"$game" stop >/dev/null

echo "== 3. the same save without tandem"
tools/instance.sh without "$instance"
export INSTANCE_WITHOUT_TANDEM=1
tools/instance.sh start "$instance"
tools/instance.sh load "$instance"
read_v without
"$game" shot no-tandem-without >/dev/null && cp "$cache"/shots/no-tandem-without.png "$out/" || echo "  (no picture)"
# Really without it: no tandem log of this start.
if [ -n "$(remote "find '$dir/red4ext/logs' -name 'tandem-*.log' -newer '$home/run/pid'")" ]; then
  echo "no-tandem-check: FAIL: tandem ran in the game meant to be without it" >&2
  exit 1
fi
tools/instance.sh stop "$instance" >/dev/null

echo "== 4. compared"
if diff "$out/with.txt" "$out/without.txt" >"$out/diff.txt"; then
  echo "no-tandem-check: PASS: $(wc -l <"$out/with.txt") lines the same with and without tandem ($out)"
else
  echo "no-tandem-check: FAIL: $(grep -c '^[<>]' "$out/diff.txt") line(s) differ (< with tandem, > without): $out/diff.txt" >&2
  head -20 "$out/diff.txt" >&2
  exit 1
fi
