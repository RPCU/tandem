# Three warnings said at once: the HUD's warning line shows each in its turn, none written over unread
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-21 (sweep, instances a and c)
ensure host
cmd notices line
expect 'coop notice: .* \[Saves-Failed\]' 5
expect 'notices: \[Saves-WhenYouCan\] waits for the line \(1 waiting\)' 5
expect 'notices: \[Exit-NotSaved\] waits for the line \(2 waiting\)' 5
shot notices-line-first
expect 'notices: \[Saves-WhenYouCan\] on the line after its wait' 8
shot notices-line-second
expect 'notices: \[Exit-NotSaved\] on the line after its wait' 8
shot notices-line-third
reject 'notices: .* never shown'
reject 'watchdog: game thread silent'
