# Two games, friendly fire by its default, out of any fight: each V in turn aims at the other and pulls the trigger three times; the gun stays up and fires, each hit is sent, the other V loses health on its own game (never more than the one-shot share a shot), and the one who shot is neither wanted nor in combat
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# To look at (the shots): the gun raised on the partner; no red outline or
# lock on them, their nameplate as ever.
allow_fallback "hit shown by twitch"
ensure host
at test-field
partner_join
expect_partner "outcomes: the host's rules: friendly fire on" 20
# Hit, never down (`god on` would take no damage at all).
cmd god immortal
expect 'god immortal: immortal true' 5
pcmd god immortal
expect_partner 'god immortal: immortal true' 5
# 6 m apart, face to face.
pat "$(spot test-field | awk '{ print $1, $2 + 6, $3, $4 + 180 }')"
pause 3 # settle: each puppet at its spot on the other's screen; no line shows it
pid=$(since | grep -aoE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$' || true)
mkdir -p "$out"

# Each a gun in hand: a V whose save had just loaded raised its fists
# (`act equip weapon` draws the last thing held), and its pulls hit nothing.
gun=Items.Preset_Lexington_Default
cmd test give "$gun"
expect "test give: $gun given" 10
pcmd test give "$gun"
expect_partner "test give: $gun given" 10
pause 2 # settle: drawn on both

sent="outcomes: our hit \(type [0-9]+\) on player [0-9]+'s puppet: .*sent to their game"
landed="outcomes: player [0-9]+'s area effect on our V: "

# ---- our V at the partner ----
cmd god heal
pcmd god heal
aim_at_partner ours
staged
query wanted_before wanted
pquery before health
mark
pmark
$game pilot run tools/pilot/routines/shoot-ahead.pilot >"$out/pilot-ours.log" 2>&1 &
shooting=$!
pause 2 # settle: time-based: the gun drawn and raised for the pictures
shotpair pair-friendly-fire-ours
wait "$shooting" || note "our pilot: $(grep -E 'FAIL|WARN' "$out/pilot-ours.log" | tail -2 | tr '\n' ' ')"
expect "$sent" 10
expect_partner "$landed" 10
expect_partner 'combat: npc hit applied to our V: [1-9]' 10
pquery after health low
expect_changed "$before" "$after" down
note "ours at player ${pid:-?}: $(since | grep -acE "$sent") hit(s) sent; there: $(psince | grep -aoE "(npc hit applied to our V: .*|held at the one-shot share: .*)" | tr -d '\r' | head -6 | tr '\n' '|')"
# Neither a crime nor a fight.
query calm combat
expect_value "$calm" = calm
query wanted_after wanted
expect_value "$wanted_after" = "$wanted_before"

# ---- the partner at our V ----
cmd god heal
pcmd god heal
aim_at_partner partner
query before health
mark
pmark
pgame pilot run tools/pilot/routines/shoot-ahead.pilot >"$out/pilot-partner.log" 2>&1 &
shooting=$!
pause 2 # settle: time-based: the gun drawn and raised for the pictures
shotpair pair-friendly-fire-partner
wait "$shooting" || note "the partner's pilot: $(grep -E 'FAIL|WARN' "$out/pilot-partner.log" | tail -2 | tr '\n' ' ')"
expect_partner "$sent" 10
expect "$landed" 10
expect 'combat: npc hit applied to our V: [1-9]' 10
query after health low
expect_changed "$before" "$after" down
note "the partner's at us: $(psince | grep -acE "$sent") hit(s) sent; here: $(since | grep -aoE "(npc hit applied to our V: .*|held at the one-shot share: .*)" | tr -d '\r' | head -6 | tr '\n' '|')"
pquery calm combat
expect_value "$calm" = calm

# ---- the host's rule off: at once, the gun is lowered on a partner ----
cmd coop set friendly_fire off
expect 'setting: friendly_fire = off' 10
expect_partner "outcomes: the host's rules: friendly fire off" 10
aim_at_partner ours
mark
pmark
$game pilot run tools/pilot/routines/shoot-ahead.pilot >"$out/pilot-off.log" 2>&1 || true
reject "$sent"
reject_partner "$landed"
cmd coop set friendly_fire on
expect 'setting: friendly_fire = on' 10
cmd god off
pcmd god off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
