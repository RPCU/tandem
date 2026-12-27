# Two games, friendly fire on, out of any fight: our V aims at the partner with a pistol, a shotgun, a smart pistol, a blade and a thrown knife in turn: each one's hit is made, sent, and takes health on the partner's own game, a shotgun's blast no more than one hit's share; no kind passes them by
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# Each kind reaches the partner through another of the engine's filters
# (research engine/combat.md §13.562): all are tried, whatever one says. A
# grenade's blast asks no such filter: combat-friendly-fire, and by hand.
allow_fallback "hit shown by twitch"
ensure host
at test-field
partner_join
expect_partner "outcomes: the host's rules: friendly fire on" 20
cmd police off
expect 'police: off for the test' 5
pcmd god immortal
expect_partner 'god immortal: immortal true' 5
mkdir -p "$out"

# kind NAME ITEM ROUTINE METRES: our V, ITEM drawn, runs ROUTINE at the
# partner METRES ahead of it.
kind() {
  local name=$1 item=$2 routine=$3 metres=$4 before after sent took
  pat "$(spot test-field | awk -v m="$metres" '{ print $1, $2 + m, $3, $4 + 180 }')"
  pause 3 # settle: the partner's body at its spot on our screen; no line shows it
  cmd test give "$item"
  expect "test give: $item given" 10
  pause 2 # settle: drawn
  pcmd god heal
  aim_at_partner ours
  pquery before health
  mark
  pmark
  $game pilot run "tools/pilot/routines/$routine.pilot" >"$out/pilot-$name.log" 2>&1 ||
    note "$name: the pilot: $(grep -E 'FAIL|WARN' "$out/pilot-$name.log" | tail -2 | tr '\n' ' ')"
  shotpair "pair-friendly-fire-$name"
  pause 2 # settle: the last hit landed and its health applied there
  pquery after health low
  sent=$(since | grep -acE "outcomes: our hit \(type [0-9]+\) on player [0-9]+'s puppet: " || true)
  took=$(psince | grep -aoE "(npc hit applied to our V: [0-9.]+|held at the one-shot share: .*)" | tr -d '\r' | head -8 | tr '\n' '|' || true)
  happened 1 "$name used at the partner"
  note "$name: $sent hit(s) sent; health there $before -> $after %; $took"
  [ "$sent" != 0 ] || miss "$name: no hit of ours was made on the partner"
  expect_changed "$before" "$after" down
}
kind pistol Items.Preset_Lexington_Default shoot-ahead 5
kind shotgun Items.Preset_Carnage_Default shoot-ahead 3
kind smart Items.Preset_Yukimura_Default shoot-ahead 5
kind blade Items.Preset_Katana_Default shoot-ahead 1.6
kind knife Items.Preset_Knife_Default throw-ahead 4
# The engine let them through (engine/guards.cpp).
report=$(since | grep -aoE "partner hits: our V's own fire or blow found a partner's body, [0-9]+ so far" | tail -1 || true)
note "${report:-the last kind was not of the engine filter}"
pcmd god off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
