#!/usr/bin/env bash
# Compile scripts/tandem/*.reds the way the game does, without the game.
#
# The game runs redscript's scc on every launch, over r6/scripts plus the
# script folders RED4ext plugins register (Codeware, ArchiveXL, ...), against
# the original script bundle. One error disables every script in the game.
# This runs scc 0.5.32 (what tandem's zip ships) and 1.0.5 (nix/redscript.nix)
# over the same inputs: the game's bundle and the other mods' scripts, copied
# read-only from GAME_HOST into the shared cache, and our scripts from this
# working tree.
#
# Usage: tools/scripts-check.sh [DIR]   (exit 1 on a compile error; warnings pass)
#        DIR: our scripts, default scripts/tandem (another copy, to try a change)
# Env:   GAME_HOST (anya), GAME_DIR, TANDEM_REDSCRIPT_BASE (the cache),
#        TANDEM_BUNDLE_OUT (a path: the compiled bundle copied there, for
#        tools/scripts-test.sh; the game's data: never committed; 0.5.32's),
#        TANDEM_REDSCRIPT_VERSIONS (default "0.5.32 1.0.5"),
#        TANDEM_CHECKS=always (check files that passed before).
#
# A pass is kept 12 h with its bundle, under a hash of every file it read
# (tools/checks-once.sh): the same files again, from here, scripts:test, a
# deploy or another work tree, are not checked again.
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
host=${GAME_HOST:-anya}
game=${GAME_DIR:-/data/Steam/steamapps/common/Cyberpunk 2077}
cache=${XDG_CACHE_HOME:-$HOME/.cache}/tandem
base=${TANDEM_REDSCRIPT_BASE:-$cache/redscript-base}
lock=/tmp/tandem-build.lock
ours=$(cd "${1:-$root/scripts/tandem}" && pwd)

# (Our own tree and both versions only: nothing else is a whole pass.) Beside
# checks-once.sh's own list: the scenarios and the pilot's routines, which
# record-names.py reads, and its TweakDB; the reference scripts
# scripts-temporaries.py reads; whose mods; Python.
key() {
  "$root/tools/checks-once.sh" --key scripts-check.sh "$game" "$(python3 --version)" "$({
    (cd "$root" && find tools/scenarios tools/pilot -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum)
    find "$cache/ref/gamescripts/vanilla" "$cache/ref/codeware/scripts" \
      "${TANDEM_TWEAKDB:-$cache/tweakdb/tweakdb_ep1.bin}" -type f -printf '%p %s %T@\n' 2>/dev/null | LC_ALL=C sort
  } | sha256sum)"
}
passes=$cache/scripts-passed
before=
if [ "$ours" = "$root/scripts/tandem" ] && [ -z "${TANDEM_REDSCRIPT_VERSIONS:-}" ]; then
  before=$(key)
  pass=$passes/$before.redscripts
  if [ "${TANDEM_CHECKS:-}" != always ] && [ -n "$(find "$pass" -mmin -720 2>/dev/null)" ]; then
    [ -z "${TANDEM_BUNDLE_OUT:-}" ] || cp "$pass" "$TANDEM_BUNDLE_OUT"
    cat "${pass%.redscripts}.summary"
    echo "scripts:check: these files passed at $(date -r "$pass" +%H:%M): not checked again (TANDEM_CHECKS=always does)"
    exit 0
  fi
fi

# Each of these once per content too (a check of ours that read none of what
# changed is not run again).
# Four at a time (they were 80 of a check's 120 s one after the other,
# 2026-12-24), their words in this order, and every one's when several fail.
said=$(mktemp -d)
trap 'rm -rf "$said"' EXIT
kept_n=0
kept() {
  kept_n=$((kept_n + 1))
  while [ "$(jobs -pr | wc -l)" -ge 4 ]; do wait -n || true; done
  local out
  out=$said/$(printf %02d "$kept_n")
  (
    status=0
    python3 "$root/tools/check-kept.py" "$@" >"$out" 2>&1 || status=$?
    echo "$status" >"$out.status"
  ) &
}

