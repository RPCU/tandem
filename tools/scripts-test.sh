#!/usr/bin/env bash
# Run our scripts outside the game: tests/scripts/*.reds, compiled over the
# bundle the game would build (tools/scripts-check.sh: its bundle, the other
# mods' scripts, ours), run by redscript-vm (nix/redscript-vm.nix) on Linux.
# Each TandemVmTest* class's static Test* functions is one test; a native
# with no body in the VM is stubbed in script (VmStubs.<Class>_<Method>), a
# game class faked by a script subclass (docs/architecture/testing.md,
# "Running the scripts outside the game").
#
# Usage: tools/scripts-test.sh [CLASS-PREFIX...]   (exit 1 on a failed test)
#        tools/scripts-test.sh --vm           the script machine built, no more
#        tools/scripts-test.sh --golden REV TRACE.tbound...
#          golden replay (docs/architecture/testing.md, "Replay-proven"): the
#          engine-boundary traces' entries re-run over our scripts at REV and
#          over the work tree's, each call across the boundary answered from
#          the trace; exit 0 when both make the same calls with the same
#          arguments (REV -: the work tree's alone, its calls printed)
# Env:   as tools/scripts-check.sh (GAME_HOST unreachable: the cached base);
#        TANDEM_BENCH_LIB (the plugin on Linux: tools/bench-lib.sh fetch),
#        VM_SEED, VM_HOSTILE=1, VM_REPORT=1 (docs/architecture/script-bench.md),
#        TANDEM_SCRIPT_TESTS (default tests/scripts), NOCOMPILE=1 (the last
#        bundle again), VM_TRACE=1 (each opcode), VM_PANIC_TRACE=1.
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cache=${XDG_CACHE_HOME:-$HOME/.cache}/tandem
mkdir -p "$cache/redscript-test"
# The game's data and what is compiled from it stay in the cache.
# One bundle per work tree: a shared one, compiled by another worktree's run
# between this one's compile and its VM start, runs the tests over that
# branch's scripts (suspected: a Traffic test failed on main in #628's
# run, never since).
bundle=$cache/redscript-test/final-$(printf %s "$root" | sha256sum | cut -c1-12).redscripts.modded

# The VM: built once per nix file and patch, kept as a GC root in the cache.
key=$(cat "$root/nix/redscript-vm.nix" "$root/nix/redscript-vm.patch" | sha256sum | cut -c1-12)
vm=$cache/redscript/vm-$key
if [ ! -x "$vm/bin/redscript-sh" ]; then
  mkdir -p "$cache/redscript"
  echo "scripts:test: building redscript-vm (once)" >&2
  nix-build "$root" -A redscriptVm -o "$vm" --cores 4 --max-jobs 1 >&2
fi

# (tools/scripts-solo.py: the machine alone.)
[ "${1:-}" != --vm ] || exit 0

if [ "${1:-}" = --golden ]; then
  rev=${2:?--golden REV TRACE...}
  shift 2
  [ $# -gt 0 ] || {
    echo "scripts:test: --golden needs a trace" >&2
    exit 2
  }
  work=$(mktemp -d "$cache/redscript-test/golden.XXXXXX")
  trap 'rm -rf "$work"' EXIT
  mkdir -p "$work/none"
  # Each bundle compiled once (by REV, by the scripts' contents), with the
  # game's base it was compiled over.
  base_key=$(stat -c %Y "${TANDEM_REDSCRIPT_BASE:-$cache/redscript-base}" 2>/dev/null || echo 0)
  now_bundle=$cache/redscript-test/golden-now-$(cat "$root"/scripts/tandem/*.reds | sha256sum | cut -c1-12)-$base_key.redscripts
  [ -f "$now_bundle" ] || TANDEM_BUNDLE_OUT=$now_bundle "$root/tools/scripts-check.sh" >&2
  "$vm/bin/redscript-sh" "$now_bundle" "$work/none" --golden "$@" >"$work/now.log" 2>"$work/now.err"
  if [ "$rev" = - ]; then
    cat "$work/now.log"
    exit 0
  fi
  then_bundle=$cache/redscript-test/golden-$(git -C "$root" rev-parse "$rev")-$base_key.redscripts
  if [ ! -f "$then_bundle" ]; then
    mkdir -p "$work/then"
    git -C "$root" archive "$rev" scripts/tandem | tar -x -C "$work/then"
    # (Its bundle alone: 0.5.32's, what the VM runs; an older REV need not
    # compile on redscript 1.0.)
    TANDEM_REDSCRIPT_VERSIONS=0.5.32 TANDEM_BUNDLE_OUT=$then_bundle \
      "$root/tools/scripts-check.sh" "$work/then/scripts/tandem" >&2
  fi
  "$vm/bin/redscript-sh" "$then_bundle" "$work/none" --golden "$@" >"$work/then.log" 2>"$work/then.err"
  entries=$(grep -c '^E ' "$work/now.log" || true)
  # The traces' paths, the same in both, are left out of the comparison.
  if diff -u <(grep -v '^golden: /' "$work/then.log") <(grep -v '^golden: /' "$work/now.log") >"$work/diff"; then
    echo "golden: the same calls at $rev and now over $entries entries ($(tail -1 "$work/now.log" | sed 's/^golden: //'))"
    exit 0
  fi
  head -n "${GOLDEN_DIFF_LINES:-40}" "$work/diff"
  echo "golden: our scripts call the engine differently at $rev and now ($(grep -c '^[-+] ' "$work/diff" || true) lines differ over $entries entries)"
  exit 1
fi

tests=${TANDEM_SCRIPT_TESTS:-$root/tests/scripts}
python3 "$root/tools/scripts-duplicates.py" "$root/scripts/tandem" "$tests"
if [ "${NOCOMPILE:-0}" != 1 ] || [ ! -f "$bundle" ]; then
  TANDEM_BUNDLE_OUT=$bundle "$root/tools/scripts-check.sh" >&2
fi
# The plugin on Linux (bench/, docs/architecture/script-bench.md): the
# TandemVmTestReal* tests (task scripts:sessions) run on it. Looked for only
# when they are asked for: they take some 20 minutes, the others 40 seconds.
if [ -z "${TANDEM_BENCH_LIB:-}" ] && [[ " $* " == *" TandemVmTestReal"* ]]; then
  for lib in "$root/build/linux/bench/libtandem_bench.so" "$cache/bench/$("$root/tools/bench-lib.sh" key)/libtandem_bench.so"; do
    if [ -f "$lib" ]; then
      export TANDEM_BENCH_LIB=$lib
      break
    fi
  done
fi
exec "$vm/bin/redscript-sh" "$bundle" "$tests" "$@"
