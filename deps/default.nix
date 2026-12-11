# The mods tandem ships with (RED4ext, Codeware, TweakXL, ArchiveXL) and the
# libraries they build against: each source pinned in deps/npins, our patches
# (deps/<name>/patches/*.patch, applied in name order) on top.
#
#   nix-build deps -A src.codeware       one patched source
#   nix-build deps -A src.all            every patched source, one directory
#   nix-build deps -A upstream.codeware  the pinned source without our patches
#
# tools/deps.sh drives it (edit, save, bump, build): docs/architecture/deps.md.
{
  pkgs ? import (import ../npins).nixpkgs { },
}:
let
  inherit (pkgs) lib;
  # npins 0.5 makes its set callable (__functor): nix-build would call it.
  upstream = removeAttrs (import ./npins) [ "__functor" ];

  patchesOf =
    name:
    let
      dir = ./. + "/${name}/patches";
    in
    if builtins.pathExists dir then
      map (file: dir + "/${file}") (
        lib.sort lib.lessThan (
          lib.filter (lib.hasSuffix ".patch") (builtins.attrNames (builtins.readDir dir))
        )
      )
    else
      [ ];

  patched =
    name: source:
    let
      patches = patchesOf name;
    in
    if patches == [ ] then
      source
    else
      pkgs.applyPatches {
        name = "${name}-patched";
        src = source;
        inherit patches;
      };

  src = lib.mapAttrs patched upstream;
in
{
  inherit upstream;
  src = src // {
    all = pkgs.linkFarm "tandem-deps-src" (
      lib.mapAttrsToList (name: path: {
        inherit name;
        path = "${path}";
      }) src
    );
  };
}
