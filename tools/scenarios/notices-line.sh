# Three said at once that must be read: each on screen in its turn, a technical one in the log alone
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-21 (sweep, instances a and c)
ensure host
cmd notices line
expect 'coop notice: .* \[Saves-Failed\]' 5
expect 'coop notice: .* \[Scaling-On\] \(log only\)' 5
expect 'notices: \[Saves-Failed\] on screen for' 5
shot notices-line-first
expect 'notices: \[Story-NotRestored\] on screen for' 12
shot notices-line-second
expect 'notices: \[HostWorld-Held\] on screen for' 12
shot notices-line-third
reject 'notices: .* never shown'
reject 'notices: \[Scaling-On\] on screen'
reject 'watchdog: game thread silent'
