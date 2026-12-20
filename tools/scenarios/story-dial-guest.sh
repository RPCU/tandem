# As a frozen guest beside the host: our V's dial is the host's phone's call (the mock host hears it), never a call of our own world; a contact of the host's alone is refused in words
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-20 (sweep, instance a)
ensure join quest_freeze=on
# front: the host stands 3 m in front of our V (grouped, linked).
peer host --mode front --body male
expect 'in the session as player' 30
expect 'quest: own quests frozen' 10
cmd story call dial tandem_test
expect 'phone: our call to tandem_test sent to the host.s phone' 10
expect_peer 'phone: dialled by player [0-9]+' 10
# A romance partner's contact (dist/exceptions.txt `contact judy host`):
# the host's alone, said on our screen, nothing sent.
cmd story call dial judy_tandem_test
expect 'phone: our call to judy_tandem_test not sent \(Phone-HostOnly\)' 10
expect 'coop notice: .*\[Phone-HostOnlyDial\]' 10
reject 'watchdog: game thread silent'
