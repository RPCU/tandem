# shellcheck shell=bash disable=SC2154 # ($instance: the caller's)
# The mock players this machine runs for a game: by process id, never by
# name. Sourced by tools/game.sh and tools/scenario.sh with $instance set.
# Each one started is written down (its pid and kernel start time: together
# they never name another process) in ~/.cache/tandem/peers/INSTANCE, and
# only those written there are stopped. By name and instance alone, a test of
# the harness with stand-in games called "a" ended the real a's mock player
# in the middle of a proof (2026-12-24 06:43).
# (TANDEM_PEER_OF, the mark in their environment, is for worktrees whose
# harness still finds them by it; here it only tells one of those is there.)
export TANDEM_PEER_OF=$instance
peers_file=${XDG_CACHE_HOME:-$HOME/.cache}/tandem/peers/$instance
# (Nothing for one that ended and that nobody has collected yet.)
peer_start() { sed 's/.*) //' "/proc/$1/stat" 2>/dev/null | awk '$1 != "Z" { print $20 }'; }
# peers_alive: "PID START" of those that still run.
peers_alive() {
  local pid start
  [ -f "$peers_file" ] || return 0
  while read -r pid start; do
    [ -z "$start" ] || [ "$(peer_start "$pid")" != "$start" ] || echo "$pid $start"
  done <"$peers_file"
}
# peer_started PID: right after its start.
peer_started() {
  local start alive
  start=$(peer_start "$1")
  [ -n "$start" ] || return 0
  alive=$(peers_alive)
  mkdir -p "${peers_file%/*}"
  printf '%s\n' ${alive:+"$alive"} "$1 $start" >"$peers_file.$$" && mv -f "$peers_file.$$" "$peers_file"
}
# own_peers PGREP-ARGS (-x tandem-peer, -f PATTERN): the pids of ours among
# those pgrep finds.
own_peers() {
  local found pid
  found=" $(pgrep "$@" 2>/dev/null | tr '\n' ' ')"
  while read -r pid _; do
    [ -n "$pid" ] && [[ $found == *" $pid "* ]] && echo "$pid"
  done < <(peers_alive)
  return 0
}
# foreign_peer: "PID, from FOLDER" of a mock player marked as this game's
# that is not written down here: another harness's, never stopped from here.
# (This game's own only: one marked as the partner's is not looked for.)
foreign_peer() {
  local ours pid
  ours=" $(own_peers -x tandem-peer | tr '\n' ' ')"
  for pid in $(pgrep -x tandem-peer 2>/dev/null); do
    [[ $ours != *" $pid "* ]] || continue
    grep -qxF "TANDEM_PEER_OF=$instance" < <(tr '\0' '\n' <"/proc/$pid/environ" 2>/dev/null) || continue
    echo "$pid, from $(readlink "/proc/$pid/cwd" 2>/dev/null || echo '?')"
    return 0
  done
  return 1
}
