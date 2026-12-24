#!/usr/bin/env bash
# tandem-tests on the machine's clock, in slices side by side on one CI
# runner: its cases are sessions over loopback, which wait more than they
# compute (on simulated time: tools/ci-core-tests.sh).
#
#   tools/ci-unit-tests.sh BINARY      SLICES (12), AT_ONCE (4), HUNG (1500 s),
#                                      LOGS (a folder that keeps their output)
#
# Each slice has its own temporary folder; its whole output is shown when it
# ends. A slice still running after HUNG seconds is hung: every thread's stack
# is shown and it is killed (the job's own limit drops the log).
set -euo pipefail
export TANDEM_TEST_REAL_TIME=1

bin=$(realpath "$1")
slices=${SLICES:-12} at_once=${AT_ONCE:-4} hung=${HUNG:-1500}
cd "$(dirname "$bin")"
total=$("$bin" --count | grep 'test cases' | grep -o '[0-9]\+$')
size=$(((total + slices - 1) / slices))
out=$(mktemp -d)
sudo -n sysctl -qw kernel.yama.ptrace_scope=0 2>/dev/null || true
echo "$total cases in $slices slices, $at_once at once"

slice() { # N
  local first=$((($1 - 1) * size + 1)) last=$(($1 * size)) status=0 tests watch
  mkdir -p "$out/$1"
  TMPDIR=$out/$1 stdbuf -oL "$bin" --order-by=name --duration=true --first="$first" --last="$last" >"$out/$1.log" 2>&1 &
  tests=$!
  (
    sleep "$hung"
    {
      echo "::error::slice $1 hung (the last case printed is the one before it): every thread's stack"
      command -v gdb >/dev/null || sudo -n apt-get install -y --no-install-recommends gdb >/dev/null 2>&1
      sudo -n gdb -p "$tests" -batch -ex 'thread apply all bt' 2>/dev/null
    } >>"$out/$1.log"
    kill -9 "$tests"
  ) &
  watch=$!
  wait "$tests" || status=$?
  pkill -P "$watch" || true
  kill "$watch" 2>/dev/null || true
  # One write: the slices' outputs do not mix.
  {
    echo "::group::slice $1 (cases $first..$last): exit $status, ${SECONDS} s in"
    cat "$out/$1.log"
    echo "::endgroup::"
    [ "$status" = 0 ] || { echo "::error::slice $1 failed (exit $status)" && grep -aE 'ERROR|TEST CASE:|tests/.*: ' "$out/$1.log" | tail -40; } || true
  } >"$out/$1.shown"
  flock "$out" cat "$out/$1.shown"
  return "$status"
}

failed=0 running=0
for ((n = 1; n <= slices; n++)); do
  if ((running == at_once)); then
    wait -n || failed=1
    running=$((running - 1))
  fi
  slice "$n" &
  running=$((running + 1))
done
while ((running--)); do wait -n || failed=1; done
[ -z "${LOGS:-}" ] || { mkdir -p "$LOGS" && cp "$out"/*.log "$LOGS"; }
rm -rf "$out"
times
exit "$failed"
