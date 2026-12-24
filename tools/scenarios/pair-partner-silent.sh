# Two games and the mock player as the third: the mock's link passes nothing for 4 s, the host tells the guest, whose game cannot know it by itself: "Waiting for signal..." on the mock's entry on both games, gone again once the mock is heard, nobody away
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# The mock joins through tandem-peer shape on this machine (SHAPE_PORT), which
# drops everything for the last 4 s of every 90 s (the join has the 86 s
# before): past the 3 s after which a player is said silent, short of the 5 s
# timeout.
shape_port=${SHAPE_PORT:-27461}
ensure host
anya_ip=$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')
partner_join
mkdir -p "$out"
nohup build/linux/peer/tandem-peer shape "$shape_port" "$anya_ip:$game_port" --latency 5 --outage-every 90 --outage-for 4 >"$out/shape.log" 2>&1 &
shaper=$!
peer_started "$shaper"
# (The harness's own trap goes with it: tools/scenario.sh.)
trap 'kill $shaper 2>/dev/null || true; phase_report; early_stop; mirrors_stop; relay_stop' EXIT
expect_peer '^shape: ' 11 "$out/shape.log" 0
mark
pmark
peer join "127.0.0.1:$shape_port" --mode front --body female --name Panam
expect 'joined \(player [0-9]+' 20
player=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
expect "hud: player $player \"Panam\" health [0-9]+ % status up" 30
expect_partner "hud: player $player \"Panam\" health [0-9]+ % status up" 30
reject "player $player silent: nothing"
reject_partner "player $player silent: nothing"
# ---- the link cut ----
mark
pmark
expect_peer '^shape: outage on' 100 "$out/shape.log" "$(wc -l <"$out/shape.log")"
expect "player $player silent: nothing from its connection" 6
expect_partner "player $player silent: nothing from its connection" 6
expect_partner "hud: player $player \"Panam\" health [0-9]+ % status silent \[Waiting for signal\.\.\.\]" 5
pshot pair-partner-silent
# ---- back ----
expect "player $player no longer silent" 8
expect_partner "player $player no longer silent" 8
pause 2 # settle: each game's entry says its new state
# up GAME: the entry's last word there.
up() {
  has -E "hud: player $player \"Panam\" health [0-9]+ % status up" <<<"$2" || fail "the mock's entry on $1 is not back: $2"
}
up 'our game' "$(since | grep -a "hud: player $player \"Panam\" health" | tail -1)"
up "the partner's game" "$(psince | grep -a "hud: player $player \"Panam\" health" | tail -1)"
reject "player $player away"
reject_partner "player $player away"
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
