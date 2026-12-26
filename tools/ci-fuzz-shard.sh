#!/usr/bin/env bash
# One shard of the Fuzz workflow (.github/workflows/fuzz.yaml), several to a
# runner: SEEDS seeds of simulated games, its own by its number.
#
#   tools/ci-fuzz-shard.sh SHARD PEER     (env SEEDS, SECONDS_EACH, FIRST and
#                                          CLOCK: simulated or real)
#
# Leaves fuzz-coverage/shard-SHARD.txt (the message types its games never sent
# nor heard, for the coverage job) and, when a seed failed,
# fuzz-failed/shard-SHARD/ (its golden traces and the shard's whole log).
set -euo pipefail

case ${CLOCK:?} in
simulated) clock=() ;;
real) clock=(--real-time) ;;
*) echo "CLOCK=$CLOCK: simulated or real" >&2 && exit 2 ;;
esac

shard=$1 peer=$2
mix=() kept_seeds=()
case $shard in
# The mix: in every seed a guest's link is cut and another guest joins around
# the moment the host loads a save (sim.md, "The mix"). Short, so more of
# them: on simulated time four times as many, the machine clock's first.
mix[0-3])
  players=4 mix=(--mix) SECONDS_EACH=12 SEEDS=$((SEEDS * 8 / 5))
  [ "$CLOCK" = simulated ] && SEEDS=$((SEEDS * 4))
  # Seeds that found something once (2026-12-24), as they were.
  [ "$shard" = mix0 ] && kept_seeds=(10069 10219 10531 20077 20413 30019 30319)
  ;;
# The storm: the host's line gone past the timeout for everybody (sim.md).
storm[0-3])
  players=4 mix=(--storm) SECONDS_EACH=36
  [ "$shard" = storm0 ] && players=3
  [ "$CLOCK" = simulated ] && SEEDS=$((SEEDS * 4))
  ;;
0 | 1 | 2) players=2 ;;
3 | 4) players=3 ;;
*) players=4 ;;
esac
case $shard in
mix*) number=$((${shard#mix} + 20)) ;;
storm*) number=$((${shard#storm} + 30)) ;;
*) number=$shard ;;
esac
# shellcheck disable=SC2153 # (from the workflow)
first=$((FIRST + number * 1000)) log=fuzz-$shard.log kept=fuzz-failed/shard-$shard
summary=${GITHUB_STEP_SUMMARY:-/dev/null}
mkdir -p fuzz-coverage

echo "shard $shard: seeds $first..$((first + SEEDS - 1)), $SECONDS_EACH s each, $players players, $CLOCK clock"
set +e
fuzz() { # SEEDS FIRST ARGS...
  local seeds=$1 first=$2
  shift 2
  "$peer" sim-fuzz "${clock[@]}" --players "$players" --seeds "$seeds" --first "$first" \
    --seconds "$SECONDS_EACH" --pace 4 --quiet --keep-failed "$kept" "$@" 2>&1 |
    tee -a "$log" | sed -u "s/^/$shard| /"
  return "${PIPESTATUS[0]}"
}
: >"$log"
fuzz "$SEEDS" "$first" "${mix[@]}"
status=$?
for seed in "${kept_seeds[@]}"; do
  fuzz 1 "$seed" || status=$?
done
set -e
# The mix's subject must have happened, or its green says nothing.
if [ "${mix[*]}" = --mix ]; then
  read -r cut of join < <(sed -nE "s/.*cut link in ([0-9]+) of ([0-9]+) seed\(s\), of a guest's join in ([0-9]+)/\1 \2 \3/p" "$log" | head -1) || true
  if [ $((${cut:-0} * 4)) -lt $((${of:-1} * 3)) ] || [ $((${join:-0} * 4)) -lt $((${of:-1} * 3)) ]; then
    echo "::error::$CLOCK clock, shard $shard: the host's load met a cut link in ${cut:-0} and a join in ${join:-0} of ${of:-?} seeds, fewer than three in four"
    status=${status/#0/1}
  fi
fi

if [ "${mix[*]}" = --storm ]; then
  lost=$(sed -nE "s/.*line gone: ([0-9]+) guest.*/\1/p" "$log" | head -1)
  # Each seed has two guests or three in the session as it begins.
  if [ "${lost:-0}" -lt "$SEEDS" ]; then
    echo "::error::$CLOCK clock, shard $shard: ${lost:-0} guests lost the session in $SEEDS seeds"
    status=${status/#0/1}
  fi
fi

{
  grep -E 'sim-fuzz: (soak|the host loaded|the host.s line gone|[0-9]+ of)' "$log" || true
  # Each failed seed: what it found and the command that plays it again
  # (the artifact holds its traces and its log).
  grep -E 'FAILED|sim-fuzz:   ' "$log" || true
} | sed "s/^/$CLOCK clock, shard $shard: /" >>"$summary"
# None written: no report, a crash.
if line=$(grep -oP 'never crossed either way: \K.*' "$log" | head -1) && [ -n "$line" ]; then
  tr ' ' '\n' <<<"$line" | grep -vx -- '-' >"fuzz-coverage/shard-$shard.txt" || true
fi
if [ -d "$kept" ]; then cp "$log" "$kept/fuzz.log"; fi
if [ "$status" = 0 ]; then exit 0; fi
# A sanitizer's report or a crash: named as one.
if [ "$status" != 1 ] || grep -qE 'AddressSanitizer|LeakSanitizer|runtime error' "$log"; then
  echo "::error::$CLOCK clock, shard $shard: a sanitizer report or a crash (status $status)"
fi
# Any failed seed fails the shard, a party's as a pair's, with a finding or
# without one (seed 4023 failed on its guests' return alone, no finding, and
# its shard passed while parties had a list of known findings).
exit 1
