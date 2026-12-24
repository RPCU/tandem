# Two games: the host beside the partner is taken far (a quest's teleport); the partner goes along behind a loading screen and is told why, not that it joined the session again
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
ensure host
at test-field
partner_join
pat "$(spot test-field | awk '{ print $1 + 3, $2, $3, $4 }')"
pause 5 # settle: both test teleports over (TandemTravel.Expect, 3 s), or the jump reads as ours
read -r fx fy fz _ <<<"$(spot niwaki-plaza)"
pmark
cmd regroup jump "$fx" "$fy" "$fz"
expect 'travel: our V was taken [0-9]+ m with no travel of ours' 10
# Said as the host's loading screen shows (1 to 2 s), not after it (16 s,
# 2026-12-24): both screens at once.
expect 'travel: our V taken far, behind its loading screen: offered to everyone' 5
expect_partner 'travel: the host was taken from beside us: going along' 5
expect_partner 'travel: arrived next to ' 90
expect_partner 'coop notice: The story took .+ elsewhere, and you with them \[Travel-Along\]' 5
shotpair pair-along-line
reject_partner 'coop notice: .*\[Session-JoinedOf\]'
happened "$(since | grep -cE 'travel: our V was taken [0-9]+ m with no travel of ours' || true)" 'host taken far from beside the partner'
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
