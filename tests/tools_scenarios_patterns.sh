#!/usr/bin/env bash
# tools/scenarios-patterns.py: a pass is remembered per scenario, a finding is
# not, and a change to a scenario, a source or the tool itself is looked at
# again; the same text whether or not anything was kept.
set -euo pipefail
cd "$(dirname "$0")/.."
box=$(mktemp -d)
trap 'rm -rf "$box"' EXIT
tree=$box/tree
mkdir -p "$tree"/{scripts/tandem,plugin/src,core/src,core/include,peer,tools/scenarios}
cp tools/scenarios-patterns.py "$tree/tools/"
export XDG_CACHE_HOME=$box/cache
unset TANDEM_CHECKS
cat >"$tree/scripts/tandem/Text.reds" <<'EOF'
public class TandemTextEnglish extends TandemTextLanguage {
  func Fill() { this.Text("Tandem-Phone-Invite", "Ask {1} to join you"); }
}

public class TandemTextFrench extends TandemTextLanguage {}
EOF
cat >"$tree/scripts/tandem/Rides.reds" <<'EOF'
class TandemRides { func Tick() { TandemNative.Log(s"rides: seat \(this.m_seat) is taken by \(name)"); } let m_seat: Int32; }
EOF
echo 'void A() { log::Info("+ player {} ({})", id, name); }' >"$tree/peer/main.cpp"
echo "expect 'rides: seat [0-9]+ is taken'" >"$tree/tools/scenarios/a.sh"
echo "expect_peer '\\+ player [0-9]+ \\('" >"$tree/tools/scenarios/b.sh"

said() { if [ -n "$1" ]; then grep -qE "$1" "$box/out"; else [ ! -s "$box/out" ]; fi; }
run() { # WANT-CODE WANT-REGEX ('': says nothing) WHAT: as asked, and the same text with nothing kept
  local code=0 fresh=0
  python3 "$tree/tools/scenarios-patterns.py" >"$box/out" 2>&1 || code=$?
  TANDEM_CHECKS=always python3 "$tree/tools/scenarios-patterns.py" >"$box/fresh" 2>&1 || fresh=$?
  if [ "$code" != "$1" ] || [ "$fresh" != "$1" ] || ! said "$2" || ! cmp -s "$box/out" "$box/fresh"; then
    echo "tools_scenarios_patterns: $3: exit $code ($fresh with nothing kept), want $1 and /$2/:"
    cat "$box/out"
    diff "$box/out" "$box/fresh" || true
    exit 1
  fi
  echo "ok: $3"
}
kept() { # FILES SCENARIOS WHAT
  local files passed
  files=$(find "$box/cache" -name '*.formats' | wc -l)
  passed=$(grep -rH --include='*.passed' . "$box/cache" | sort -u | wc -l)
  [ "$files $passed" = "$1 $2" ] || {
    echo "tools_scenarios_patterns: $3: $files source trees and $passed passes kept, want $1 and $2"
    exit 1
  }
}
run 0 '' "both pass" && kept 1 2 "both pass"
run 0 '' "both remembered" && kept 1 2 "both remembered"
echo "expect 'rides: seat [0-9]+ is on fire'" >"$tree/tools/scenarios/a.sh"
run 1 "a.sh:1: no line of the game's log matches 'rides: seat" "a scenario broken" && kept 1 2 "a scenario broken"
run 1 "a.sh:1: no line of the game's log matches 'rides: seat" "a finding is not remembered"
sed -i 's/is taken by/is on fire by/' "$tree/scripts/tandem/Rides.reds"
run 0 '' "the script says it now" && kept 2 4 "a script changed"
sed -i 's/+ player/- player/' "$tree/peer/main.cpp"
run 1 "b.sh:1: no line of the mock player's log matches" "a C++ line reworded" && kept 3 5 "a C++ line reworded"
sed -i 's/- player/+ player/' "$tree/peer/main.cpp"
run 0 '' "and back: remembered" && kept 3 5 "and back"
echo '# another version' >>"$tree/tools/scenarios-patterns.py"
run 0 '' "the tool itself changed" && kept 4 7 "the tool itself changed"
# A cache cut short is read again, not trusted.
for f in "$box"/cache/tandem/patterns/*.formats; do head -c 40 "$f" >"$f.cut" && mv "$f.cut" "$f"; done
echo "expect 'rides: seat [0-9]+ is on ice'" >"$tree/tools/scenarios/a.sh"
run 1 "a.sh:1: no line" "a cache cut short"
