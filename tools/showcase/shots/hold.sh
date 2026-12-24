# shellcheck shell=bash disable=SC2154,SC2034
# hold.sh (a142, 19:2x, the coordinator's order): the test's teleport does not hold V while the ground streams in (calls 21, 37, optics 23, 38).
# For the takes: a staging teleport that does not hold is made again after 5 s, up to three more times, on both games, before the recording.
# The landing fallback such a fall registers is allowed (it is the staging's, not the scene's).
# shellcheck shell=bash
allow_fallback 'landing lost'
eval "$(declare -f at | sed '1s/^at /_hold_orig_at /')"
at() {
  [ "${2:-}" = try ] && {
    _hold_orig_at "$@"
    return
  }
  local n
  for n in 1 2 3; do
    _hold_orig_at "$1" try && return 0
    echo "  (hold: our V not at $1: teleported again after 5 s, try $((n + 1)))"
    sleep 5
  done
  _hold_orig_at "$1"
}
pat() {
  local where x y z start=$SECONDS line from status n
  where=$(spot "$1") || fail "no fixture '$1' in $fixture_file"
  read -r x y z _ <<<"$where"
  # (the coordinator, 19:3x: a blind 250 m teleport fails for Rook at 1080p) Rook brought beside Nova first by the regroup path,
  # which holds V until it stands, once a shot; the short hop to the spot after it lands on loaded ground
  if [ -z "${_hold_regrouped:-}" ]; then
    _hold_regrouped=1
    # (marks first: the session's own join said "travel: arrived next to" already; call 41 hopped Rook during the regroup's loading screen)
    mark
    pmark
    cmd regroup offer
    expect 'travel: offered everyone to join us \(offer [0-9]+, reason 1\)' 10
    # Rook near Nova already (revive 24, test field): the offer is not shown ("together already"), the hop alone
    local _w _seen=''
    for _w in $(seq 1 15); do
      psynced 2>/dev/null || true
      if psince | grep -aq 'travel: showing offer [0-9]* of Nova'; then
        _seen=show
        break
      fi
      if psince | grep -aq 'not shown: together already'; then
        _seen=together
        break
      fi
      sleep 1
    done
    if [ "$_seen" = together ]; then
      echo "  (hold: Rook beside Nova already: no regroup, the hop alone)"
    else
      expect_partner 'travel: showing offer [0-9]+ of Nova' 5
      pcmd regroup accept
      expect_partner 'travel: arrived next to Nova' 60
      expect_partner 'travel: screen restored' 10
      pause 3 # settle: the travel's own landing over before the hop
      echo "  (hold: Rook brought beside Nova by the regroup path)"
    fi
  fi
  for n in 1 2 3; do
    status=0
    from=$(psettled_lines)
    pcmd teleport "$where"
    from=$(settled_before partner "$from")
    line=$(await_settled partner "$from" "$x" "$y" "$z" 60 first) || status=$?
    if [ "$status" = 0 ]; then
      echo "  partner at $1 ($where) in $((SECONDS - start)) s (try $n)"
      return 0
    fi
    [ "$status" = 3 ] || break
    echo "  (hold: the partner settled at ${line##*settled at } instead of $1: teleported again after 5 s, try $((n + 1)))"
    sleep 5
  done
  [ "$status" != 3 ] || fail "the partner's V did not come to $1 ($where) in 3 tries: settled at ${line##*settled at } instead"
  line=$(psince | grep -F 'teleport: settled at ' | tail -n +$((from + 1)) | tail -1 || true)
  fail "the partner's V did not come to $1 ($where) within 60 s (last: ${line:-not settled})"
}
# (the coordinator, 19:4x) every take's clips kept, passed or failed: the eyes decide; a failed shot's recorders stopped and fetched
trap 'for s in "${recording[@]}"; do tools/showcase/record.sh stop "$(instance_of "$s")" >/dev/null 2>&1 || true; tools/showcase/record.sh fetch "$(instance_of "$s")" "$name-$take-$s" >/dev/null 2>&1 || true; done; mirrors_stop; relay_stop' EXIT

# showcase_skip HOURS, patient (the coordinator, 20:2x): a fresh game's V may not skip yet (the game's own rule, reason 2):
# the ask goes again every 10 s, up to 4 min, until Rook's game shows the prompt; then as before
showcase_skip() {
  local n
  for n in $(seq 1 24); do
    mark
    pmark
    cmd skip ask "$1"
    expect 'activities: asked to skip [0-9]+ -> [0-9]+ s' 5
    local i got=''
    for i in $(seq 1 12); do
      psynced 2>/dev/null || true
      if psince | grep -aq 'activities: player 1 asks to skip'; then
        got=ask
        break
      fi
      if psince | grep -aq 'declined: our V cannot skip now'; then
        got=no
        break
      fi
      sleep 1
    done
    [ "$got" = ask ] && break
    echo "  hold: Rook's V cannot skip yet (try $n): asked again in 10 s"
    pause 10
  done
  expect_partner 'activities: player 1 asks to skip' 10
  pcmd skip accept
  expect 'activities: time skip [0-9]+ of player 1 ended: applied' 20
  pause 30
}
