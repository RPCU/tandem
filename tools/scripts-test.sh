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
# Env:   as tools/scripts-check.sh (GAME_HOST unreachable: the cached base);
#        TANDEM_SCRIPT_TESTS (default tests/scripts), NOCOMPILE=1 (the last
#        bundle again), VM_TRACE=1 (each opcode), VM_PANIC_TRACE=1.
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cache=${XDG_CACHE_HOME:-$HOME/.cache}/tandem
mkdir -p "$cache/redscript-test"
# The game's data and what is compiled from it stay in the cache.
bundle=$cache/redscript-test/final.redscripts.modded

# The VM: built once per nix file and patch, kept as a GC root in the cache.
key=$(cat "$root/nix/redscript-vm.nix" "$root/nix/redscript-vm.patch" | sha256sum | cut -c1-12)
vm=$cache/redscript/vm-$key
if [ ! -x "$vm/bin/redscript-sh" ]; then
  mkdir -p "$cache/redscript"
  echo "scripts:test: building redscript-vm (once)" >&2
  nix-build "$root" -A redscriptVm -o "$vm" --cores 4 --max-jobs 1 >&2
fi

if [ "${NOCOMPILE:-0}" != 1 ] || [ ! -f "$bundle" ]; then
  TANDEM_BUNDLE_OUT=$bundle "$root/tools/scripts-check.sh" >&2
fi
exec "$vm/bin/redscript-sh" "$bundle" "${TANDEM_SCRIPT_TESTS:-$root/tests/scripts}" "$@"
