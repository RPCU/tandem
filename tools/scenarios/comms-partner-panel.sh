# The game's quickhack panel on a partner's V (the mock player 3 m in front of ours, linked): what the phone offers for it, each entry run from the panel once the scanner is off, Hang up last; none while it is down
# shellcheck shell=bash disable=SC2317,SC2154
# comms.md, "The quickhack panel on a partner". Our V needs a cyberdeck, with
# or without programs. To look at: comms-partner-panel-open: five entries with
# an icon each, their words whole, tandem-peer over them and alone in the data
# tab (no stranger's name, skull, crime, affiliation or ability), none of the deck's
# programs. PANEL_LANGUAGE=fr-fr: that picture in French, nothing else.
panel_language=${PANEL_LANGUAGE:-}
if [ -n "$panel_language" ]; then
  $game stop >/dev/null 2>&1 || true
  INSTANCE_LANGUAGE=$panel_language tools/instance.sh settings "$TANDEM_INSTANCE" | sed 's/^/  /' || fail "the game's language could not be set"
fi
ensure host
at test-field
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --ahead 3 --body female --link ask --regroup-answer no --go-down 150
expect 'joined \(player [0-9]+' 20
expect 'comms: link with tandem-peer: 1 -> 3' 20
expect 'puppet [0-9]+: controller handed to the engine' 30
staged
mark
cmd phone panel tandem-peer
expect 'phone: the panel on tandem-peer: Trade \| Join tandem-peer \| Ask tandem-peer to join you \| See through tandem-peer.s optics \| Hang up' 10
# pick DOWNS: the panel by the pilot, the entry DOWNS rows under the first.
pick() {
  local downs=$1 routine=$out/partner-panel-$1.pilot
  awk -v n="$downs" '/^# DOWNS$/ { for (i = 0; i < n; i++) { print "press down 0.1"; print "wait 0.3" } next } { print }' tools/pilot/routines/partner-panel.pilot >"$routine"
  aim_at_partner ours tandem-peer
  mark
  $game pilot run "$routine" >"$out/pilot-$downs.log" 2>&1 &
  local pilot=$!
  if [ "$downs" = 0 ]; then
    for _ in $(seq 1 60); do
      grep -q 'SCANNING' "$out/pilot-0.log" && break
      kill -0 "$pilot" 2>/dev/null || break
      sleep 0.25
    done
    shot comms-partner-panel-open
  fi
  wait "$pilot" || fail "the pilot: $(grep -E 'FAIL|WARN' "$out/pilot-$downs.log" | tail -2 | tr '\n' ' ')"
  expect 'test query: scan = scanner on, target player [0-9]+ [0-9.]+ m, panel open' 5
  # Their name, no skull, and nothing the game makes up of an NPC.
  expect 'test query: scanned = name tandem-peer, nothing else' 5
  [ -z "$panel_language" ] || return 0
  expect "phone: tandem-peer: action $2 chosen on the panel" 5
  # Closed by the choice, the key still held; the slowed time gone with it.
  expect 'test query: scan = scanner off, target [^,]*, panel closed, slowed false' 5
  reject 'the scanner stayed on 2 s after'
  reject 'hacks: our '
}
if [ -n "$panel_language" ]; then
  pick 0 2
  happened 1 "panel opened in $panel_language"
  $game stop >/dev/null 2>&1 || true
  INSTANCE_LANGUAGE=en-us tools/instance.sh settings "$TANDEM_INSTANCE" >/dev/null || note "the language was not put back to English"
else
  pick 0 2
  expect 'phone: trade tandem-peer: true' 5
  expect_peer 'trade: player 1 asks us to trade' 10
  cmd trade cancel
  pick 2 4
  expect 'phone: invite tandem-peer: true' 5
  expect 'coop notice: Asked tandem-peer to join you \[Phone-Invited\]' 5
  pick 3 5
  expect 'optics: looking through tandem-peer.s optics' 5
  cmd optics off
  pick 1 3
  expect 'phone: join tandem-peer: true' 5
  pick 4 1
  expect 'comms: hanging up on tandem-peer \(link was 3\)' 5
  happened 5 'entries of the panel run'
  # Down: revive comes first, no panel.
  expect 'revive: tandem-peer is down' 160
  cmd phone panel tandem-peer
  expect 'phone: no panel on tandem-peer now \(their body here, life 1' 10
fi
reject 'watchdog: game thread silent'
