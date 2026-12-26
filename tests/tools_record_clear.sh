#!/usr/bin/env bash
# tools/record-clear-judge.py on a round of a few lines.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
want() { # NAME AT GUN RESULT: GUN's count one up after the clear
  local got
  printf '%s 4\n' Items.Preset_Pulsar_Neon Items.Preset_Unity_Default Items.Preset_Ajax_Default >"$work/after"
  {
    echo 'npc hostile weapons: 4 of 4 standing, holding: Items.Preset_Pulsar_Neon Items.Preset_Ajax_Default; our V last shot with none'
    for weak in 3 4 3 4; do
      echo "record watch, Items.Preset_Pulsar_Neon: strong 4 weak $weak, Items.Preset_Unity_Default: strong 4 weak 3, Items.Preset_Ajax_Default: strong 4 weak $weak"
    done
    echo "record watch, Items.Preset_Pulsar_Neon: strong 4 weak 4, Items.Preset_Unity_Default: strong 4 weak 3, Items.Preset_Ajax_Default: strong 4 weak 4" |
      sed "s/$3: strong 4/$3: strong 5/"
  } >"$work/round"
  got=$(python3 tools/record-clear-judge.py "$work/round" "$work/after" "$2" fire "$work/round")
  if ! grep -qE -- "$4" <<<"$got"; then
    echo "tools_record_clear: $1: no '$4' in: $got"
    exit 1
  fi
}
want 'counts whole' host none '^ok: counts whole'
want 'a gun of the four' host Items.Preset_Ajax_Default '^FAIL: .*Ajax_Default \+1'
want 'the same with no session' solo Items.Preset_Ajax_Default '^ok: .*Ajax_Default \+1'
# (record-clear 2026-12-24, hosted: a street NPC's, 3 s after the clear.)
want "a gun of the street's" host Items.Preset_Unity_Default "^ok: .*Unity_Default \+1 .*the street's"
echo "tools_record_clear: all passed"
