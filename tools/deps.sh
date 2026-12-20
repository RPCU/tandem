#!/usr/bin/env bash
# The mods tandem ships beside it (RED4ext, Codeware, TweakXL, redscript): their
# official release zips, pinned (deps/npins: <name>-release, <name>-symbols),
# unpacked for the release zip; and their sources (with ArchiveXL's) and the
# libraries they build against, pinned with our patches (deps/<name>/patches),
# built here when a game patch comes before upstream's releases
# (docs/architecture/deps.md).
#
#   tools/deps.sh fetch             the official releases -> build/deps/<name>,
#                                   staged as the game's folders: build/deps/stage
#                                   (their .pdb: build/deps/symbols)
#   tools/deps.sh list              each pin, its revision, our patch count
#   tools/deps.sh src               every patched source -> build/deps/src
#   tools/deps.sh edit NAME         a git checkout of NAME's pinned source in
#                                   .cache/deps/NAME, our patches as commits on
#                                   top of the tag `upstream`: change, commit
#   tools/deps.sh save NAME         that checkout's commits -> deps/NAME/patches
#   tools/deps.sh bump NAME [REV]   move the pin (newest, or REV), replay our
#                                   patches in the checkout (fix, `git am
#                                   --continue`), then `save`
#   tools/deps.sh drop NAME         delete the checkout (after a save)
#   tools/deps.sh build [MOD...]    build the mods (default: all, in order
#                                   red4ext codeware tweakxl archivexl) for
#                                   Windows, each in a build slot, and stage
#                                   them as the game's folders: build/deps/stage
#                                   (their .pdb: build/deps/symbols)
#
# A checkout in .cache/deps/NAME is what `build` builds instead of the Nix
# source, so an edit builds before it is saved; `drop` ends that.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
pins="$root/deps/npins"
work="$root/.cache/deps"

die() {
  echo "deps: $*" >&2
  exit 1
}

pin_names() { jq -r '.pins | keys[]' "$pins/sources.json"; }

# The mods we build, in build order (RED4ext first: the others are its plugins).
mods=(red4ext codeware tweakxl archivexl)
bdir=$root/build/deps

need_pin() {
  [ -n "${1:-}" ] || die "which one? $(pin_names | tr '\n' ' ')"
  jq -e --arg n "$1" '.pins[$n]' "$pins/sources.json" >/dev/null || die "no pin named $1"
}

upstream_path() { # the pinned source, fetched (npins fetches while evaluating)
  nix-instantiate --eval --raw -E "\"\${(import $root/deps { }).upstream.\"$1\"}\""
}

patch_dir() { echo "$root/deps/$1/patches"; }

# What a build reads for NAME: its checkout if there is one, else the patched
# Nix source (tools/deps.sh src).
source_of() {
  if [ -d "$work/$1" ]; then echo "$work/$1"; else echo "$bdir/src/$1"; fi
}

writable() { # NAME DIR: a writable copy of NAME's source in DIR/src (for a
  # project that configures files into its own tree: RED4ext.SDK's Version.hpp).
  # Timestamps kept: an unchanged file does not rebuild.
  local copy=$2/src/$1
  rm -rf "$copy"
  mkdir -p "$copy"
  cp -rT --preserve=timestamps --no-preserve=mode "$(source_of "$1")/" "$copy"
  echo "$copy"
}

