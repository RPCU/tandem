# As a guest in the host's world: what our V puts in a storage (our stash, a car's trunk) is still its own in its record, comes out again, and is on our V at home; what the storage held before stays
# shellcheck shell=bash disable=SC2317,SC2154
# docs/architecture/progression.md, "Not carried" (the stash): Stored.reds,
# VRecord.reds StoreMove, the wrap of VendorDataManager.TransferItem
# (Trade.reds). Until 2026-12-26 nothing moved: an item put in was gone at
# home, one taken out there twice. The move is the screen's own call, to the
# host's puppet (any object with an inventory: the wrap asks only whether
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
query guns vitem weapons
query had item Items.CommonMaterial1
# A component in: off our V, still its own in the record.
query moved vitem storage in
expect_value "$moved" = moved
expect 'v record: 1 of .* stored: still our V.s in its record, 1 there' 5
query in item Items.CommonMaterial1
expect_value "$in" = "$had"
# Out again: no gift, no second one.
query back vitem storage out
expect_value "$back" = moved
expect 'v record: 1 of .* taken back from the storage, 0 there' 5
# What the storage had before is not ours to take.
query old vitem storage old
expect_value "$old" = kept
expect 'v record: a storage move refused' 5
expect 'coop notice: .*\[HostWorld-StorageBefore\]' 5
# In again, and a weapon of ours: the session ends with both in there.
query again vitem storage in
expect_value "$again" = moved
query gun vitem storage gun
expect_value "$gun" = moved
query left vitem weapons
expect_changed "$guns" "$left" down
pause 8 # the record's 5 s write
reject 'watchdog: game thread silent'
mark
pkill -x tandem-peer
expect 'session ended' 60
expect 'save: home: loading our own save' 30
expect 'campaign: a world loaded' 120
# The record set back (its rounds, a second each).
pause 10
query home vitem weapons
expect_value "$home" = "$guns"
# Two components came in the session (each "in" gives our V one first).
query have item Items.CommonMaterial1
two=$((had + 2))
expect_value "$have" = "$two"
# Our V as our save has it again for the next scenario (hostworld-leave).
mark
cmd test reload
expect 'campaign: a world loaded' 120
expect 'playing' 60 # (till here it ends in a loading screen: a crash in it would pass)
