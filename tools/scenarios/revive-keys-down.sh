# (probe, under 2 min) Which keys reach our input listener while our V is down: F, Space, R and T pressed standing, then down; the answer is the "down keys" notes
# shellcheck shell=bash disable=SC2317,SC2154
ensure host
at test-field
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female
expect 'joined \(player [0-9]+' 20
cmd revive fresh
expect 'revive fresh: no recent revive' 5
cmd revive keys on
expect 'down keys: listening to [0-9]+ actions' 5
reached=0 # of the keys held, those our listener heard standing: they do reach the game
# press WHERE: each key held half a second, what the listener heard noted.
press() {
  local code heard
  for code in 33 57 19 20; do # F, Space, R, T (physical)
    mark
    $game hold 0.5 "$code" >/dev/null
    pause 1 # settle: the release heard
    heard=$(since | grep -oE 'down keys: [A-Za-z_0-9]+ (pressed|released)' | sed 's/down keys: //' | paste -sd, -)
    note "$1, key $code: ${heard:-nothing heard}"
    [ "$1" != standing ] || [ -z "$heard" ] || reached=$((reached + 1))
  done
}
press standing
happened "$reached" 'keys heard standing'
cmd revive down
expect 'revive: our V is down \(revivable\)' 10
pause 4 # settle: the fall over, the death state on
press down
shot revive-keys-down
cmd revive keys off
cmd revive fresh
reject 'watchdog: game thread silent'