# What scc lets through and the game dies of: a method defined twice.
kept scripts-duplicates.py "$ours"
# And what it lets through and the game misreads: a value-type local read
# before it was ever set (the VM does not clear it).
kept scripts-uninitialized.py "$ours"
# And an array intrinsic or a struct field on a call's result: the VM reads
# some other variable.
kept scripts-temporaries.py "$ours"
# And an item looked up by an id made again from its record and seed: the
# game never finds it.
kept scripts-madeid.py "$ours"
# And a function too big for the VM (RunCommand's crash at the next command).
kept scripts-size.py "$ours"
# And a player-facing text that is not in Text.reds (docs/architecture/strings.md).
kept check-strings.py "$ours"
# And a co-op menu row that shows the wrong text, or a duplicate entry.
kept menu-check.py "$ours"
# And a hook that may run on a job thread and changes script state (heap
# corruption while a save loads).
kept scripts-threads.py "$ours"
# And a time read on one clock compared with the other (strand-dogtown's
# stranded check, armed on engine time, ticked on sim time).
kept scripts-clocks.py "$ours"
# And a record's debug name read (empty without CET), or our name table stale.
[ "$ours" != "$root/scripts/tandem" ] || kept record-names.py
# And a function or a TweakDB record of ours that exists nowhere (CI has no scc).
[ "$ours" != "$root/scripts/tandem" ] || kept scripts-refs.py
wait
bad=''
for ((i = 1; i <= kept_n; i++)); do
  out=$said/$(printf %02d "$i")
  cat "$out"
  [ "$(cat "$out.status" 2>/dev/null)" = 0 ] || bad=1
done
[ -z "$bad" ] || exit 1

