#!/usr/bin/env bash
# A save written with tandem, loaded once without it: what our V holds must
# read the same (docs/architecture/progression.md, "Save progression").
#
#   TANDEM_INSTANCE=a tools/no-tandem-check.sh
#
# On an instance only, never the player's game. Its own saves are copied
# first and put back at the end, tandem taken out of its folder
# (tools/instance.sh without) and put back, whatever happens, and the end
# checks that it is, file by file. Killed outright (no end at all): tandem
# comes back at the next tools/game.sh ensure or deploy, the saves only at
# this script's next run, in place of what other tests saved since. The reader goes nowhere but in
# tandem's own folder and one of its own (red4ext/plugins/tandem,
# r6/scripts/tandem_reader: r6/scripts/tandem is moved away by the plugin).
#
#   1. hostworld-saved-home (saves = on): a session's gains (a carry shard, a
#      permanent food, an upgraded weapon, a new one with parts, a spec) given
#      at home and saved by the game. Skipped with SKIP_SCENARIO=1: the
#      instance's newest save as it is. SAVE=DIR: this save instead (a save's
#      folder kept here under its own name, as pair-pillion-save's ridden-save/…):
#      the only one in the instance's folder meanwhile.
#   2. That save loaded with tandem: the reader (tools/reader, its native in
#      plugin/reader) writes what V holds.
#   3. tandem taken out, the same save loaded: the reader writes it again.
#   4. The two compared, line by line. `no-tandem-check: PASS` or what differs.
#      EXPECT=REGEX: a line both reads must have, too.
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
save=${SAVE:-}
[ -z "$save" ] || [ -s "$save/sav.dat" ] || {
  echo "no-tandem-check: no sav.dat in $save" >&2
  exit 2
}
# shellcheck disable=SC2029 # the paths expand here on purpose
remote() { ssh "$host" "$@"; }
# What follows writes there without tools/instance.sh: an instance it made,
# nothing else (a GAME_DIR set by hand points anywhere).
if [ "$dir" != "$home/game" ] || ! remote "[ -f '$home/.tandem-instance' ] && [ -d '$saves' ]"; then
  echo "no-tandem-check: $dir on $host is no instance of tools/instance.sh with saves of its own" >&2
  exit 2
fi

plugin="$dir/red4ext/plugins/tandem" scripts="$dir/r6/scripts/tandem_reader"
# $kept is whole or not there: made and removed under other names, so that a
# half copy is never what the saves are put back from.
keep_saves() {
  remote "rm -rf '$kept.new' && cp -a --reflink=auto '$saves' '$kept.new' && mv -T '$kept.new' '$kept'"
}
restore_saves() {
  remote "rm -rf '$kept.new' '$kept.old'; [ ! -d '$kept' ] || { rsync -a --delete '$kept/' '$saves/' && mv -T '$kept' '$kept.old' && rm -rf '$kept.old' && echo '  its saves put back'; }"
}
put_reader() {
  remote "mkdir -p '$plugin' '$scripts'"
  scp -q "$reader" "$host:$plugin/"
  scp -q tools/reader/TandemReader.reds "$host:$scripts/"
}
# (And the folders, when it was alone in them.)
remove_reader() {
  remote "rm -f '$plugin/tandem_reader.dll' '$scripts/TandemReader.reds'; rmdir '$plugin' '$scripts' 2>/dev/null; true"
}
# tandem as it stands in the instance: each file that makes it, by its sum.
tandem_files() {
  remote "cd '$dir' && { find red4ext/plugins/tandem/scripts r6/scripts/tandem r6/tweaks/tandem -type f 2>/dev/null; ls red4ext/plugins/tandem/{tandem.dll,tandem.pdb,tandem.ini,exceptions.txt}; } | sort | xargs -d '\\n' sha256sum"
}
clean() {
  local status=$?
  # (A second Ctrl-C must not stop the putting back.)
  trap '' INT TERM HUP
  trap - EXIT
  set +e
  "$game" stop >/dev/null 2>&1 || tools/instance.sh stop "$instance" >/dev/null 2>&1
  remove_reader
  tools/instance.sh with "$instance"
  [ ! -f "$out/tandem.ini" ] || scp -q "$out/tandem.ini" "$host:$plugin/tandem.ini"
  restore_saves || {
    echo "no-tandem-check: FAIL: its saves are NOT put back: they are in $kept" >&2
    status=1
  }
  # The instance as it was, said either way.
  if [ -f "$out/files.before" ]; then
    tandem_files >"$out/files.after"
    cmp -s "$out/files.before" "$out/files.after" || {
      echo "no-tandem-check: FAIL: tandem is not back as it was: diff $out/files.before $out/files.after" >&2
      status=1
    }
  fi
  if [ -n "$(remote "ls -d '$plugin/tandem_reader.dll' '$scripts/TandemReader.reds' '$home/without-tandem' 2>/dev/null")" ] ||
    ! remote "[ -f '$plugin/tandem.dll' ]"; then
    echo "no-tandem-check: FAIL: the instance is not as it was: look at $plugin and $home/without-tandem" >&2
    status=1
  fi
  [ "$status" != 0 ] || echo "no-tandem-check: tandem and the saves are back as they were"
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
      if [ -n "${EXPECT:-}" ] && ! grep -qE -- "$EXPECT" "$out/$1.txt"; then
        echo "no-tandem-check: FAIL: $1: no line '$EXPECT'; $(grep '^ride' "$out/$1.txt")" >&2
        exit 1
      fi
      echo "  $1: $lines lines; $(grep '^ride' "$out/$1.txt"); $(grep '^carry\|^foods' "$out/$1.txt" | paste -sd' ')"
      return 0
    fi
    sleep 2
  done
  echo "no-tandem-check: FAIL: $1: the reader said nothing in 2 minutes" >&2
  exit 1
}

"$game" stop >/dev/null 2>&1 || true
# A run killed before this one.
remove_reader
tools/instance.sh with "$instance"
restore_saves
trap clean EXIT
keep_saves

if [ -n "$save" ]; then
  echo "== 1. the save $save"
  # (Its own are whole in $kept: nothing goes before that is seen.)
  remote "[ -d '$kept' ] && find '$saves' -mindepth 1 -maxdepth 1 -type d -name '*Save-*' -exec rm -rf {} + && mkdir '$saves/$(basename "$save")'"
  scp -q "$save"/* "$host:$saves/$(basename "$save")/"
elif [ "${SKIP_SCENARIO:-0}" != 1 ]; then
  echo "== 1. a session's gains, given at home and saved"
  tools/scenario.sh hostworld-saved-home | tee "$out/scenario.txt"
  grep -q 'PASS' "$out/scenario.txt" || {
    echo "no-tandem-check: FAIL: hostworld-saved-home did not pass: nothing to load" >&2
    exit 1
  }
  "$game" stop >/dev/null 2>&1 || true
fi

echo "== 2. that save with tandem"
# Its own start, not `ensure`: a deploy would take the reader's script away.
tandem_files >"$out/files.before"
scp -q "$host:$plugin/tandem.ini" "$out/tandem.ini"
tools/instance.sh role "$instance" off
put_reader
tools/instance.sh start "$instance"
tools/instance.sh load "$instance"
read_v with
"$game" shot no-tandem-with >/dev/null && cp "$cache"/shots/no-tandem-with.png "$out/" || echo "  (no picture)"
tools/instance.sh stop "$instance" >/dev/null
remove_reader

echo "== 3. the same save without tandem"
tools/instance.sh without "$instance"
put_reader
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
