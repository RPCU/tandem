# As a guest with trade = off in tandem.ini (trade is on by default): a player's requests are refused with reason Off, nothing changes hands, and we cannot ask either
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instances a and c)
ensure join trade=off
# The host asks us (again every 20 s) and would put two components up.
peer host --mode front --body female --trade-offer --trade-accept --trade-give Items.CommonMaterial1:2
expect 'in the session as player' 30
expect_peer 'trade: asked player [0-9]+ to trade' 40
expect 'trade: .* asked: refused, trade is off here' 15
expect_peer 'trade: closed with player [0-9]+ \(reason 12\): nothing changed hands' 15
# Our own request is refused here, before it is sent.
cmd trade ask
expect 'trade: off \(tandem.ini trade = off\)' 10
cmd trade
expect 'trade: off, none with player 0; .* 0 trades done' 10
reject 'trade: .* asks us to trade'
reject 'trade: table open with'
reject 'trade: applied'
reject 'watchdog: game thread silent'