# True when an ancestor process holds the build lock (flock ... task deploy):
# taking it again from here would wait forever.
lock_held_by_ancestor() {
  local pid=$$ fd
  while [ "$pid" -gt 1 ]; do
    for fd in /proc/"$pid"/fd/*; do
      [ "$(readlink "$fd" 2>/dev/null)" = "$lock" ] && return 0
    done
    pid=$(awk '/^PPid:/ { print $2 }' /proc/"$pid"/status 2>/dev/null || echo 1)
  done
  return 1
}

# The compilers: one per version, built once per nix/redscript.nix, kept as
# GC roots in the cache. 0.5.32 is what tandem's release zip ships (and what
# Codeware 1.22 needs); 1.0.x, the rewrite, is what players move to next.
# Our scripts must compile on both (docs/architecture/deps.md, "redscript").
versions=${TANDEM_REDSCRIPT_VERSIONS:-0.5.32 1.0.5}
scc_for() { # VERSION -> the path of its scc, built if missing
  local version=$1 attr key link
  case $version in
  0.5.32) attr=redscript05 ;;
  1.0.5) attr=redscript ;;
  *)
    echo "scripts:check: no redscript $version in nix/redscript.nix" >&2
    exit 2
    ;;
  esac
  key=$(sha256sum "$root/nix/redscript.nix" | cut -c1-12)
  link=$cache/redscript/scc-$version-$key
  if [ ! -x "$link/bin/scc" ]; then
    mkdir -p "$cache/redscript"
    echo "scripts:check: building the redscript compiler $version (once)" >&2
    local build=(nix-build "$root" -A "$attr" -o "$link" --cores 8 --max-jobs 1)
    if lock_held_by_ancestor; then
      "${build[@]}" >&2
    else
      flock "$lock" "${build[@]}" >&2
    fi
  fi
  echo "$link/bin/scc"
}

# The base, read-only from the game: its original bundle, the other mods'
# r6/scripts, and the .reds files under red4ext/plugins. Ours are excluded.
# Parallel checks share the copy: one refreshes it at a time (exclusive), the
# others only read it while they compile (shared). No --prune-empty-dirs: a
# game whose r6/scripts holds ours alone would send no r6/scripts, and the
# copy kept another game's mods (the Steam game's, against an instance).
mkdir -p "$base"
# Refreshed at most every 10 minutes: a check that finds it fresh waits for
# nobody (it stood 34 s behind the compiles of the others, 2026-12-24).
fresh() {
  [ "${TANDEM_CHECKS:-}" != always ] && [ -f "$base/r6/cache/final.redscripts" ] &&
    [ -n "$(find "$base.fresh" -mmin -10 2>/dev/null)" ] && [ "$(cat "$base.fresh")" = "$host:$game" ]
}
exec 9>"$base.lock"
flock -s 9
if ! fresh; then
  flock -u 9
  flock 9
fi
# (Again: the one before us may just have refreshed it.)
if ! fresh; then
  rm -f "$base.fresh" # (a copy broken off halfway is not fresh)
  if ! rsync --rsh='ssh -o ConnectTimeout=5' --protect-args -rtR --delete --delete-excluded \
    --exclude=/r6/scripts/tandem/ --exclude=/red4ext/plugins/tandem/ \
    --include=/r6/cache/final.redscripts --include=/r6/cache/final.redscripts.bk \
    --include='*/' --include='*.reds' --exclude='*' \
    "$host:$game/./r6/scripts" "$host:$game/./red4ext/plugins" "$host:$game/./r6/cache" \
    "$base/"; then
    [ -f "$base/r6/cache/final.redscripts" ] || {
      echo "scripts:check: cannot copy the game's scripts from $host, and no cached copy" >&2
      exit 2
    }
    echo "scripts:check: $host unreachable, using the cached copy in $base" >&2
  else
    echo "$host:$game" >"$base.fresh"
  fi
fi
flock -s 9

# The original bundle: final.redscripts.bk when an older redscript left one
# (it then compiled in place), else final.redscripts (scc writes .modded).
bundle=$base/r6/cache/final.redscripts
[ -f "$bundle.bk" ] && bundle=$bundle.bk

# A throwaway r6/ for scc, one per version: scripts/ holds copies of the
# other mods' scripts and of ours, the plugins' folders copies too, through
# the paths file, as RED4ext passes them. Copies, not links: redscript 1.0
# offers to migrate old scripts in place (a dialog; none appears here, but
# a later version might apply it), and it must never touch our tree or the
# cache.
mkdir -p "$cache/redscript-check"
work=$(mktemp -d "$cache/redscript-check/run.XXXXXX")
trap 'rm -rf "$work" "$said"' EXIT

# Each version's log lines with paths as in the game (r6/scripts/...,
# red4ext/plugins/...) and ours as in this tree.
paths() { # DIR
  sed -e "s|$1/plugins/tandem/scripts/tandem/|${ours#"$root"/}/|g" \
    -e "s|$1/r6/scripts|r6/scripts|g" \
    -e "s|$1/plugins/|red4ext/plugins/|g" \
    -e "s|$1/r6/cache/|r6/cache/|g"
}

# The diagnostics of LEVEL (ERROR, WARN) whose location is in our tree.
ours_blocks() { # LEVEL REPORT
  awk -v ours="${ours#"$root"/}/" -v level="$1" '
    /^\[/ { if (keep) printf "%s", block; block = ""; keep = 0; head = $0 }
    { block = block $0 "\n" }
    index($0, "--> " ours) && index(head, "[" level) == 1 { keep = 1 }
    END { if (keep) printf "%s", block }
  ' "$2"
}

failed=0
summary=()
for version in $versions; do
  scc=$(scc_for "$version")
  dir=$work/$version
  mkdir -p "$dir/r6/scripts" "$dir/r6/cache" "$dir/r6/logs" "$dir/plugins"
  for entry in "$base"/r6/scripts/*; do
    [ -e "$entry" ] && cp -rL "$entry" "$dir/r6/scripts/"
  done
  # (scc 0.5 compiles in place when no .bk exists: a copy, never the cache's.)
  cp "$bundle" "$dir/r6/cache/final.redscripts"
  for entry in "$base"/red4ext/plugins/*; do
    # (A plugin with no script of its own: its folder stays empty.)
    if [ -n "$(find "$entry" -name '*.reds' -print -quit 2>/dev/null)" ]; then
      cp -r "$entry" "$dir/plugins/"
      printf '%s\n' "$dir/plugins/${entry##*/}"
    fi
  done >"$dir/paths.txt"
  # Ours as a release has them: the plugin's, named to scc by RED4ext
  # (plugin/src/main.cpp, AddScripts); in a folder of their own, for scc's
  # window to say "tandem" when they do not compile.
  mkdir -p "$dir/plugins/tandem/scripts"
  cp -r "$ours" "$dir/plugins/tandem/scripts/tandem"
  printf '%s\n' "$dir/plugins/tandem/scripts" >>"$dir/paths.txt"
  if [[ $version == 1.* ]] && [ -f "$dir/plugins/Codeware/Scripts/Codeware.Global.reds" ]; then
    # Codeware 1.22 does not compile on redscript 1.0 (cp2077-codeware#72: the
    # proxy mesh node's GetInnerNode overrides with another return type); its
    # fix waits for redscript 1.0 on Nexus. Renamed here as that fix does, so
    # the compile reaches our scripts' every stage.
    sed -i 's/func GetInnerNode(index: Int32) -> script_ref<worldCookedGenericProxyMeshInnerNode>/func GetProxyInnerNode(index: Int32) -> script_ref<worldCookedGenericProxyMeshInnerNode>/' \
      "$dir/plugins/Codeware/Scripts/Codeware.Global.reds"
  fi
  status=0
  # No display: no dialog (1.0's migration offer, its error report).
  (cd "$dir" && env -u DISPLAY -u WAYLAND_DISPLAY "$scc" -compile "$dir/r6/scripts" \
    -compilePathsFile "$dir/paths.txt" \
    -outputCacheFile "$dir/r6/cache/final.redscripts.modded") >"$dir/out.log" 2>&1 || status=$?
  # 0.5 logs to its output, 1.0 to r6/logs (its output: dialog helpers' noise).
  log=$dir/out.log
  [ -s "$dir/r6/logs/redscript_rCURRENT.log" ] && log=$dir/r6/logs/redscript_rCURRENT.log
  # One diagnostic per block: its first line and the lines up to the next.
  awk '
    /Compiling files in|Compiling [0-9]+ files/ { print; skip = 1; next }
    skip && /^\[/ { skip = 0 }
    !skip
  ' "$log" | paths "$dir" >"$dir/report"
  # Ours: a diagnostic whose location is in our tree.
  mine=$(awk -v ours="${ours#"$root"/}/" '
    /^\[(ERROR|WARN)/ { level = substr($1, 2); next }
    level != "" && index($0, "--> " ours) { count[level]++; level = "" }
    END { printf "%d %d", count["ERROR"], count["WARN"] }
  ' "$dir/report")
  errors=${mine% *}
  warnings=${mine#* }
  if [[ $version == 0.* ]]; then
    # 0.5: the game's verdict is scc's (any error anywhere stops every script).
    if [ "$status" -ne 0 ] || grep -q '^\[ERROR' "$dir/report"; then
      cat "$dir/report" >&2
      echo "scripts:check: FAILED on redscript $version, $(grep -c '^\[ERROR.*\] At ' "$dir/report" || true) error(s): the game would run no scripts" >&2
      failed=1
      continue
    fi
    # And what compiles and the VM misreads, seen in the compiled code: a
    # conditional's null written into a wref (its old object released as a
    # strong reference). The decompiler: built once, as tools/scripts-decompile.sh.
    cli=$cache/redscript/cli-$(sha256sum "$root/nix/redscript.nix" | cut -c1-12)
    if [ ! -x "$cli/bin/redscript-cli" ]; then
      echo "scripts:check: building the redscript decompiler (once)" >&2
      nix-build "$root" -A redscriptCli -o "$cli" --cores 8 --max-jobs 1 >&2
    fi
    "$cli/bin/redscript-cli" decompile -i "$dir/r6/cache/final.redscripts.modded" \
      -o "$dir/decompiled.reds" -m code -v >/dev/null 2>&1
    if ! python3 "$root/tools/scripts-wrefnull.py" "$dir/decompiled.reds" "$ours"; then
      failed=1
      continue
    fi
    if ! python3 "$root/tools/scripts-droppedref.py" "$dir/decompiled.reds" "$ours"; then
      failed=1
      continue
    fi
    if ! python3 "$root/tools/scripts-held.py" "$dir/decompiled.reds" "$ours"; then
      failed=1
      continue
    fi
    [ -z "${TANDEM_BUNDLE_OUT:-}" ] || cp "$dir/r6/cache/final.redscripts.modded" "$TANDEM_BUNDLE_OUT"
    built=$dir/r6/cache/final.redscripts.modded
    summary+=("redscript $version: ok, $(grep -c '^\[WARN' "$dir/report" || true) warning(s)")
  else
    # 1.0: ours must say no error, even one the game tolerates (1.0's
    # "allowed at runtime": a later version may refuse it); other mods'
    # errors are theirs (the player's mods, not updated for 1.0).
    if [ "$errors" -gt 0 ]; then
      ours_blocks ERROR "$dir/report" >&2
      echo "scripts:check: FAILED on redscript $version, $errors error(s) in our scripts" >&2
      failed=1
      continue
    fi
    ours_blocks WARN "$dir/report"
    others=$(grep -c '^\[ERROR.*\] error\[' "$dir/report" || true)
    summary+=("redscript $version: ok, $warnings warning(s) in ours${others:+, $others error(s) in other mods}")
  fi
done
[ "$failed" -eq 0 ] || exit 1
# Kept, unless one of our files changed meanwhile (which was compiled?). The
# other mods' half of the hash is their copy as refreshed above.
if [ -n "$before" ] && now=$(key) && [ "${now%-*}" = "${before%-*}" ]; then
  mkdir -p "$passes"
  find "$passes" -type f -mmin +720 -delete
  printf 'scripts:check: %s\n' "${summary[@]}" >"$passes/$now.summary" # (before the bundle: it says the pass is whole)
  cp "$built" "$work/passed" && mv "$work/passed" "$passes/$now.redscripts"
fi
for line in "${summary[@]}"; do echo "scripts:check: $line"; done