build_mod() { # MOD: configure, build and install one mod (inside a build slot)
  local name=$1 dir=$bdir/$1 jobs src rev sdk
  local -a args=(-G Ninja -B "$dir" -DCMAKE_BUILD_TYPE=Release
    -DCMAKE_TOOLCHAIN_FILE="$root/deps/cmake/toolchain.cmake")
  src=$(source_of "$name")
  # RED4ext configured from the other source (checkout or Nix) starts over:
  # CMake keeps one source directory per build.
  if [ "$name" = red4ext ] && [ -f "$dir/CMakeCache.txt" ] &&
    ! grep -qxF "TANDEM_MOD_SOURCE:INTERNAL=$src" "$dir/CMakeCache.txt"; then
    rm -rf "$dir"
  fi
  args+=(-DTANDEM_MOD_SOURCE:INTERNAL="$src")
  rev=$(jq -r --arg n "$name" '.pins[$n].revision // .pins[$n].version' "$pins/sources.json")
  # llvm-rc preprocesses with the clang it finds on PATH.
  PATH="$(dirname "$TANDEM_CLANG_CL"):$PATH"
  if [ "$name" = red4ext ]; then
    # The SDK's includes written for Windows' paths (RED4ext/rtti/ for RTTI/)
    # resolve through links in its writable copy.
    sdk=$(writable red4ext-sdk "$dir")
    python3 -I "$root/deps/cmake/casefix.py" "$sdk/include" "$sdk/include"
    # Its FetchContent dependencies, from our pins: no network.
    args+=(-S "$src" -DFETCHCONTENT_FULLY_DISCONNECTED=ON
      -DFETCHCONTENT_SOURCE_DIR_DETOURS="$(source_of detours)"
      -DFETCHCONTENT_SOURCE_DIR_FMT="$(source_of fmt)"
      -DFETCHCONTENT_SOURCE_DIR_RED4EXT.SDK="$sdk"
      -DFETCHCONTENT_SOURCE_DIR_REDSCRIPT="$(source_of redscript)"
      -DFETCHCONTENT_SOURCE_DIR_SIMDJSON="$(source_of simdjson)"
      -DFETCHCONTENT_SOURCE_DIR_SPDLOG="$(source_of spdlog)"
      -DFETCHCONTENT_SOURCE_DIR_TOML11="$(source_of toml11)"
      -DFETCHCONTENT_SOURCE_DIR_WIL="$(source_of wil)"
      -DCMAKE_DISABLE_FIND_PACKAGE_Git=ON -DTANDEM_PIN_REVISION="$rev"
      -DCMAKE_PROJECT_RED4ext_INCLUDE="$root/deps/red4ext/version.cmake")
  else
    # Our CMake build of an xmake one (docs/architecture/deps.md): the mod's
    # source and each library's, by pin name (TANDEM_SRC_YAML_CPP...).
    args+=(-S "$root/deps/$name" -DTANDEM_MOD_SOURCE_DIR="$src")
    for pin in $(pin_names); do
      args+=("-DTANDEM_SRC_$(echo "$pin" | tr 'a-z-' 'A-Z_')=$(source_of "$pin")")
    done
  fi
  cmake "${args[@]}"
  # At most 6 jobs here: the laptop has 14 GB.
  jobs=${CMAKE_BUILD_PARALLEL_LEVEL:-4}
  [ "$jobs" -gt 6 ] && jobs=6
  cmake --build "$dir" -j "$jobs"
  rm -rf "$dir/install"
  local -a component=()
  [ "$name" = red4ext ] || component=(--component mod)
  cmake --install "$dir" --prefix "$dir/install" "${component[@]}"
  stamp "$name"
}

