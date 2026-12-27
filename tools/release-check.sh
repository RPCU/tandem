#!/usr/bin/env bash
# Checks a release zip that tools/package.py wrote, before it is published:
#
#   tools/release-check.sh [build/package/tandem-<build>.zip]
#
# - its name is tandem-<release>+<commit>.zip, the release CMakeLists.txt's
#   at that commit, and the commit is in this checkout;
# - it holds exactly the game's layout (red4ext/plugins/tandem, its scripts/,
#   r6/tweaks/tandem) and the files a player needs, nothing a
#   developer leaves behind (symbols, logs, tandem.ini, recordings...);
# - the mods it installs beside tandem (tools/package.py, deps.md) are all
#   there (RED4ext, Codeware, TweakXL, redscript) and only in their folders,
#   each program the very build listed in tools/shipped-mods.sha256;
# - no file in it names the machine it was built on (its home directory);
# - the scripts, tweaks, licence, moment list and default tandem.ini are the
#   commit's, byte for byte, and that tandem.ini sets only the players'
#   defaults;
# - the build is stamped: tandem.dll and tandem-report.exe carry its name,
#   both guides end with it and the protocol, and name the versions
#   core/include/tandem/compat.hpp checks;
# - the symbols zip beside it holds the .pdb of that very tandem.dll (and
#   the shipped mods'), and
#   SHA256SUMS matches both zips.
#
# One line per check, then a verdict; exits 1 on any failure. Only reads.
set -euo pipefail
export LC_ALL=C

