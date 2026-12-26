# Two games: the partner in Viktor's shop while the host is taken far (a quest's teleport): it goes along only once its shop's screen is closed, never under it, and its world runs after
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# regression: passed in game 2026-12-22 22:27 (instances a and c)
# travel.md, "Screens over the world": a far move's loading screen hid a
# ripperdoc's screen without its close, its stop of the partner's world
# (VendorStash) stayed (pair-listen-guest 2026-12-22, research time.md
# §13.442). Where: as pair-listen-vendor (our V at HOST_AT, vik-garage, the
# partner's at SCENE_AT, Viktor's stool: it trades through our Viktor's
# proxy); the host taken to FAR_AT (kabuki-market, 880 m).
# (The test roles name our host's V Nova, the partner's Rook.)
ensure host
at "${HOST_AT:-vik-garage}"
partner_join
pat "${SCENE_AT:-vik-stool}"
pmark
pcmd vendor open
expect_partner 'vendor: shop open: .*our own vendor [0-9a-f]+' 15
expect_partner "vendor: the shop's screen is up" 10
# Taken far as by a quest: the partner beside us goes along, once its
# screen is gone.
read -r fx fy fz _ <<<"$(spot "${FAR_AT:-kabuki-market}")"
cmd regroup jump "$fx" "$fy" "$fz"
# (Told by the script, or by the net thread while our loading screen shows.)
expect 'travel: (offered everyone to join us|our V taken far, behind its loading screen: offered to everyone) \(offer [0-9]+, reason 3\)' 10
expect_partner 'travel: the host was taken from beside us: going along' 10
expect_partner "screens: the join of Nova waits for the screen over our world to close" 5
pause 5 # settle: the join must stay put while the shop's screen is up (no line says it did not go)
reject_partner 'travel: joining Nova'
reject_partner 'travel: arrived next to Nova'
shotpair pair-vendor-travel-shop
pcmd vendor close
expect_partner 'vendor: shop closed' 10
expect_partner 'screens: the screen over our world is gone: the join of Nova goes' 10
expect_partner 'travel: arrived next to Nova' 60
expect_partner 'travel: screen restored' 5
# Its world runs: no stop left behind the loading screen.
await_pvalue world = running 15 world
shotpair pair-vendor-travel-arrived
reject_partner 'degraded: fallback (menu stop left|screen not closed)'
reject_partner 'world: our world.s time stands still'
reject_partner 'watchdog: game thread silent'