# What a build was made from, for tools/package.py: a hash of every file of
# deps/ and of this script (its sha256sum lines, sorted by path), and the
# checkouts it read instead of the Nix sources ("nix" when none).
deps_hash() {
  (cd "$root" && find deps tools/deps.sh -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum) |
    sha256sum | cut -c1-64
}
checkouts() {
  local found=()
  for pin in $(pin_names); do [ ! -d "$work/$pin" ] || found+=("$pin"); done
  if [ ${#found[@]} -eq 0 ]; then echo nix; else echo "checkout ${found[*]}"; fi
}
stamp() { printf 'deps %s\nsource %s\n' "$(deps_hash)" "$(checkouts)" >"$bdir/$1/stamp"; }

# A mod as its authors released it: its zip (the NAME-release pin) unpacked
# into build/deps/NAME/install, its symbols zip (NAME-symbols) beside, the
# stamp saying so ("source release").
install_release() { # NAME
  local name=$1
  rm -rf "${bdir:?}/$name"
  mkdir -p "$bdir/$name/install"
  unzip -q "$(upstream_path "$name-release")" -d "$bdir/$name/install"
  if jq -e --arg n "$name-symbols" '.pins[$n]' "$pins/sources.json" >/dev/null; then
    unzip -q "$(upstream_path "$name-symbols")" -d "$bdir/$name/install"
  fi
  # redscript's zip has no licence file: its source's (the redscript pin).
  if [ "$name" = redscript ]; then ln -s "$(upstream_path redscript)" "$bdir/$name/source"; fi
  printf 'deps %s\nsource release\n' "$(deps_hash)" >"$bdir/$name/stamp"
}
# What the release zip ships, official builds all (redscript's zip has no
# symbols).
released=(red4ext codeware tweakxl redscript)

stage() { # every built mod's install -> build/deps/stage, its .pdb -> symbols
  rm -rf "$bdir/stage" "$bdir/symbols"
  mkdir -p "$bdir/stage" "$bdir/symbols"
  for name in "${mods[@]}" redscript; do
    if [ -d "$bdir/$name/install" ]; then cp -r "$bdir/$name/install/." "$bdir/stage/"; fi
  done
  (cd "$bdir/stage" && find . -name '*.pdb' -exec cp --parents {} "$bdir/symbols/" \; -delete)
  echo "deps: staged in $bdir/stage, symbols in $bdir/symbols"
}

# Commits in the checkout carry this identity, so the saved patches name no
# one (the repository is public).
git_local() { git -C "$1" -c user.name=tandem -c user.email=tandem@invalid "${@:2}"; }

checkout() { # NAME -> a fresh checkout of the pinned source, tagged upstream
  local name=$1 dir=$work/$1 base rev
  base=$(upstream_path "$name")
  [ -d "$base" ] || die "could not fetch $name"
  rev=$(jq -r --arg n "$name" '.pins[$n].revision // .pins[$n].version' "$pins/sources.json")
  mkdir -p "$work"
  cp -r --no-preserve=mode "$base" "$dir"
  git -C "$dir" init -q -b tandem
  git -C "$dir" config user.name tandem
  git -C "$dir" config user.email tandem@invalid
  # A user-wide signing setup has no key for that identity.
  git -C "$dir" config commit.gpgsign false
  git -C "$dir" config tag.gpgsign false
  # Submodules arrive as plain files: one tree, one commit.
  git -C "$dir" add -A -f
  git_local "$dir" commit -q --no-verify -m "upstream $name $rev"
  git -C "$dir" tag upstream
}

apply_patches() { # NAME: our patches as commits; stops on the first conflict
  local name=$1 dir=$work/$1 patches
  patches=$(patch_dir "$name")
  compgen -G "$patches/*.patch" >/dev/null || return 0
  if ! git_local "$dir" am -q --3way "$patches"/*.patch; then
    echo "deps: a patch did not apply to $name: resolve in $dir, then" >&2
    echo "      git -C $dir am --continue  (or --skip), and tools/deps.sh save $name" >&2
    exit 1
  fi
}

case "${1:-}" in
fetch)
  for name in "${released[@]}"; do install_release "$name"; done
  stage
  ;;
list)
  for name in $(pin_names); do
    rev=$(jq -r --arg n "$name" '.pins[$n] | (.version // .revision // .url)' "$pins/sources.json")
    n=0
    [ -d "$(patch_dir "$name")" ] && n=$(find "$(patch_dir "$name")" -name '*.patch' | wc -l)
    edit=""
    [ -d "$work/$name" ] && edit=" (checkout in .cache/deps/$name)"
    printf '%-14s %-42s %s patch(es)%s\n' "$name" "$rev" "$n" "$edit"
  done
  ;;
src)
  nix-build "$root/deps" -A src.all -o "$bdir/src"
  ;;
edit)
  need_pin "${2:-}"
  [ ! -e "$work/$2" ] || die "$work/$2 exists: work there, or tools/deps.sh drop $2"
  checkout "$2"
  apply_patches "$2"
  echo "deps: $work/$2 — our patches are the commits after the tag upstream"
  ;;
save)
  need_pin "${2:-}"
  dir=$work/$2
  [ -d "$dir/.git" ] || die "no checkout of $2: tools/deps.sh edit $2"
  [ ! -d "$dir/.git/rebase-apply" ] || die "$2: a patch is still being applied (git am)"
  [ -z "$(git -C "$dir" status --porcelain)" ] || die "$2: commit or discard the changes first"
  out=$(patch_dir "$2")
  rm -f "$out"/*.patch
  if [ "$(git -C "$dir" rev-list --count upstream..HEAD)" -eq 0 ]; then
    rmdir "$out" 2>/dev/null || true
    echo "deps: $2 has no patches"
    exit 0
  fi
  mkdir -p "$out"
  # No signature, no commit hashes: a saved series changes only when a patch does.
  git -C "$dir" format-patch -q --no-signature --zero-commit --no-stat \
    -o "$out" upstream..HEAD
  ls "$out"
  ;;
bump)
  need_pin "${2:-}"
  [ ! -e "$work/$2" ] || die "$work/$2 exists: save and drop it first"
  if [ -n "${3:-}" ]; then
    # npins add replaces the pin of the same name.
    kind=$(jq -r --arg n "$2" '.pins[$n].type' "$pins/sources.json")
    if [ "$kind" = Git ]; then
      branch=$(jq -r --arg n "$2" '.pins[$n].branch' "$pins/sources.json")
      url=$(jq -r --arg n "$2" '.pins[$n].repository.url // ("https://github.com/" + .pins[$n].repository.owner + "/" + .pins[$n].repository.repo)' "$pins/sources.json")
      subs=()
      [ "$(jq -r --arg n "$2" '.pins[$n].submodules' "$pins/sources.json")" = true ] && subs=(--submodules)
      npins -d "$pins" add git "$url" --name "$2" -b "$branch" --at "$3" "${subs[@]}" --frozen
    else
      owner=$(jq -r --arg n "$2" '.pins[$n].repository.owner' "$pins/sources.json")
      repo=$(jq -r --arg n "$2" '.pins[$n].repository.repo' "$pins/sources.json")
      npins -d "$pins" add github "$owner" "$repo" --name "$2" --at "$3" --frozen
    fi
  else
    npins -d "$pins" unfreeze "$2" && npins -d "$pins" update "$2" && npins -d "$pins" freeze "$2"
  fi
  checkout "$2"
  apply_patches "$2"
  echo "deps: our patches replayed on the new $2: tools/deps.sh save $2, then drop $2"
  ;;
drop)
  need_pin "${2:-}"
  dir=$work/$2
  [ -d "$dir" ] || die "no checkout of $2"
  out=$(patch_dir "$2")
  if [ -d "$dir/.git" ]; then
    ahead=$(git -C "$dir" rev-list --count upstream..HEAD) || die "$2's checkout has no tag upstream: look before deleting $dir"
  fi
  if [ "${ahead:-0}" -gt 0 ]; then
    tmp=$(mktemp -d)
    git -C "$dir" format-patch -q --no-signature --zero-commit --no-stat -o "$tmp" upstream..HEAD
    diff -rq "$tmp" "$out" >/dev/null 2>&1 || {
      rm -rf "$tmp"
      die "$2's checkout has commits not saved: tools/deps.sh save $2"
    }
    rm -rf "$tmp"
  fi
  rm -rf "$dir"
  ;;
build)
  shift
  [ $# -gt 0 ] || set -- "${mods[@]}"
  for name in "$@"; do
    [[ " ${mods[*]} " == *" $name "* ]] || die "$name is not a mod we build (${mods[*]})"
  done
  nix-build "$root/deps" -A src.all -o "$bdir/src" >/dev/null
  for pin in $(pin_names); do
    [ ! -d "$work/$pin" ] || echo "deps: $pin from its checkout, .cache/deps/$pin"
  done
  for name in "${mods[@]}"; do
    [[ " $* " == *" $name "* ]] || continue
    TANDEM_JOBS=auto "$root/tools/build-slot.sh" 1 "$0" build-mod "$name"
  done
  install_release redscript
  stage
  ;;
build-mod) # internal: one mod, inside the slot `build` holds
  build_mod "$2"
  ;;
*)
  sed -n '2,29p' "$0" | sed 's/^# \{0,1\}//'
  exit 1
  ;;
esac
