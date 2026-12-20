# As host: our point of no return is told to the guest; our ending's credits end the session and send it home
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-20 (sweep, instance a)
# `story noreturn checkpoint`, `story noreturn` and `story credits` stand in
# for the quest system's checkpoint flagged pointOfNoReturn (research
# story.md §13.389), the game's prompt (ShowPointOfNoReturnPromptEvent) and
# its final boards.
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body male
expect 'joined \(player [0-9]+' 20
cmd story noreturn checkpoint
expect 'story: our point of no return, by its checkpoint' 5
expect 'story: our point of no return: the guests are told the ending follows' 5
expect_peer 'story: the host passed a point of no return \(by its checkpoint\)' 10
cmd story noreturn
expect 'story: our point of no return, by the rewards prompt' 5
expect_peer 'story: the host passed a point of no return \(by the rewards prompt\)' 10
cmd story credits
expect 'story: the credits roll: the session ends here, every guest goes home' 5
expect_peer 'session ended: left the session' 15
reject 'watchdog: game thread silent'
# The credits are followed by the main menu or the point of no return's
# save in a real game; here the world stays, its co-op ended for the
# credits and our command tick silent (2026-12-20): the next scenario starts
# the game again.
$game stop >/dev/null
