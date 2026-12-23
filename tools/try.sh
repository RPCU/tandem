#!/usr/bin/env bash
# One question to the running games, answered in seconds: a command (or a few)
# to one game or both, the lines it brings, a line waited for, a picture. No
# deploy, no restart, no test reset: the games as they stand, in session or
# not. An answer from here is a hint, never a pass (scenarios are the tests).
#
#   tools/try.sh STEP...      STEP, in order:
#     TEXT                    a tandem command on our game (tools/game.sh cmd's)
#     c:TEXT | a:TEXT         on that instance
#     both:TEXT               on both, at the same moment
#     expect:[WHO:]REGEX      a line of that game's log since the first step
#                             (an ERE; -t seconds at most), else exit 1
#     none:[WHO:]REGEX        no such line since the first step, else exit 1
#     wait:SECONDS            let time pass
#     shot:[WHO:]NAME         a picture: .cache/instances/WHO/shots/NAME.png
#     @FILE                   its lines as steps (# and empty lines skipped)
#   -i NAME   our game (TANDEM_INSTANCE, a); -p NAME the other (TANDEM_PARTNER, c)
#   -t SECS   how long an expect waits (20)
#   -q SECS   the answer's lines are read until none came for this long (1)
#   -g REGEX  only these lines of the answers printed
#   -f        while a scenario runs too (its log then has our lines in it)
#   -n        dry: what would be done
#
#   tools/try.sh 'c:puppet hands 1' 'expect:c:puppet hands' shot:c:hands
#   tools/try.sh -g 'npc hash' 'both:npc hashes'
#
# Its last line is the verdict: "try: ok in 3 s" or "try: FAIL in 21 s: why".
# Only instances (tools/instance.sh), never the Steam game.
# shellcheck disable=SC2029 # (expanded here on purpose)
set -euo pipefail
cd "$(dirname "$0")/.."

host=${GAME_HOST:-anya}
ours=${TANDEM_INSTANCE:-a} other=${TANDEM_PARTNER:-c} limit=20 quiet=1 only='' force='' dry=''
usage() {
  sed -n '2,/^# Only instances/p' "$0" | sed 's/^# \{0,1\}//' >&2
  exit 2
}
while getopts i:p:t:q:g:fnh option; do
  case $option in
  i) ours=$OPTARG ;;
  p) other=$OPTARG ;;
  t) limit=$OPTARG ;;
  q) quiet=$OPTARG ;;
  g) only=$OPTARG ;;
  f) force=1 ;;
  n) dry=1 ;;
  *) usage ;;
  esac
