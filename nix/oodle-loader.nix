# tools/archive/oodle.c built for Windows with nixpkgs' mingw-w64 (pkgsCross.mingwW64),
# static, so Wine runs it with nothing beside it. It loads the game's own
# oo2ext_7_win64.dll at run time: nothing of Oodle is built here.
#   nix-build -A oodleLoader      (bin/oodle.exe)
{ stdenv }:

stdenv.mkDerivation {
  pname = "tandem-oodle-loader";
  version = "1";
  src = ../tools/archive/oodle.c;
  dontUnpack = true;
  buildPhase = ''
    runHook preBuild
    $CC -O2 -static -s -o oodle.exe $src
    runHook postBuild
  '';
  installPhase = ''
    runHook preInstall
    install -Dm755 oodle.exe $out/bin/oodle.exe
    runHook postInstall
  '';
}
