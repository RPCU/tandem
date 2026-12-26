#!/usr/bin/env bash
# tools/saves.sh's side on the game machine (sent there as text, never run
# by hand): INSTANCE-FOLDER VERB [SAVE-FOLDER] [NAME]. It writes in that
# instance's save folder and its run/ only.
set -euo pipefail
inst=${1:?} verb=${2:?} folder=${3:-} name=${4:-}
die() {
  echo "saves: $*" >&2
  exit 1
}
[ -f "$inst/.tandem-instance" ] || die "$inst is no instance"
saves="$inst/compatdata/pfx/drive_c/users/steamuser/Saved Games/CD Projekt Red/Cyberpunk 2077"
run=$inst/run
# Nothing of ours there: nothing to put back.
if [ "$verb" = back ] && [ ! -d "$run/saves-own" ] && [ ! -d "$run/saves-own.part" ] && [ ! -e "$run/save-now" ]; then exit 0; fi
[ -d "$saves" ] || die "no $saves"
case $(realpath "$saves") in "$(realpath "$inst")"/*) ;; *) die "$saves is outside $inst" ;; esac
mkdir -p "$run"
each() { find "$1" -mindepth 1 -maxdepth 1 -type d; }
move_all() { # FROM TO: every folder of FROM into TO, none written over
  local d
  while IFS= read -r d; do mv -n -- "$d" "$2/"; done < <(each "$1")
  [ -z "$(each "$1")" ] || die "some saves are still in $1 (there is one of that name in $2)"
}
# With its own saves aside, what the folder holds is the library save (a copy)
# or what a test wrote: moved out, never deleted but for that copy.
clear_out() {
  local was made
  was=$(sed -n 2p "$run/save-now" 2>/dev/null || true)
  if [ -n "$was" ] && [ -f "$saves/$was/sav.dat" ] &&
    [ "$(sha256sum "$saves/$was/sav.dat" | cut -d' ' -f1)" = "$(sed -n 3p "$run/save-now")" ]; then
    rm -rf --one-file-system -- "${saves:?}/${was:?}"
  fi
  if [ -n "$(each "$saves")" ]; then
    made=$run/saves-made/$(date +%Y%m%d-%H%M%S)-$$
    mkdir -p "$made"
    move_all "$saves" "$made"
  fi
  rm -f -- "${run:?}/save-now"
}
aside() {
  if [ -d "$run/saves-own" ]; then
    clear_out
    return
  fi
  # One copy of them, kept for good.
  if [ ! -e "$run/saves-kept" ] && [ ! -d "$run/saves-own.part" ]; then
    mkdir -p "$run/saves-kept.part"
    cp -a --reflink=auto "$saves/." "$run/saves-kept.part/"
    mv -T "$run/saves-kept.part" "$run/saves-kept"
  fi
  mkdir -p "$run/saves-own.part"
  move_all "$saves" "$run/saves-own.part"
  mv -T "$run/saves-own.part" "$run/saves-own"
}
case $verb in
put)
  case $folder in '' | */* | .*) die "folder name '$folder'" ;; esac
  in=$(mktemp -d "$run/save-in.XXXXXX")
  tar -C "$in" -xf -
  [ -s "$in/$folder/sav.dat" ] || die "the save did not arrive"
  aside
  printf '%s\n%s\n%s\n' "$name" "$folder" "$(sha256sum "$in/$folder/sav.dat" | cut -d' ' -f1)" >"$run/save-now"
  mv -T "$in/$folder" "$saves/$folder"
  rmdir "$in"
  ;;
empty)
  aside
  echo empty >"$run/save-now"
  ;;
back)
  # (.part: all of them its own, some here, some there; stopped in between,
  # the next put or back goes on.)
  if [ -d "$run/saves-own" ]; then
    clear_out
    mv -T "$run/saves-own" "$run/saves-own.part"
  fi
  if [ -d "$run/saves-own.part" ]; then
    move_all "$run/saves-own.part" "$saves"
    rmdir "$run/saves-own.part"
  fi
  rm -f -- "${run:?}/save-now"
  ;;
now) if [ -f "$run/save-now" ]; then head -1 "$run/save-now"; else echo own; fi ;;
newest)
  find "$saves" -mindepth 2 -maxdepth 2 -name sav.dat -printf '%T@ %h\n' | sort -n | tail -1 |
    while read -r at dir; do echo "${dir##*/} $at"; done
  ;;
take)
  # The instance's own saves began as a copy of the player's: never taken.
  [ -d "$run/saves-own" ] || die "the instance's own saves are in place: none of them is ever taken into the library (put or empty first)"
  [ -s "$saves/$folder/sav.dat" ] || die "no save '$folder'"
  cd "$saves"
  files=("$folder/sav.dat")
  for f in "$folder"/metadata.*.json "$folder/screenshot.png"; do [ ! -f "$f" ] || files+=("$f"); done
  tar -cf - -- "${files[@]}"
  ;;
*) die "no verb $verb" ;;
esac
