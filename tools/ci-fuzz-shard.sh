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
case $shard in
0 | 1 | 2) players=2 ;;
3 | 4) players=3 ;;
*) players=4 ;;
esac
# shellcheck disable=SC2153 # (from the workflow)
first=$((FIRST + shard * 1000)) log=fuzz-$shard.log kept=fuzz-failed/shard-$shard
summary=${GITHUB_STEP_SUMMARY:-/dev/null}
mkdir -p fuzz-coverage

echo "shard $shard: seeds $first..$((first + SEEDS - 1)), $SECONDS_EACH s each, $players players, $CLOCK clock"
set +e
"$peer" sim-fuzz "${clock[@]}" --players "$players" --seeds "$SEEDS" --first "$first" \
  --seconds "$SECONDS_EACH" --pace 4 --quiet --keep-failed "$kept" 2>&1 |
  tee "$log" | sed -u "s/^/$shard| /"
status=${PIPESTATUS[0]}
set -e

{
  grep -E 'sim-fuzz: (soak|[0-9]+ of)' "$log" || true
  # Each failed seed: what it found and the command that plays it again
  # (the artifact holds its traces and its log).
  grep -E 'FAILED|sim-fuzz:   ' "$log" || true
} | sed "s/^/$CLOCK clock, shard $shard: /" >>"$summary"
# None written: no report, a crash.
if line=$(grep -oP 'never crossed either way: \K.*' "$log" | tail -1) && [ -n "$line" ]; then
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
