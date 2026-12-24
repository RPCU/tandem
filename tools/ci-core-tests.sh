#!/usr/bin/env bash
# Every case of tandem-tests, once, on simulated time (testing.md): some ten
# seconds. Fails on a red case, on a case that did not run, and on one the
# sources have and the binary has not (a test file left out of the build).
#
#   tools/ci-core-tests.sh BINARY LOG
set -uo pipefail

bin=$(realpath "$1") log=$(realpath "$2")
here=$(realpath "$(dirname "$0")")
cd "$here/.." || exit
written=$(cat tests/*.cpp | grep -cE '^ *TEST_CASE\(')
built=$("$bin" --count | grep 'test cases' | grep -o '[0-9]\+$')

cd "$(dirname "$bin")" || exit
status=0
timeout 600 "$bin" --duration=true >"$log" 2>&1 || status=$?
summary=$(grep -a '^\[doctest\] test cases:' "$log" | tail -1)
read -r ran passed failed skipped < <(grep -oE '[0-9]+' <<<"$summary" | tr '\n' ' ') || true

grep -a '^clock: ' "$log"
echo "$written cases in tests/, $built in the binary, ${ran:-0} run: ${passed:-0} passed, ${failed:-?} failed, ${skipped:-?} not reached"
echo "of them $(grep -ac 'unset: skipped' "$log") need a real relay: they run in relay-loopback, on the machine's clock"
if [ "$status" != 0 ]; then
  # Every red case by name first: the details below are cut.
  red=$(python3 "$here/ci-verdicts.py" --failed "$log")
  echo "::error title=CORE TESTS RED::exit $status: $(grep -c FAILED <<<"$red") case(s): $(tr '\n' '|' <<<"$red" | cut -c1-900)"
  echo "$red"
  printf '## Core tests: red\n%s\n' "${red//FAILED /- FAILED }" >>"${GITHUB_STEP_SUMMARY:-/dev/null}"
  grep -aE -A6 'ERROR: |CRASHED|^virtual clock: ' "$log" | head -200
  tail -20 "$log"
  exit 1
fi
if [ "$written" != "$built" ] || [ "${ran:-0}" != "$built" ] || [ "${passed:-0}" != "$built" ]; then
  echo "::error::core tests: a case is missing ($written written, $built built, ${passed:-0} passed)"
  exit 1
fi
