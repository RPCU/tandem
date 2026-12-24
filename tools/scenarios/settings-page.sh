# The pause menu's co-op settings, as the host then as a guest, unattended, read back from the screen: the host's first page (enemy health and detection as multipliers of the game's difficulty, named in the first line, the level gap, friendly fire, when friends may join; Back in view), enemy health stepped and friendly fire reaching the guest at once, the second page (Name and screen); the guest's one page (its own name and screen), its read-only "Host's rules" status line, and the host's friendly fire applied on the guest over its own tandem.ini (shots: settings-host, settings-health, settings-changed, settings-screen, settings-guest)
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# ---- as the host, a mock guest beside us ----
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female
expect 'joined \(player [0-9]+' 20
# The harness's friendly fire (off), whatever an earlier scenario left.
cmd coop set friendly_fire off
expect 'setting: friendly_fire = off' 10
$game key 1 >/dev/null
expect 'pause: our pause menu opened, pausing everyone' 12
happened "$(since | grep -c 'pause: our pause menu opened, pausing everyone' || true)" 'pause menu opened by its key in a session'
mark
cmd coop menu settings
# The rows built, in order: what more players change, friendly fire, when
# friends may join, the way to one's own page, Back; nothing technical.
expect 'coop: pause menu page settings: \[Enemy health: x1\.6\]' 10
expect 'coop: pause menu page settings: .*\[Enemy damage: x1\.0\]' 5
expect 'coop: pause menu page settings: .*\[Detection: x1\.2\]' 5
expect 'coop: pause menu page settings: .*\[Level gap: 8\]' 5
expect 'coop: pause menu page settings: .*\[Friendly fire: off\]' 5
expect 'coop: pause menu page settings: .*\[Friends may join: ' 5
expect 'coop: pause menu page settings: .*\] \[Name and screen\] \[Back\][[:space:]]*$' 5
reject 'coop: pause menu page settings: .*\[(Recorder|Relay|Sharing|Pings|Join code|Direct link|Story|Private scenes|Sandevistan|Race car)'
pause 1 # settle: the page drawn before its one read (the rejects read that read's lines)
# And the screen draws exactly those rows (coop menu shown reads the list's
# widgets back), and its status lines.
cmd coop menu shown
expect 'coop: pause menu shows page settings as built: 8 rows' 10
expect "coop: pause menu status: With more players, these multiply your game's difficulty \(" 5
expect 'coop: pause menu status: For everyone in the games you host' 5
reject 'coop: pause menu (row [0-9]+ draws|draws [0-9]+ rows)'
reject "coop: pause menu status: Host's rules"
shot settings-host
# Enemy health a tenth up by a click, the guest plays by it at once; then
# the right and left arrows, twice each (their simulated keys, 106 and 105), and the game's
# own settings keys (D and A, 32 and 30), a step each; back as the harness
# had it. (`menu key:` says what the page heard: no line, the key never came.)
mark
cmd coop pick enemy health
expect 'coop: setting enemy_scaling_health changed' 10
expect 'coop: pause menu page settings: \[Enemy health: x1\.7\]' 10
expect_peer "the session's rules: .*health [+]70 %" 15
pause 1 # settle: the page drawn with its new number before the picture
shot settings-health
# (32 and 30 are D's and A's places: another letter on a keymap that is not
# QWERTY, and then the page hears nothing.)
health=17 # tenths, as the click left it
for step in "106 1" "106 1" "105 -1" "105 -1" "32 1" "30 -1"; do
  read -r code by <<<"$step"
  want=$((health + by))
  mark
  $game key "$code" >/dev/null
  await 'coop: pause menu page settings: \[Enemy health: x1\.[0-9]\]' 6 >/dev/null || true
  pause 1 # settle: a second step of the same press, if one came, has drawn its page too
  now=$(since | grep -aoE 'page settings: \[Enemy health: x[0-9]\.[0-9]' | tail -1 | grep -oE '[0-9]\.[0-9]$' | tr -d . || true)
  heard=$(since | grep -aoE 'menu key: .*' | tr -d '\r' | tr '\n' '|' || true)
  # The cursor drawn on the row still: the arrow's own move is undone.
  cmd coop menu shown
  lit=$(await 'coop: pause menu cursor: ' 6 | sed 's/.*menu cursor: //' || true)
  [[ $lit == 'Enemy health'* ]] || lost="${lost:-} $code"
  note "key $code: cursor on ${lit:-nothing said}; x1.${health#1} -> ${now:-no page drawn}, wanted x1.${want#1}; heard: ${heard:-nothing}"
  [ "${now:-}" = "$want" ] || dead_keys="${dead_keys:-} $code"
  health=${now:-$health}
done
# An arrow held 2 s steps once, at its release (an instance's own display).
if [ "${instance:-main}" != main ]; then
  mark
  tools/instance.sh xdo "$instance" keydown 114 >/dev/null
  pause 2 # settle: time-based: the arrow held
  tools/instance.sh xdo "$instance" keyup 114 >/dev/null
  pause 1 # settle: the page drawn after the release
  steps=$(since | grep -ac 'coop: setting enemy_scaling_health changed' || true)
  note "right held 2 s: $steps step(s), $(since | grep -ac 'menu key: ' || true) key event(s)"
  [ "$steps" = 1 ] || miss "an arrow held 2 s stepped $steps times, not once"
