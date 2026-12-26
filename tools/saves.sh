#!/usr/bin/env bash
# The library of saves test scenarios start from ("# save: NAME" in a
# scenario's header, tools/scenario.sh), so that a test needs less staging
# (docs/architecture/saves-library.md).
#
#   tools/saves.sh list            the saves (tools/saves/NAME.save) and which
#                                  are here
#   tools/saves.sh check           every manifest is whole (CI, no save needed)
#   tools/saves.sh have NAME       status 0: here, and its checksum holds
#   tools/saves.sh field NAME KEY  one line of its manifest
#   tools/saves.sh put NAME        the instance's own saves set aside, NAME the
#                                  only one its game finds
#   tools/saves.sh empty           the same with none at all (a new game's V)
#   tools/saves.sh back            its own saves back in their place
#   tools/saves.sh now             what is in place: own, empty or NAME
#   tools/saves.sh newest          the newest save in its folder, and when
#   tools/saves.sh take NAME       that newest save copied into the library,
#                                  its checksum, level and version written in
#                                  its manifest
#
# put, empty, back, now, newest and take act on TANDEM_INSTANCE (a), never on
# the player's Steam game, whose saves nothing here reads or writes. The
# saves themselves stay in ~/.cache/tandem/saves (TANDEM_SAVES), never in git.
#
# On the instance (its folder's run/): saves-kept (one copy of its own saves,
# made at the first put and never touched again), saves-own (they, while set
# aside), saves-made/TIME (what a test wrote beside a library save), save-now
# (NAME, its folder, its checksum). Stopped anywhere in between, the next put
# or back goes on from there.
# shellcheck disable=SC2016,SC2029 # (expanded on the game machine, or here on purpose)
set -euo pipefail
cd "$(dirname "$0")/.."
manifests=${TANDEM_SAVE_MANIFESTS:-tools/saves}
library=${TANDEM_SAVES:-$HOME/.cache/tandem/saves}
max_mb=${TANDEM_SAVES_MAX_MB:-1000}
host=${GAME_HOST:-anya}

die() {
  echo "saves: $*" >&2
  exit 1
}
remote() { ssh "$host" "$@"; }
manifest() {
  [[ $1 =~ ^[a-z][a-z0-9-]*$ ]] && [ -f "$manifests/$1.save" ] || die "no manifest $manifests/$1.save"
  echo "$manifests/$1.save"
}
field() {
  local file
  file=$(manifest "$1") || exit 1
  sed -n "s/^$2 *= *//p" "$file" | head -1
}
names() { find "$manifests" -maxdepth 1 -name '*.save' -printf '%f\n' | sed 's/\.save$//' | sort; }
# The one folder of a library save.
folder_of() { find "$library/$1" -mindepth 2 -maxdepth 2 -name sav.dat -printf '%h\n' 2>/dev/null | head -1; }
have() {
  local dir sum
  dir=$(folder_of "$1")
  [ -n "$dir" ] || return 1
  sum=$(field "$1" sha256)
  [ -n "$sum" ] && [ "$sum" = "$(sha256sum "$dir/sav.dat" | cut -d' ' -f1)" ]
}
# The instance's folder, asked once.
inst=''
instance() {
  local name=${TANDEM_INSTANCE:-a} dir
  [ "$name" != main ] && [ "$name" != 0 ] || die "never on the Steam game: its saves are the player's"
  dir=${GAME_DIR:-$(tools/instance.sh dir "$name")} || die "no instance $name"
  inst=$(dirname "$dir")
  remote "[ -f '$inst/.tandem-instance' ]" || die "$inst is no instance of tools/instance.sh"
}
# there VERB [FOLDER] [NAME]: tools/saves-there.sh on the game machine; a
# new save comes to it as a tar on stdin.
there() {
  [ -n "$inst" ] || instance
  remote "bash -c $(printf %q "$(<tools/saves-there.sh)") saves $(printf '%q ' "$inst" "$@")"
}

