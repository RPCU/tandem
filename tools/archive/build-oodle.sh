#!/usr/bin/env bash
# Builds tools/archive/oodle.c into ~/.cache/tandem/archive/oodle.exe with the
# devenv's clang-cl and the xwin sysroot (the plugin's toolchain), for
# rdar.py, which runs it under Wine (TANDEM_WINE, or wine on PATH; e.g.
# `nix build --print-out-paths nixpkgs#wineWow64Packages.stable`).
# Run inside the devenv shell: devenv shell -- tools/archive/build-oodle.sh
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
out=${XDG_CACHE_HOME:-$HOME/.cache}/tandem/archive
: "${TANDEM_CLANG_CL:?enter the devenv shell first}" "${TANDEM_LLD_LINK:?}" "${TANDEM_XWIN:?}"
mkdir -p "$out"
"$TANDEM_CLANG_CL" --target=x86_64-pc-windows-msvc /O2 /MT /c \
  /imsvc "$TANDEM_XWIN/crt/include" /imsvc "$TANDEM_XWIN/sdk/include/ucrt" \
  /imsvc "$TANDEM_XWIN/sdk/include/um" /imsvc "$TANDEM_XWIN/sdk/include/shared" \
  "$here/oodle.c" "/Fo$out/oodle.obj"
"$TANDEM_LLD_LINK" /nologo /manifest:no /subsystem:console "/out:$out/oodle.exe" "$out/oodle.obj" \
  "/libpath:$TANDEM_XWIN/crt/lib/x86_64" "/libpath:$TANDEM_XWIN/sdk/lib/um/x86_64" \
  "/libpath:$TANDEM_XWIN/sdk/lib/ucrt/x86_64" libcmt.lib kernel32.lib
echo "built $out/oodle.exe"
