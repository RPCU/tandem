# As a guest in the host's world: the storage screen (our stash, a car's trunk) moves nothing, and says so
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-20 (sweep, instance c)
# docs/architecture/progression.md, "Not carried" (the stash):
# progress::Home::StorageLocked and the wrap of VendorDataManager.TransferItem
# (Trade.reds). Before: an item put in the stash in the host's world was gone
# at home, one taken out there twice. The move is the screen's own call, to
# the host's puppet (any object with an inventory: the wrap asks only whether
# our world's storage is locked). Unattended: every check is read from the log.
ensure join host_world=on
mark
cmd test reload
expect 'campaign: a world loaded' 120
expect 'playing' 60
allow_fallback "host entry"
mark
peer host --mode front --body male
expect 'in the session as player' 30
expect 'home: in the host.s world; our V.s record begins' 20
pause 3
query moved vitem storage
expect_value "$moved" = kept
expect 'v record: a storage move refused' 5
expect 'coop notice: .*\[HostWorld-StorageLocked\]' 5
reject 'watchdog: game thread silent'
mark
pkill -x tandem-peer
expect 'session ended' 60
expect 'save: home: loading our own save' 30
# Our V as our save has it again for the next scenario (hostworld-leave).
mark
cmd test reload
expect 'campaign: a world loaded' 120
expect 'playing' 60 # (till here it ends in a loading screen: a crash in it would pass)
