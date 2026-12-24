#!/usr/bin/env bash
# The teaser's seven shots in one go, nobody at the keyboard: instance a
# hosts (Nova), instance c joins (Rook), every shot recorded on both games
# at once with each game's own sound (the split screen: both views of one
# moment, synced afterwards by their sound, trailer.sh soundsync). Only with
# the go-ahead for the games (AGENTS.md, "The game machine"); our own
# instances only, never the Steam game.
#
#   tools/showcase/film.sh [SHOT...]   the shots (default: all seven, most
#                                      important first), then the instances
#                                      back as they were
#   tools/showcase/film.sh plan        what each shot takes, nothing run
#
# Before: both instances stopped, their saves copied aside on the game
# machine (run/saves-before-film), the shoot's settings (record.sh prep).
# After, whatever happened (an exit trap): both stopped, the tests' settings
# back (shoot.sh done), the saves put back as they were (rsync --delete from
# the copy, compared), the copy removed once they match.
#
# Each shot: tools/showcase/shoot.sh SHOT TAKE (its scenario, its checks),
# its two clips fetched to .cache/showcase/clips/SHOT-TAKE-{ours,partner}.mkv,
# each checked for a picture and a sound, the two synced by their sound, and
# looked at full size for the raw marker text (trailer.sh marks). Then,
# while the games still stand there, the take is held for a look: a file
# .cache/showcase/film/SHOT.verdict saying "again" films it once more, "ok"
# (or nothing within FILM_REVIEW seconds, 300; 0: no wait) goes on. A shot
# whose scenario fails is filmed once more at once (FILM_RETRIES, 1).
#
# The build: the commit's tandem.dll in build/windows/plugin (CI's artifact
# or tools/remote.sh build:plugin), deployed as is (TANDEM_PREBUILT=1).
# Environment: SHOWCASE_HOST (a), SHOWCASE_PARTNER (c), GAME_HOST (anya),
# FILM_REVIEW, FILM_RETRIES, FILM_TAKE (the first take's number: the next
# free one by default).
# shellcheck disable=SC2029 # the game machine's paths, written here
set -euo pipefail
cd "$(dirname "$0")/../.."
host=${GAME_HOST:-anya}
host_instance=${SHOWCASE_HOST:-a}
partner_instance=${SHOWCASE_PARTNER:-c}
review=${FILM_REVIEW:-300}
retries=${FILM_RETRIES:-1}
clips=.cache/showcase/clips
films=.cache/showcase/film
mkdir -p "$clips" "$films"
export TANDEM_PREBUILT=${TANDEM_PREBUILT:-1}

# SHOT  what it gives the cut (its marked place)  seconds recorded  minutes in all
plan=(
  "pillion|todo-pillion: riding pillion, the passenger looking around|40|6"
  "fightreal|todo-fire: the fight with real fire|25|6"
  "faces|todo-faces: a woman's V and a man's, their own faces|12|5"
  "call|todo-ring: the call, Rook's screen ringing (and the trade)|45|7"
  "revive|todo-revive: Rook reviving Nova|18|5"
  "seathack|todo-seathack: quickhacks from the passenger seat|12|6"
  "optics2|todo-optics: hacking through the partner's eyes|25|6"
)
# H.264 at QP 16, 1080p60: some 10 MB a second a game, two games a shot.
mb_per_second=20

field() { awk -F'|' -v n="$2" -v s="$1" '$1 == s { print $n }' < <(printf '%s\n' "${plan[@]}"); }

if [ "${1:-}" = plan ]; then
  total_s=0 total_m=0
  printf '%-10s %5s %6s %7s  %s\n' SHOT REC_S MIN DISK_MB 'FOR'
  for row in "${plan[@]}"; do
    IFS='|' read -r shot what secs mins <<<"$row"
    printf '%-10s %5s %6s %7s  %s\n' "$shot" "$secs" "$mins" $((secs * mb_per_second)) "$what"
    total_s=$((total_s + secs)) total_m=$((total_m + mins))
  done
  printf '%-10s %5s %6s %7s  (a retake adds its shot again; start and end: some 6 min)\n' all "$total_s" "$total_m" $((total_s * mb_per_second))
  exit 0
fi
if [ "${1:-}" = -h ] || [ "${1:-}" = --help ]; then
  sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'
  exit 0
fi

