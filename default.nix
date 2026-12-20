# Nix builds that do not need the game: the relay and its image, and the
# redscript compiler `task scripts:check` runs.
#   nix-build -A relay
#   nix-build -A relayImage        (this machine's architecture)
#   nix-build -A relayImageArm64   (arm64, cross-built: the Go binary is static)
#   nix-build -A redscript         (1.0.5; -A redscript05: 0.5.32)
#   nix-build -A redscriptCli      (its decompiler: tools/scripts-decompile.sh)
#   nix-build -A redscriptVm       (the scripts run outside the game: task scripts:test)
#   nix-build -A oodleLoader -A wine  (opt-in: task re:archive, tools/archive/README.md)
let
  sources = import ./npins;
in
{
  pkgs ? import sources.nixpkgs { },
}:
rec {
  relay = pkgs.callPackage ./nix/relay.nix { };
  relayImage = pkgs.callPackage ./nix/relay-image.nix { inherit relay; };
  # The same image for arm64 nodes. Pushed with relayImage as one
  # multi-arch tag (docs/relay.md, "The image").
  relayArm64 = pkgs.pkgsCross.aarch64-multiplatform.callPackage ./nix/relay.nix { };
  relayImageArm64 = pkgs.pkgsCross.aarch64-multiplatform.callPackage ./nix/relay-image.nix {
    relay = relayArm64;
  };
  # Opt-in reverse engineering (tools/archive/with-oodle.sh, task re:archive):
  # the loader that runs the game's own Oodle library, and the Wine it runs in.
  oodleLoader = pkgs.pkgsCross.mingwW64.callPackage ./nix/oodle-loader.nix { };
  wine = pkgs.wine64Packages.stable;
  redscript = pkgs.callPackage ./nix/redscript.nix { };
  redscript05 = pkgs.callPackage ./nix/redscript.nix { version = "0.5.32"; };
  redscriptVm = pkgs.callPackage ./nix/redscript-vm.nix { };
  # Its decompiler, to read the game's own scripts (tools/scripts-decompile.sh):
  # 0.5.32's (1.0's CLI takes other options).
  redscriptCli = redscript05.overrideAttrs (_: {
    pname = "redscript-cli";
    cargoBuildFlags = [
      "-p"
      "redscript-cli"
    ];
    postInstall = "";
  });
}