check() {
  local bad=0 name key value file
  while read -r name; do
    file=$manifests/$name.save
    for key in serves story place made; do
      [ -n "$(field "$name" "$key")" ] || {
        echo "saves: $file: no '$key ='"
        bad=1
      }
    done
    value=$(field "$name" place)
    [[ $value =~ ^(none|-?[0-9.]+( -?[0-9.]+){2,3})$ ]] || {
      echo "saves: $file: place '$value': none, or X Y Z [YAW]"
      bad=1
    }
    value=$(field "$name" sha256)
    [[ -z $value || $value =~ ^[0-9a-f]{64}$ ]] || {
      echo "saves: $file: sha256 '$value'"
      bad=1
    }
    for value in $(field "$name" serves); do
      [ -f "tools/scenarios/$value.sh" ] || {
        echo "saves: $file: serves $value: no such scenario"
        bad=1
      }
    done
  done < <(names)
  # A header names a manifest.
  while read -r file name; do
    [ -f "$manifests/$name.save" ] || {
      echo "saves: $file: save $name has no manifest"
      bad=1
    }
  done < <(grep -oE '^# (partner )?save: [^ ]+' tools/scenarios/*.sh | sed -E 's/:# (partner )?save: / /')
  [ "$bad" = 0 ] || exit 1
  echo "saves: $(names | wc -l) manifest(s) whole"
}

verb=${1:-list}
shift || true
case $verb in
list)
  while read -r name; do
    if have "$name"; then here='here      '; elif [ -n "$(folder_of "$name")" ]; then here='OTHER FILE'; else here='not made  '; fi
    printf '%-10s %s %s\n' "$name" "$here" "$(field "$name" story)"
  done < <(names)
  ;;
check) check ;;
have) have "${1:?a save}" ;;
field) field "${1:?a save}" "${2:?a key}" ;;
put)
  have "${1:?a save}" || die "$1 is not in the library, or is not the file its manifest names"
  dir=$(folder_of "$1")
  tar -C "$(dirname "$dir")" -cf - "$(basename "$dir")" | there put "$(basename "$dir")" "$1"
  ;;
empty | back | now | newest) there "$verb" </dev/null ;;
take)
  name=${1:?a save}
  file=$(manifest "$name")
  used=$(du -sm "$library" 2>/dev/null | cut -f1 || true)
  [ "${used:-0}" -lt "$max_mb" ] || die "the library holds $used MB ($max_mb at most)"
  folder=$(there newest </dev/null | cut -d' ' -f1)
  [ -n "$folder" ] || die "no save in the instance's folder"
  mkdir -p "$library"
  new=$(mktemp -d "$library/.new.XXXXXX")
  there take "$folder" </dev/null | tar -C "$new" -xf -
  [ -s "$new/$folder/sav.dat" ] || die "the save did not arrive (what came: $new)"
  # Level and version, from the save's own words; nothing else of them.
  read -r level version < <(python3 -I tools/save-meta.py "$new/$folder")
  sum=$(sha256sum "$new/$folder/sav.dat" | cut -d' ' -f1)
  # (The one before is kept beside it, once.)
  if [ -d "$library/$name" ]; then
    [ ! -d "$library/.old-$name" ] || rm -rf "${library:?}/.old-${name:?}"
    mv -T "$library/$name" "$library/.old-$name"
  fi
  mv -T "$new" "$library/$name"
  sed -i '/^\(sha256\|level\|game\|taken\) *=/d' "$file"
  printf 'level = %s\ngame = %s\ntaken = %s\nsha256 = %s\n' "$level" "$version" "$(date +%F)" "$sum" >>"$file"
  echo "saves: $name taken ($folder, level $level, game $version, $(du -sh "$library/$name" | cut -f1)): commit $file"
  ;;
*) die "no verb $verb (list, check, have, field, put, empty, back, now, newest, take)" ;;
esac
