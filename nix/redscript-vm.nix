# redscript-vm (jekky's redscript interpreter, MIT), patched to run tandem's
# compiled scripts on Linux: `task scripts:test` (docs/architecture/testing.md,
# "Running the scripts outside the game"). The patch (redscript-vm.patch):
# the redscript crates at the game's scc version (v0.5.32), interpreter fixes
# (value semantics of arrays and structs, short-circuits, casts, defaults...),
# the operators and string, math and TweakDB natives, the value types'
# natives (values.rs) and a fake world's (world.rs: entities by id, named
# systems and records), script stubs of natives (VmStubs*.<Class>_<Method>),
# and a test runner (redscript-sh BUNDLE
# TESTS_DIR [CLASS-PREFIX...]) that compiles TESTS_DIR over the bundle and
# runs each TandemVmTest* class's static Test* functions, each in a process
# of its own; what the game misreads in our code is refused, a living world
# (live.rs) runs what waits, cost.rs counts, plugin.rs asks the plugin's own
# natives when a library of them is given (docs/architecture/script-bench.md).
{
  lib,
  rustPlatform,
  fetchFromGitHub,
}:

rustPlatform.buildRustPackage {
  pname = "redscript-vm";
  version = "0.0.4-tandem";

  src = fetchFromGitHub {
    owner = "jac3km4";
    repo = "redscript-vm";
    rev = "bf53798341a74da15359c667486fd74746b04afa";
    hash = "sha256-jPIj04uGM8SvCViHiC2iPsLnC40hzD7bJWrDNxCn0G0=";
  };

  # Applied to the source and to the vendored crates' lock file alike.
  cargoPatches = [ ./redscript-vm.patch ];
  cargoHash = "sha256-K13mxrpCHGAXzU7tjP4UWnCZbUOJwMeGdHg505oJ2/o=";

  cargoBuildFlags = [
    "-p"
    "redscript-sh"
  ];
  doCheck = false;
  env.RUSTFLAGS = "--cap-lints warn";

  meta = {
    description = "redscript-vm, patched to run tandem's scripts outside the game";
    homepage = "https://github.com/jac3km4/redscript-vm";
    license = lib.licenses.mit;
    mainProgram = "redscript-sh";
  };
}