done
shift $((OPTIND - 1))
[ $# -gt 0 ] || usage
for name in "$ours" "$other"; do
  [[ $name =~ ^[a-z0-9_-]+$ ]] && [ "$name" != main ] && [ "$name" != 0 ] || {
    echo "try: an instance's name, never the Steam game: $name" >&2
    exit 2
  }
done

ssh_mux=()
if [ "${TANDEM_SSH_MUX:-1}" != 0 ] && mkdir -p "$HOME/.cache/tandem"; then
  ssh_mux=(-o ControlMaster=auto -o "ControlPath=$HOME/.cache/tandem/ssh-%C" -o ControlPersist=300)
fi
remote() { ssh "${ssh_mux[@]}" "$host" "$@"; }

began=$(date +%s%N)
took() { awk -v a="$began" -v b="$(date +%s%N)" 'BEGIN { printf "%.1f", (b - a) / 1e9 }'; }
bad() {
  echo "try: FAIL in $(took) s: $*"
  exit 1
}

steps=()
for step in "$@"; do
  if [[ $step == @* ]]; then
    [ -f "${step#@}" ] || bad "no file ${step#@}"
    while IFS= read -r line; do
      [[ $line =~ ^[[:space:]]*(#|$) ]] || steps+=("$line")
    done <"${step#@}"
  else
    steps+=("$step")
  fi
done

# A scenario on the same games: its reset would sweep our setup away, and our
# command would land in its log.
if [ -z "$force$dry" ] && pgrep -f 'tools/scenario\.sh [a-z]' >/dev/null; then
  bad "a scenario runs from this machine: wait for its end, or -f to send beside it"
fi

declare -A dir_of=() log_of=() from_of=() seen_of=()
# open_game WHO: its folder and log, its lines from now on ours.
open_game() {
  local who=$1 got
  [ -z "${log_of[$who]:-}" ] || return 0
  dir_of[$who]=$(tools/instance.sh dir "$who") || bad "no instance $who"
  got=$(remote "cd '${dir_of[$who]}' && f=\$(ls -t red4ext/logs/tandem-*.log | head -1) && echo \"\$f \$(wc -l <\"\$f\")\"") || bad "no tandem log of $who"
  log_of[$who]=${got% *} from_of[$who]=${got##* } seen_of[$who]=${got##* }
}
# answer WHO: its lines not printed yet.
answer() {
  local who=$1 lines count
  # (Whole lines only: one still being written waits for the next read.)
  lines=$(remote "cd '${dir_of[$who]}' && n=\$(wc -l <'${log_of[$who]}') && sed -n '$((seen_of[$who] + 1)),'\"\$n\"'p' '${log_of[$who]}'; echo \"\$n\"") || bad "the log of $who cannot be read"
  count=${lines##*$'\n'}
  if [ "$count" = "$lines" ]; then lines=''; else lines=${lines%$'\n'*}; fi
  seen_of[$who]=$count
  [ -n "$lines" ] || return 0
  { if [ -n "$only" ]; then grep -aE -- "$only" || true; else cat; fi; } <<<"$lines" |
    tr -d '\r' | sed -E "s/^\[[0-9-]+ ([0-9:.]+)\] \[[a-z]+ *\] \[ *[0-9]+\] \[tandem\] /\1 /; s/^/$who| /"
}
# send WHO TEXT: taken by the game (10 s at most; one not taken is removed,
# never left for a later run), then its answer's lines until it is quiet.
send() {
  local who=$1 text=$2
  printf '%s\n' "$text" | remote "cd '${dir_of[$who]}' || exit 1; f=red4ext/plugins/tandem/tandem.cmd
    for i in \$(seq 100); do [ -e \$f ] || break; sleep 0.05; done; [ ! -e \$f ] || exit 3
    n=\$(wc -l <'${log_of[$who]}'); cat >\$f.new && mv -f \$f.new \$f
    for i in \$(seq 200); do [ -e \$f ] || break; sleep 0.05; done
    [ ! -e \$f ] || { rm -f \$f; exit 3; }
    still=0; for i in \$(seq 50); do sleep 0.1; m=\$(wc -l <'${log_of[$who]}')
      if [ \$m = \$n ]; then still=\$((still + 1)); else still=0 n=\$m; fi
      [ \$still -lt $(awk -v q="$quiet" 'BEGIN { print int(q * 10) }') ] || break; done"
}
since_first() { remote "cd '${dir_of[$1]}' && tail -n +$((from_of[$1] + 1)) '${log_of[$1]}'"; }

who_of() { # STEP's WHO: and rest, into $who and $rest
  who=$ours rest=$1
  case $1 in
  "$ours":*) rest=${1#*:} ;;
  "$other":*) who=$other rest=${1#*:} ;;
  esac
}

for step in "${steps[@]}"; do
  case $step in
  expect:*) kind=expect step=${step#*:} ;;
  none:*) kind=none step=${step#*:} ;;
  wait:*) kind=wait step=${step#*:} ;;
  shot:*) kind=shot step=${step#*:} ;;
  both:*) kind=both step=${step#*:} ;;
  *) kind=cmd ;;
  esac
  who_of "$step"
  [ "$kind" != both ] || rest=$step
  if [ -n "$dry" ]; then
    echo "$kind ${who}$([ "$kind" != both ] || echo "+$other"): $rest"
    continue
  fi
  [ "$kind" = wait ] || open_game "$who"
  case $kind in
  wait) sleep "$rest" ;;
  cmd)
    send "$who" "$rest" || bad "$who took no '$rest' within 10 s (not in a game, a loading screen, or frozen)"
    answer "$who"
    ;;
  both)
    open_game "$other"
    send "$ours" "$rest" &
    first=$!
    theirs=0
    send "$other" "$rest" || theirs=$?
    wait "$first" || bad "$ours took no '$rest' within 10 s"
    [ "$theirs" = 0 ] || bad "$other took no '$rest' within 10 s"
    answer "$ours"
    answer "$other"
    ;;
  expect)
    found='' start=$SECONDS
    while :; do
      said=$(since_first "$who") || bad "the log of $who cannot be read"
      found=$(tr -d '\r' <<<"$said" | grep -aE -- "$rest" | tail -1 || true)
      if [ -n "$found" ] || ((SECONDS - start >= limit)); then break; fi
      sleep 0.3
    done
    [ -n "$found" ] || bad "$who said no '$rest' in $limit s"
    echo "$who| ok: $found"
    ;;
  none)
    said=$(since_first "$who") || bad "the log of $who cannot be read"
    found=$(tr -d '\r' <<<"$said" | grep -aE -m1 -- "$rest" || true)
    [ -z "$found" ] || bad "$who said: $found"
    echo "$who| ok, none: $rest"
    ;;
  shot)
    said=$(TANDEM_INSTANCE=$who tools/game.sh shot "$rest") && [ -s "$said" ] || bad "no picture of $who"
    echo "$who| $said"
    ;;
  esac
done
[ -n "$dry" ] || echo "try: ok in $(took) s"
