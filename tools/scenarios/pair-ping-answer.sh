# Two games: the partner pings what our V pinged; both screens show one mark that says the partner is on it; its next press takes that back
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# To look at (the shots): "Here (NAME is on it)" on ours, "NAME: Here (you
# are on it)" on the partner's.
ensure host
partner_join
# The partner 1.5 m to our V's right, turned to the point our V looks at: two
# places (two Vs on one spot: a teleport that did not take, 2026-11-28, and
# each may look at the other), one thing looked at (two pings of a place are
# one within 2 m, comms::SameThing).
at test-field
read -r hx hy hz hyaw <<<"$(spot test-field)"
# "X Y Z" of the last ping in the log lines on stdin.
ping_at() { sed -nE 's/.*comms: ping [A-Za-z]+ \(npc [0-9]+, static [a-z]+\) at \((-?[0-9.]+), (-?[0-9.]+), (-?[0-9.]+)\): .*/\1 \2 \3/p' | tail -1; }
pause 3 # settle: our V standing before the look-at is read; no line shows it
mark
cmd comms ping
expect 'comms: ping [A-Za-z]+ \(npc [0-9]+, static [a-z]+\) at .*: marked' 5
aim=$(since | ping_at)
[ -n "$aim" ] || fail "where our V looks was not read"
side=$(awk -v x="$hx" -v y="$hy" -v z="$hz" -v w="$hyaw" -v aim="$aim" 'BEGIN { split(aim, a, " "); r = w * atan2(1, 1) / 45; bx = x + 1.5 * cos(r); by = y + 1.5 * sin(r); printf "%.2f %.2f %.2f %.1f", bx, by, z, atan2(bx - a[1], a[2] - by) * 45 / atan2(1, 1) }')
pat "$side"
stands ours "$hx $hy $hz"
pause 3 # settle: the partner standing before its look-at is read, our first ping past its double-press window
# Our first ping was only to aim by: pressed again it is taken back (or, its
# 20 s over, this press is the new one), then the one that is answered.
mark
pmark
cmd comms ping
expect 'comms: ping .*: (taken back|marked)' 5
if since | has -E 'comms: ping .*: taken back'; then
  pause 2 # settle: past the 1.5 s in which a press is a danger; no line shows it
  mark
  pmark
  cmd comms ping
fi
expect 'comms: showing ping [0-9]+ of ours' 5
expect_partner 'comms: showing ping [0-9]+ of ' 10
pcmd comms ping
expect_partner 'comms: ping [A-Za-z]+ \(npc [0-9]+, static [a-z]+\) at ' 5
ours=$(since | ping_at)
theirs=$(psince | ping_at)
gap=$(awk -v a="$ours" -v b="$theirs" 'BEGIN { if (split(a, p, " ") < 3 || split(b, q, " ") < 3) print "none"; else printf "%.2f", sqrt((p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2 + (p[3] - q[3]) ^ 2) }')
note "the two pings $gap m apart (ours at $ours, the partner's at $theirs)"
expect_value "$gap" '<' 2
staged
expect_partner 'comms: ping [0-9]+ of [^ ]+: we are on it, registered true' 5
expect 'comms: ping [0-9]+ of ours: [^ ]+ is on it, registered true' 10
shot pair-ping-answer
# Later than the danger window: taken back.
pause 3 # settle: past the 1.5 s in which a second press is a danger; no line shows it
pcmd comms ping
expect_partner 'comms: ping .*: taken back' 5
expect 'comms: ping [0-9]+ of ours: nobody on it' 10
reject 'comms: showing ping [0-9]+ of [^o]'
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