shots=("$@")
if [ ${#shots[@]} -eq 0 ]; then
  for row in "${plan[@]}"; do shots+=("${row%%|*}"); done
fi
for shot in "${shots[@]}"; do
  [ -f "tools/showcase/shots/$shot.sh" ] || {
    echo "film: no shot $shot (tools/showcase/shots)" >&2
    exit 1
  }
done

say() { echo "film: $*" >&2; }
inst_root=/data/Steam/tandem-instances
saves_in='compatdata/pfx/drive_c/users/steamuser/Saved Games/CD Projekt Red/Cyberpunk 2077'

# The player's own game running: no filming (its machine, its GPU).
if tools/instance.sh who 2>/dev/null | grep -q "the player's"; then
  say "the player's game runs on $host: not now"
  exit 1
fi

stop_both() {
  local name
  for name in "$host_instance" "$partner_instance"; do
    TANDEM_INSTANCE=$name tools/game.sh stop >/dev/null 2>&1 || true
  done
}

# The saves of both instances copied aside, then put back at the end.
saved=0
save_aside() {
  local name
  for name in "$host_instance" "$partner_instance"; do
    ssh "$host" "set -e; i='$inst_root/$name'; mkdir -p \"\$i/run\"; rm -rf \"\$i/run/saves-before-film\"; cp -a \"\$i/$saves_in\" \"\$i/run/saves-before-film\"" ||
      {
        say "the saves of instance $name could not be copied aside: nothing filmed"
        exit 1
      }
    say "instance $name: its saves copied aside ($(ssh "$host" "ls '$inst_root/$name/run/saves-before-film' | wc -l") entries)"
  done
  saved=1
}
put_back() {
  local name same
  [ "$saved" = 1 ] || return 0
  for name in "$host_instance" "$partner_instance"; do
    same=$(ssh "$host" "set -e; i='$inst_root/$name'; rsync -a --delete \"\$i/run/saves-before-film/\" \"\$i/$saves_in/\"; diff -rq \"\$i/run/saves-before-film\" \"\$i/$saves_in\" >/dev/null && echo same || echo differs")
    if [ "$same" = same ]; then
      ssh "$host" "rm -rf '$inst_root/$name/run/saves-before-film'"
      say "instance $name: its saves back as they were"
    else
      say "instance $name: its saves DIFFER from the copy: kept in $inst_root/$name/run/saves-before-film"
    fi
  done
}

finish() {
  local status=$?
  say "putting the instances back"
  stop_both
  tools/showcase/shoot.sh 'done' >/dev/null 2>&1 || say "shoot.sh done failed: the tests' settings by hand (tools/instance.sh settings)"
  put_back
  say "the summary: $films/summary.txt"
  cat "$films/summary.txt" >&2 2>/dev/null || true
  exit "$status"
}

next_take() {
  local shot=$1 n=${FILM_TAKE:-1}
  while ls "$clips/$shot-$n-"*.mkv >/dev/null 2>&1; do n=$((n + 1)); done
  echo "$n"
}

# check SHOT TAKE: the two clips there, each with a picture and a sound;
# their sync; the marks scan. One line for the summary.
check() {
  local shot=$1 take=$2 side f streams line="" sync
  for side in ours partner; do
    f="$clips/$shot-$take-$side.mkv"
    if [ ! -s "$f" ]; then
      line+=" $side: no clip;"
      continue
    fi
    streams=$(ffprobe -v error -show_entries stream=codec_type -of csv=p=0 "$f" 2>/dev/null | sort -u | tr '\n' ' ')
    line+=" $side: $(ffprobe -v error -show_entries format=duration -of csv=p=0 "$f" 2>/dev/null | cut -c1-5) s, $streams;"
  done
  if [ -s "$clips/$shot-$take-ours.mkv" ] && [ -s "$clips/$shot-$take-partner.mkv" ]; then
    sync=$("${heavy[@]}" tools/showcase/trailer.sh soundsync "$clips/$shot-$take-ours.mkv" "$clips/$shot-$take-partner.mkv" 2>/dev/null | head -1)
    line+=" sync: ${sync:-none};"
    for side in ours partner; do
      line+=" marks $side: $("${heavy[@]}" tools/showcase/trailer.sh marks "$PWD/$clips/$shot-$take-$side.mkv" 5 2>/dev/null | grep -E 'raw text|doubled' | sed 's/^ *//' | tr '\n' ' ');"
    done
  fi
  echo "$line"
}

# The laptop's heavy-command slots, when it has them (marks, soundsync).
heavy=()
[ ! -x "$HOME/.cache/tandem/coord/heavy.sh" ] || heavy=(env HEAVY_RELEASE=1 "$HOME/.cache/tandem/coord/heavy.sh")
# Clips are checked with the shell's ffprobe: trailer.sh's otherwise.
command -v ffprobe >/dev/null || PATH="$(nix build --no-link --print-out-paths nixpkgs#ffmpeg.bin | tail -1)/bin:$PATH"

: >"$films/summary.txt"
trap finish EXIT
stop_both
save_aside
tools/showcase/shoot.sh prep
for shot in "${shots[@]}"; do
  attempts=0
  while :; do
    take=$(next_take "$shot")
    rm -f "$films/$shot.verdict"
    say "$shot, take $take: $(field "$shot" 2) ($(field "$shot" 3) s recorded, some $(field "$shot" 4) min)"
    started=$SECONDS
    if tools/showcase/shoot.sh "$shot" "$take" >"$films/$shot-$take.log" 2>&1; then result=passed; else result=FAILED; fi
    line="$shot take $take: $result in $(((SECONDS - started) / 60)) min;$(check "$shot" "$take")"
    echo "$line" | tee -a "$films/summary.txt" >&2
    if [ "$result" = FAILED ]; then
      tail -5 "$films/$shot-$take.log" | sed 's/^/  /' >&2
      if [ "$attempts" -lt "$retries" ]; then
        attempts=$((attempts + 1))
        say "$shot failed: once more"
        continue
      fi
      break
    fi
    # Held for a look while the games stand: "again" films it once more.
    verdict=ok
    if [ "$review" -gt 0 ]; then
      say "$shot take $take: waiting up to $review s for $films/$shot.verdict (ok | again)"
      waited=0
      while [ ! -s "$films/$shot.verdict" ] && [ "$waited" -lt "$review" ]; do
        sleep 5
        waited=$((waited + 5))
      done
      [ -s "$films/$shot.verdict" ] && verdict=$(head -1 "$films/$shot.verdict")
    fi
    say "$shot take $take: $verdict"
    echo "  verdict: $verdict" >>"$films/summary.txt"
    [ "$verdict" = again ] || break
  done
done
