# With real saves: our own gun, upgraded and with a mod, and a plain copy of it gained in the session come home as two, ours as it was; loading again changes nothing
# shellcheck shell=bash disable=SC2317,SC2154
# docs/architecture/progression.md, "Two items of one record and seed": until
# 0.5.0 the copy's state stood for both and ours came home stripped. As
# hostworld-saved-home it saves (saves = on, on a test instance, never the
# player's game): it leaves two saves and two handguns more on that V.
# Unattended: every check is read from the log.
ensure host host_world=on saves=on
game_ip=$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')
here=$(ip -4 -o route get "$game_ip" | awk '{ for (i = 1; i < NF; i++) if ($i == "src") print $(i + 1) }')
cmd coop leave
expect 'coop: left the session' 10
# An entry of our story whose people stand near us waits until they stream out.
allow_fallback "host entry"
# Ours, before the session: a Lexington upgraded twice, a mod on it.
mark
query change vitem change
expect_value "$change" '~' '^[0-9]+ [0-9]+ [0-9]+ [0-9]+ '
read -r _ _ gun seed _ <<<"$change"
expect 'test vitem: (the scope|a part) installed' 5
pause 3 # settle: the crafting and equipment systems' queues
query ours vitem state "$gun" "$seed"
expect_value "$ours" '~' '^quality .* parts [^ ]+=[^ ]+ '
query guns item Items.Preset_Lexington_Default
peer host --mode front --body male
mark
cmd coop join "$here:27450"
expect 'in the session as player [0-9]+' 60
expect 'home: in the host.s world; our V.s record begins' 30
query ours_in vitem state "$gun" "$seed"
expect_value "$ours_in" = "$ours"
# The partner's copy: the same record and seed, plain.
cmd trade own Items.Preset_Lexington_Default "$seed"
expect 'trade: own Items.Preset_Lexington_Default seed [0-9]+: true' 10
query guns_in item Items.Preset_Lexington_Default
happened "$((guns_in - guns))" 'copy of our own gun gained beside it'
expect_changed "$guns" "$guns_in" +1
pause 14 # settle: the record written twice, each item's state read
# The host goes: home by the join's save, the gains given, then saved.
mark
pkill -x tandem-peer
expect 'session ended' 60
expect 'home: our V.s gains given' 180
expect 'home: our V.s gains and items are as the session left them' 60
expect 'home: our V.s co-op gains are given and saved' 60
query ours_back vitem state "$gun" "$seed"
expect_value "$ours_back" = "$ours"
query guns_back item Items.Preset_Lexington_Default
expect_value "$guns_back" = "$guns_in"
query copy_back vitem state "$gun" "$((seed + 1))"
# Built by the game with its own receiver, barrel and two magazines, all kept.
for slot in 80BAAF6B:18 9BE1D184:16 8A8E0C19:18 A4E71EC0:1D; do
  expect_value "$copy_back" '~' "^quality .* parts .*<TDBID:$slot>="
done
# That save loaded again: the same two, nothing given.
mark
cmd test reload
expect 'campaign: a world loaded' 120
expect 'playing' 60
pause 12 # settle: a record on disk would be given by now
query ours_again vitem state "$gun" "$seed"
expect_value "$ours_again" = "$ours"
query guns_again item Items.Preset_Lexington_Default
expect_value "$guns_again" = "$guns_in"
reject 'home: our V.s gains given'
reject 'watchdog: game thread silent'
# The co-op menu's choice lasts for the game's run: a fresh one next.
$game stop >/dev/null