fi
[ -z "${dead_keys:-}" ] || miss "keys that do not step the setting as they should:$dead_keys"
[ -z "${lost:-}" ] || miss "keys after which the cursor is not on the row they stepped:$lost"
cmd coop set enemy_scaling_health 0.60
expect 'coop: setting enemy_scaling_health changed' 10
# A host's rule: the row says its new value, the guest plays by it at once.
mark
cmd coop pick friendly fire
expect 'coop: setting friendly_fire changed' 10
expect 'coop: pause menu page settings: .*\[Friendly fire: on\]' 10
expect_peer "the session's rules: friendly fire on, .*level gap [0-9]+" 15
pause 1 # settle: the page drawn before its one read (the reject reads that read's lines)
cmd coop menu shown
expect 'coop: pause menu shows page settings as built: 8 rows' 10
reject 'coop: pause menu (row [0-9]+ draws|draws [0-9]+ rows)'
shot settings-changed
mark
cmd coop pick friendly fire
expect 'coop: pause menu page settings: .*\[Friendly fire: off\]' 10
expect_peer "the session's rules: friendly fire off" 15
# The technical knobs are tandem.ini's alone.
cmd coop pick recorder
expect 'coop: pause menu: no item recorder' 10
# One's own page, behind the first.
mark
cmd coop pick name and screen
expect 'coop: pause menu page screen: \[Name: [^]]*\] \[Notices: [a-z]*\] \[Markers: [a-z]*\] \[Names: [a-z]*\] \[Party list: [a-z]*\] \[Back\][[:space:]]*$' 10
pause 1 # settle: the page drawn before the picture
shot settings-screen
# Esc (the simulated key 1) goes up a page, as the game's own sub-pages do.
mark
$game key 1 >/dev/null
expect 'coop: pause menu page settings' 10
mark
$game key 1 >/dev/null
expect 'coop: pause menu page coop' 10
cmd coop menu root
expect 'coop: pause menu page root' 10
$game key 1 >/dev/null
pause 2 # settle: the menu closed, the game must run on without going silent
reject 'watchdog: game thread silent'

# ---- as a guest of a mock host ----
pkill -x tandem-peer || true
# Our own tandem.ini says friendly fire off: the host's on must win.
ensure join friendly_fire=off
mark
# The mock host's rules: friendly fire on, enemy scaling on (its level gap:
# off, the plain mean); its "grenade" on our V every 20 s, the first as we
# join.
peer host --mode front --body male --friendly-fire on --enemy-scaling on --area-hit 20
expect 'in the session as player' 30
expect "outcomes: the host's rules: friendly fire on, enemy scaling on" 20
# The host's rule applies here: its grenade hurts our V (off, ours would
# refuse it). The first one, then our V's health back (regeneration), then
# the next one's dip below it.
expect "outcomes: player [0-9]+'s area effect on our V: 20(\.0+)? physical" 30
pause 12 # settle: paces the read between the mock's grenades (every 20 s): our V's health back from the first, before the next
query before health
mark
expect "outcomes: player [0-9]+'s area effect on our V: 20(\.0+)? physical" 30
await_value low '<' "$before" 11 health low
$game key 1 >/dev/null
expect 'pause: our pause menu opened, pausing everyone' 12
mark
cmd coop menu settings
expect 'coop: pause menu page settings: \[Name: [^]]*\] \[Notices: [a-z]*\]' 10
expect 'coop: pause menu page settings: .*\[Notices: [a-z]*\] \[Markers: [a-z]*\]' 5
expect 'coop: pause menu page settings: .*\[Markers: [a-z]*\] \[Names: [a-z]*\]' 5
expect 'coop: pause menu page settings: .*\[Names: [a-z]*\] \[Party list: [a-z]*\] \[Back\][[:space:]]*$' 5
reject 'coop: pause menu page settings: .*\[(Enemy health|Enemy damage|Detection|Level gap|Friendly fire|Friends may join|Name and screen)'
pause 1 # settle: the page drawn before its one read (the reject reads that read's lines)
cmd coop menu shown
expect 'coop: pause menu shows page settings as built: 6 rows' 10
reject 'coop: pause menu (row [0-9]+ draws|draws [0-9]+ rows)'
# The host's rules, one read-only line on the screen, as the host said them.
expect "coop: pause menu status: Host's rules: " 5
expect "coop: pause menu status: .*friendly fire on" 5
shot settings-guest
# The host's rule is not the guest's to change.
cmd coop pick friendly fire
expect 'coop: pause menu: no item friendly fire' 10
cmd coop set friendly_fire on
expect "coop: setting friendly_fire refused: the host's rule while we are its guest" 10
cmd coop set enemy_scaling_health 1.00
expect "coop: setting enemy_scaling_health refused: the host's rule while we are its guest" 10
cmd coop settings
expect "coop: setting friendly_fire = on \(the host's\)" 10
# A personal one is the guest's own.
mark
cmd coop pick markers
expect 'coop: setting markers changed' 10
# Back as it was.
mark
cmd coop pick markers
expect 'coop: setting markers changed' 10
mark
$game key 1 >/dev/null
expect 'coop: pause menu page coop' 10
cmd coop menu root
expect 'coop: pause menu page root' 10
$game key 1 >/dev/null
pause 2 # settle: the menu closed, the game must run on without going silent
reject 'watchdog: game thread silent'