root=$(cd "$(dirname "$0")/.." && pwd)
zip=${1:-}
if [[ -z $zip ]]; then
  shopt -s nullglob
  found=()
  for candidate in "$root"/build/package/tandem-*.zip; do
    [[ $candidate == *-symbols.zip ]] || found+=("$candidate")
  done
  shopt -u nullglob
  if ((${#found[@]} != 1)); then
    echo "release-check: give the zip (found ${#found[@]} in build/package)" >&2
    exit 2
  fi
  zip=${found[0]}
fi
[[ -f $zip ]] || {
  echo "release-check: $zip: no such file" >&2
  exit 2
}

failures=0
ok() { echo "ok    $*"; }
bad() {
  echo "FAIL  $*"
  failures=$((failures + 1))
}

# The zip's names, one per line; one member's bytes on stdout.
zip_names() { python3 -I -c 'import sys, zipfile; print("\n".join(zipfile.ZipFile(sys.argv[1]).namelist()))' "$1"; }
zip_cat() { python3 -I -c 'import sys, zipfile; sys.stdout.buffer.write(zipfile.ZipFile(sys.argv[1]).read(sys.argv[2]))' "$1" "$2"; }
same_as_commit() { # zip member, path at the commit
  cmp -s <(zip_cat "$zip" "$1") <(git -C "$root" show "$commit:$2")
}

base=$(basename "$zip")
if [[ ! $base =~ ^tandem-([0-9]+\.[0-9]+\.[0-9]+)\+([0-9a-f]{7,})\.zip$ ]]; then
  bad "name: $base is not tandem-<release>+<commit>.zip"
  echo "release-check: FAILED ($failures)"
  exit 1
fi
release=${BASH_REMATCH[1]}
commit=${BASH_REMATCH[2]}
build="$release+$commit"
if ! git -C "$root" cat-file -e "$commit^{commit}" 2>/dev/null; then
  bad "commit $commit is not in this checkout (git fetch first)"
  echo "release-check: FAILED ($failures)"
  exit 1
fi
cmake_release=$(git -C "$root" show "$commit:CMakeLists.txt" | sed -n 's/^project(tandem VERSION \([0-9.]*\).*/\1/p')
if [[ $cmake_release == "$release" ]]; then
  ok "name: tandem $build, the release of CMakeLists.txt at $commit"
else
  bad "name: release $release, but CMakeLists.txt at $commit says $cmake_release"
fi
tag=$(git -C "$root" tag --points-at "$commit" | head -n 1)
if [[ -n $tag ]]; then
  if [[ $tag == "$release" ]]; then
    ok "tag: $tag is this commit"
  else
    bad "tag: $commit is tagged $tag, not $release"
  fi
else
  echo "note  tag: $commit has no tag yet ($release when it is released)"
fi

# What must be there, and nothing else.
plugin=red4ext/plugins/tandem
scripts=red4ext/plugins/tandem/scripts/tandem
tweaks=r6/tweaks/tandem
mapfile -t all_names < <(zip_names "$zip" | sort)
# tandem's own files, and the mods' beside them.
names=()
mod_names=()
for name in "${all_names[@]}"; do
  case $name in
  # (r6/scripts/tandem: where 0.4.0 had them. Never again: compat.hpp, ScriptsFolder.)
  "$plugin"/* | "$tweaks"/* | r6/scripts/tandem/*) names+=("$name") ;;
  *) mod_names+=("$name") ;;
  esac
done
expected=()
for name in tandem.dll tandem-report.exe tandem.default.ini exceptions.txt INSTALL.md INSTALL.fr.md \
  LICENSE.txt NOTICE.txt THIRD-PARTY-LICENSES.txt; do
  expected+=("$plugin/$name")
done
mapfile -t tree_scripts < <(git -C "$root" ls-tree --name-only "$commit" scripts/tandem/ | grep '\.reds$')
mapfile -t tree_tweaks < <(git -C "$root" ls-tree --name-only "$commit" tweaks/tandem/ | grep -E '\.(tweak|yaml|yml)$')
for path in "${tree_scripts[@]}"; do expected+=("$scripts/$(basename "$path")"); done
for path in "${tree_tweaks[@]}"; do expected+=("$tweaks/$(basename "$path")"); done
mapfile -t expected < <(printf '%s\n' "${expected[@]}" | sort)
missing=$(comm -23 <(printf '%s\n' "${expected[@]}") <(printf '%s\n' "${names[@]}"))
extra=$(comm -13 <(printf '%s\n' "${expected[@]}") <(printf '%s\n' "${names[@]}"))
if [[ -z $missing && -z $extra ]]; then
  ok "layout: ${#names[@]} files, the game's folders ($plugin, $scripts: ${#tree_scripts[@]} scripts, $tweaks: ${#tree_tweaks[@]} records)"
else
  [[ -z $missing ]] || bad "layout: missing: $(echo "$missing" | tr '\n' ' ')"
  [[ -z $extra ]] || bad "layout: not expected: $(echo "$extra" | tr '\n' ' ')"
fi
# The mods: each one's main file, and nothing outside their folders.
mods_missing=()
for name in bin/x64/winmm.dll red4ext/RED4ext.dll red4ext/plugins/Codeware/Codeware.dll \
  red4ext/plugins/TweakXL/TweakXL.dll engine/tools/scc.exe; do
  printf '%s\n' "${mod_names[@]}" | grep -qxF "$name" || mods_missing+=("$name")
done
mods_astray=$(printf '%s\n' "${mod_names[@]}" | grep -vE '^(bin/x64/winmm\.dll|red4ext/(RED4ext\.dll|LICENSE\.txt|THIRD_PARTY_LICENSES\.txt)|red4ext/plugins/(Codeware|TweakXL)/|engine/|r6/(config|cache|scripts|tweaks)/)' || true)
if ((${#mods_missing[@]} == 0)) && [[ -z $mods_astray ]]; then
  ok "mods: ${#mod_names[@]} files (RED4ext, Codeware, TweakXL, redscript), in their folders"
else
  ((${#mods_missing[@]} == 0)) || bad "mods: missing: ${mods_missing[*]}"
  [[ -z $mods_astray ]] || bad "mods: outside their folders: $(echo "$mods_astray" | tr '\n' ' ')"
fi
# Which build of each: every program of the mods byte for byte the one listed
# (tools/shipped-mods.sha256), and none besides. A version is not enough:
# Codeware 1.22.3 was published several times, its first builds freezing the
# game (deps.md).
programs=$(
  git -C "$root" show "$commit:tools/shipped-mods.sha256" 2>/dev/null | python3 -I -c '
import hashlib, sys, zipfile
archive = zipfile.ZipFile(sys.argv[1])
wanted = {name: digest for digest, name in (line.split() for line in sys.stdin)}
there = {name for name in archive.namelist()
         if name.lower().endswith((".dll", ".exe")) and not name.startswith(sys.argv[2] + "/")}
for name in sorted(there | wanted.keys()):
    if name not in wanted:
        print(name, "(not listed)")
    elif name not in there:
        print(name, "(missing)")
    elif hashlib.sha256(archive.read(name)).hexdigest() != wanted[name]:
        print(name, "(another build)")
' "$zip" "$plugin"
)
if [[ -z $programs ]]; then
  ok "mods: each program is the build listed in tools/shipped-mods.sha256"
else
  bad "mods: not the builds listed in tools/shipped-mods.sha256: $(echo "$programs" | tr '\n' ' ')"
fi
dev=$(printf '%s\n' "${all_names[@]}" | grep -iE '\.(pdb|log|cmd|tplay|tpose|anims|lib|exp|ilk)$|(^|/)(tandem\.ini|tandem\.ini\.player|recent\.txt|last-session\.txt|campaigns\.txt|host\.key|autoload)$|(^|/)(recordings|reports|observer)/|^(build|tools|tests|docs|dist|scripts|tweaks)/' || true)
if [[ -z $dev ]]; then
  ok "nothing a developer leaves behind (symbols, logs, tandem.ini, recordings, reports)"
else
  bad "dev-only files: $(echo "$dev" | tr '\n' ' ')"
fi
# A release is public: no file names the machine that built it (a source
# path in __FILE__ or a PDB path; deps/cmake/toolchain.cmake remaps them).
# This machine's home, in ASCII and UTF-16.
leaks=$(
  python3 -I - "$zip" "$HOME" <<'EOF'
import sys, zipfile
home = sys.argv[2].encode()
needles = (home, home.decode().encode("utf-16-le"))
archive = zipfile.ZipFile(sys.argv[1])
print(" ".join(n for n in archive.namelist() if any(x in archive.read(n) for x in needles)))
EOF
)
if [[ -z $leaks ]]; then
  ok "no file names this machine's home ($HOME)"
else
  bad "files that name this machine's home ($HOME): $leaks"
fi

# The commit's files, byte for byte.
differ=()
for path in "${tree_scripts[@]}"; do
  same_as_commit "$scripts/$(basename "$path")" "$path" 2>/dev/null || differ+=("$path")
done
for path in "${tree_tweaks[@]}"; do
  same_as_commit "$tweaks/$(basename "$path")" "$path" 2>/dev/null || differ+=("$path")
done
for pair in "tandem.default.ini:dist/tandem.ini" "exceptions.txt:dist/exceptions.txt" "LICENSE.txt:LICENSE" "NOTICE.txt:NOTICE"; do
  same_as_commit "$plugin/${pair%%:*}" "${pair#*:}" 2>/dev/null || differ+=("${pair#*:}")
done
if ((${#differ[@]} == 0)); then
  ok "scripts, tweaks, tandem.default.ini, exceptions.txt, LICENSE, NOTICE are $commit's"
else
  bad "not $commit's: ${differ[*]}"
fi

# The default tandem.ini: the players' defaults and nothing else set.
settings=$(zip_cat "$zip" "$plugin/tandem.default.ini" 2>/dev/null | tr -d '\r' | grep -E '^[[:space:]]*[a-z_]+[[:space:]]*=' | sed -E 's/[[:space:]]*=[[:space:]]*/=/;s/^[[:space:]]+//;s/[[:space:]]+$//' | sort || true)
wanted=$(printf '%s\n' "name=V" "port=27450" "relay=relay.rpcu.io:27460" "role=off" | sort)
if [[ $settings == "$wanted" ]]; then
  ok "tandem.default.ini: name = V, role = off, port = 27450, relay = relay.rpcu.io:27460, the rest commented"
else
  bad "tandem.default.ini sets: $(echo "$settings" | tr '\n' ' ')(wanted: $(echo "$wanted" | tr '\n' ' '))"
fi

# The build's name in the binaries.
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
for binary in tandem.dll tandem-report.exe; do
  zip_cat "$zip" "$plugin/$binary" >"$work/$binary" 2>/dev/null || true
  if [[ $(head -c 2 "$work/$binary") != MZ ]]; then
    bad "$binary is not a Windows executable"
  elif grep -aqF "$build" "$work/$binary"; then
    ok "$binary is build $build"
  else
    bad "$binary does not carry build $build"
  fi
  # Its version resource (plugin/version.rc.in): what Windows and an
  # antivirus show of it.
  if python3 -I -c 'import sys
said = open(sys.argv[1], "rb").read()
sys.exit(not all(text.encode("utf-16-le") in said for text in sys.argv[2:]))' \
    "$work/$binary" OriginalFilename "$binary" "$release"; then
    ok "$binary says what it is (tandem $release)"
  else
    bad "$binary has no version resource of $release (plugin/version.rc.in)"
  fi
done

# The guides: the build appended, and the versions the plugin checks.
compat=$(git -C "$root" show "$commit:core/include/tandem/compat.hpp")
protocol=$(git -C "$root" show "$commit:core/include/tandem/protocol.hpp" | sed -n 's/.*kProtocolVersion = \([0-9]*\);.*/\1/p')
game=$(sed -n 's/.*kGame{\([0-9]*\), \([0-9]*\), \([0-9]*\), \([0-9]*\)}.*/\1.\2.\3.\4/p' <<<"$compat")
patch=$(sed -n 's/.*kGamePatch = "\([^"]*\)".*/\1/p' <<<"$compat")
redscript=$(sed -n 's/.*kRedscriptVersion = "\([^"]*\)".*/\1/p' <<<"$compat")
mapfile -t needs < <(sed -n 's/.*{"[A-Za-z0-9]*", "[^"]*", {\([0-9]*\), \([0-9]*\), \([0-9]*\), [0-9]*}, true}.*/\1.\2.\3/p' <<<"$compat")
for pair in "INSTALL.md:This build" "INSTALL.fr.md:Cette version"; do
  guide=${pair%%:*}
  text=$(zip_cat "$zip" "$plugin/$guide" 2>/dev/null || true)
  source=$(git -C "$root" show "$commit:docs/$guide" 2>/dev/null || true)
  if [[ -z $source || ${text:0:${#source}} != "$source" ]]; then
    bad "$guide is not docs/$guide of $commit"
  fi
  lacking=()
  for word in "Phantom Liberty" "$patch" "$game" "$redscript" "${needs[@]}"; do
    grep -qF -- "$word" <<<"$text" || lacking+=("$word")
  done
  if ! grep -qF "## ${pair#*:}" <<<"$text" || ! grep -qF "\`$build\` (protocol $protocol)" <<<"$text"; then
    bad "$guide: no '${pair#*:}' section naming $build (protocol $protocol)"
  elif ((${#lacking[@]})); then
    bad "$guide does not name: ${lacking[*]}"
  else
    ok "$guide: build $build, protocol $protocol, game $patch ($game), redscript $redscript, ${needs[*]}"
  fi
done

# The symbols: the .pdb of this very tandem.dll, and the shipped mods'.
symbols=${zip%.zip}-symbols.zip
wanted_pdbs="Codeware.pdb RED4ext.pdb TweakXL.pdb tandem-report.pdb tandem.pdb winmm.pdb"
if [[ ! -f $symbols ]]; then
  bad "no $(basename "$symbols") beside the zip"
else
  mapfile -t pdbs < <(zip_names "$symbols" | sort)
  if [[ ${pdbs[*]} != "$wanted_pdbs" ]]; then
    bad "$(basename "$symbols") holds: ${pdbs[*]} (wanted $wanted_pdbs)"
  fi
  # The DLL's CodeView record (RSDS, then the GUID) is in its PDB's info
  # stream verbatim: the same GUID is the same link.
  if python3 -I - "$zip" "$symbols" <<'EOF'
import sys, zipfile
dll = zipfile.ZipFile(sys.argv[1]).read("red4ext/plugins/tandem/tandem.dll")
pdb = zipfile.ZipFile(sys.argv[2]).read("tandem.pdb")
at = dll.find(b"RSDS")
sys.exit(0 if at >= 0 and dll[at + 4:at + 20] in pdb else 1)
EOF
  then
    ok "$(basename "$symbols"): tandem.pdb is this tandem.dll's"
  else
    bad "$(basename "$symbols"): tandem.pdb is not this tandem.dll's (another build)"
  fi
fi
sums=$(dirname "$zip")/SHA256SUMS
if [[ -f $sums ]]; then
  if (cd "$(dirname "$zip")" && sha256sum --quiet -c SHA256SUMS); then
    ok "SHA256SUMS matches"
  else
    bad "SHA256SUMS does not match the zips"
  fi
else
  bad "no SHA256SUMS beside the zip"
fi

if ((failures)); then
  echo "release-check: FAILED ($failures) $base"
  exit 1
fi
echo "release-check: ok $base"
