# A walk through the co-op menu, unattended, a picture of each screen for a person to look at: hosting from the pause menu (the join code in large letters, copied, More options, the two settings pages), then the main menu (Co-op, Host a game, Join a game with the copied code first, More options), the last save hosted from there until the session opens, and a code no game has. Each page is read back from the screen as built, every one with Back (shots: walk-*)
# shellcheck shell=bash disable=SC2317,SC2154
ensure off campaign=open
relay_here
ini="$dir/red4ext/plugins/tandem/tandem.ini"
old=$(remote "sed -n 's/^relay *= *//p' '$ini'" | head -1)
cmd coop set relay "$RELAY"
expect "setting: relay = $RELAY" 10

pages=0
# One page of a menu (pause or main): opened, drawn as built, its picture.
walk() {
  local menu=$1 page=$2
  mark
  cmd coop menu "$page"
  expect "coop: $menu menu page $page:.*\[Back\][[:space:]]*\$" 15
  pages=$((pages + 1))
  pause 1 # settle: the page drawn (and its panel's next half second) before the one read and the picture
  cmd coop menu shown
  expect "coop: $menu menu shows page $page as built" 10
  reject "coop: $menu menu (row [0-9]+ draws|draws [0-9]+ rows|status [0-9]+ draws)"
  shot "walk-$menu-$page"
}

# ---- hosting, from the pause menu ----
$game key 1 >/dev/null
pause 2 # settle: the pause menu opens before the command goes to it (out of a session nothing logs its opening)
walk pause coop
walk pause more
cmd coop menu coop
expect 'coop: pause menu page coop' 10
$game key 1 >/dev/null
pause 1 # settle: up to the root page
$game key 1 >/dev/null
mark
cmd coop host
expect 'session: starting as host on UDP 27450' 10
expect 'coop notice: Co-op join code: [0-9A-Z-]+, copied: .*\[Session-CodeCopied\]' 30
code=$(since | sed -n 's/.*coop notice: Co-op join code: \([0-9A-Z-]*\), copied: .*\[Session-CodeCopied\].*/\1/p' | tail -1)
[[ -n $code ]] || fail "no join code in the notice"
pause 1 # settle: the notice drawn before the picture
shot walk-hud-code
$game key 1 >/dev/null
expect 'pause: our pause menu opened, pausing everyone' 12
walk pause coop
expect "coop: pause menu code: $code" 5
mark
cmd coop pick copy the join code
expect 'coop: pause menu: the join code copied' 10
pause 1 # settle: the panel says it before the picture
shot walk-pause-copied
# Again, our own window its owner now: the game must not wait for it.
mark
cmd coop pick copy the join code
expect 'coop: pause menu: the join code copied' 10
reject 'watchdog: game thread silent'
walk pause more
walk pause settings
walk pause screen
cmd coop menu root
expect 'coop: pause menu page root' 10
mark
$game key 1 >/dev/null
expect 'pause: our pause menu closed' 10
cmd coop leave
expect 'coop: left the session' 10
cmd coop campaign unmark
expect 'campaign: this world is no longer a co-op campaign' 10

# The first menu is under the loading screen, and 2.51 closes it for its title
# screen 3 to 5 s after: nothing of it is a player's to see. The one a Space
# opens after the title screen is.
main_menu() {
  mark
  cmd exit menu anyway
  expect 'exit: to the main menu' 15
  expect 'coop: main menu closed' 40
  menu_up
  pause 3 # settle: the menu drawn after the title screen, its saves read
}
# press LABEL LINE: as a player with no mouse: the down arrow (108) until that
# row is the one lit, then Enter (28; the game's menu_click is the left mouse
# button, a pad's A, Enter and F, never Space). Not taken: a miss, and the
# same row by command so that the rest runs.
press() {
  local try lit=
  for try in 1 2 3 4 5 6 7 8; do
    mark
    cmd coop menu shown
    lit=$(await 'coop: main menu cursor: ' 6 | sed 's/.*menu cursor: //' || true)
    [[ $lit != "$1"* ]] || break
    $game key 108 >/dev/null
    pause 1 # settle: the cursor moved before it is read
  done
  note "main menu: '$1': cursor on ${lit:-nothing said}, after $((try - 1)) arrow(s)"
  mark
  if [[ $lit == "$1"* ]]; then
    $game key 28 >/dev/null
    await "$2" 6 >/dev/null && return 0
    miss "Enter did not press '$1' in the main menu"
  else
    miss "the down arrow does not reach '$1' in the main menu"
  fi
  cmd coop pick "${1,,}"
  expect "$2" 10
}

# ---- the main menu: the code hosting copied is still in the clipboard ----
main_menu
walk main coop
walk main host
walk main join
expect "coop: main menu page join: \[Join with $code \(copied\)\]" 5
walk main more
walk main settings
# The arrows step a row here too (another controller than the pause menu's):
# right then left on the first row, its value as it was after both.
health() { since | grep -aoE 'coop: main menu page settings: \[Enemy health: x[0-9.]+' | tail -1 | grep -oE '[0-9.]+$'; }
first=$(health)
mark
$game key 106 >/dev/null
expect 'coop: main menu page settings: \[Enemy health: x' 6
up=$(health)
mark
$game key 105 >/dev/null
expect 'coop: main menu page settings: \[Enemy health: x' 6
back=$(health)
note "main menu, right then left: x$first -> x$up -> x$back"
expect_value "$up" '>' "$first"
expect_value "$back" = "$first"
# Host a game, Continue: that save loads and the session opens.
mark
cmd coop menu coop
expect 'coop: main menu page coop' 10
first=$(since | grep -c 'coop: main menu page coop: \[Host a game\]' || true)
mark
if [ "$first" != 0 ]; then
  press 'Host a game' 'coop: main menu page host'
else # a co-op campaign the menu knows of stands first
  cmd coop pick host a game
fi
expect 'coop: main menu page host: \[Continue\]' 10
pause 1 # settle: the page drawn, its cursor on the first row
mark
press Continue 'coop: main menu: Continue'
loaded 'session: starting as host on UDP 27450' 120
expect 'coop notice: Co-op join code: [0-9A-Z-]+' 60
cmd coop status
expect 'coop: Hosting on port 27450' 10
reject 'coop notice: .*\[Session-HostFailed\]'
pause 1 # settle: the notice drawn before the picture
shot walk-main-hosted
cmd coop leave
expect 'coop: left the session' 10
cmd coop campaign unmark
expect 'campaign: this world is no longer a co-op campaign' 10

# ---- a code no game has: said in the menu, nothing loads ----
main_menu
mark
cmd coop join AAA-AAA
expect 'coop: no game has the join code AAA-AAA: asking again' 15
pause 1 # settle: the popup drawn before the picture
shot walk-main-no-game
reject 'session: starting as join'
cmd coop set relay "$old"
expect 'setting: relay = ' 10
# The popup is open and the menu's choice lasts for the game's run: a fresh one next.
happened "$pages" 'pages of the co-op menu opened'
$game stop >/dev/null
