# As host: a guest's answer to any of our calls is refused and the call rings on, near us or far, a romance partner's or not
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-11-22 (sweep; every call since 2027-01-02, not run)
# Test contacts named after a partner (judy_tandem_test) and the usual one
# (tandem_test): no real quest listens to their phone facts.
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body male --answer 2
expect 'joined \(player [0-9]+' 20
expect 'story: tandem-peer joins the story' 20
cmd story call judy_tandem_test
expect 'phone: our call with judy_tandem_test, phase 1, sent' 10
expect_peer 'answer the call from' 10
expect 'phone: player [0-9]+.s answer refused \(judy_tandem_test: ours alone\), it rings on' 10
reject 'phone: answered by player [0-9]+'
cmd story call end judy_tandem_test
expect_peer 'call: contact 0x[0-9a-f]+ phase 3' 10
# Any other contact, as well.
cmd story call tandem_test
expect 'phone: player [0-9]+.s answer refused \(tandem_test: ours alone\), it rings on' 10
reject 'phone: answered by player [0-9]+'
cmd story call end tandem_test
expect_peer 'call: contact 0x[0-9a-f]+ phase 3' 10
# A guest a kilometre away (linked with nobody).
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --name far --mode region --region-far 1000 --region-walk-at -1 --answer 2
expect 'joined \(player [0-9]+' 20
expect 'regions: linked with nobody' 20
mark
cmd story call tandem_test
expect_peer 'answer the call from' 10
expect 'phone: player [0-9]+.s answer refused \(tandem_test: ours alone\), it rings on' 10
reject 'phone: answered by player [0-9]+'
cmd story call end tandem_test
reject 'watchdog: game thread silent'
