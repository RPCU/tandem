# Two games over a bad link (tandem-peer shape between them: 80 ms each way, 30 ms jitter, 8 % lost in bursts, 2 % reordered, and a 3 s outage every 40 s): the session holds, the partner's walking V stays smooth on ours (no teleports, its poses keep coming), its reliable words arrive
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# shellcheck disable=SC2034 # (PARTNER_JOIN_ADDRESS: read by partner_join)
# The shaper runs here (build/linux/peer/tandem-peer); the partner joins
# it at this machine's address on the route to the game machine, it relays
# to our game. SHAPE_PORT (27450: the mock host's port, free while no mock
# runs; this machine's firewall lets the games reach it) and SHAPE_FLAGS.
shape_port=${SHAPE_PORT:-27450}
shape_flags=${SHAPE_FLAGS:---latency 80 --jitter 30 --loss 8 --burst 3 --reorder 2 --outage-every 40 --outage-for 3}
# A prop the walk pushes while the link is out: our game's word cannot come
# in the 2 s the partner waits, so its bin is put back, then told anew
# (2026-12-25: a touch 0.3 s into the 3 s outage). Meant, on such a link.
allow_fallback 'prop put back'
ensure host
anya_ip=$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')
here_ip=$(ip -4 -o route get "$anya_ip" | awk '{ for (i = 1; i < NF; i++) if ($i == "src") print $(i + 1) }')
mkdir -p "$out"
# shellcheck disable=SC2086 # (the flags, split)
nohup build/linux/peer/tandem-peer shape "$shape_port" "$anya_ip:$game_port" $shape_flags >"$out/shape.log" 2>&1 &
shaper=$!
peer_started "$shaper"
# (The harness's own trap goes with it: tools/scenario.sh.)
trap 'kill $shaper 2>/dev/null || true; phase_report; early_stop; mirrors_stop; relay_stop' EXIT
expect_peer '^shape: ' 11 "$out/shape.log" 0
PARTNER_JOIN_ADDRESS="$here_ip:$shape_port"
partner_join
player=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
pat "$(spot test-field | awk '{ print $1 + 6, $2, $3, $4 }')"
pause 3 # settle: pat's jump seen here over the bad link before the mark (the walk's teleports are counted from it)
mark
pmark
# The partner walks and sprints a square, twice, for about 80 s (two outages).
mkdir -p "$out"
pgame pilot run tools/pilot/routines/walk-square.pilot >"$out/pilot-partner.log" 2>&1 || note "partner pilot: $(tail -1 "$out/pilot-partner.log")"
pgame pilot run tools/pilot/routines/walk-square.pilot >>"$out/pilot-partner.log" 2>&1 || true
pause 12 # settle: time-based: the walk's last 5 s and 10 s lines logged before they are counted
# What the link did (the shaper's counters), and what our game made of it.
note "link: $(grep -E '^shape: [0-9]+ passed' "$out/shape.log" | tail -1 | sed 's/^shape: //'); $(grep -c 'outage on' "$out/shape.log") outage(s)"
loss=$(since | grep -oE '[0-9]+ player\(s\), rtt [0-9]+ ms, loss [0-9.]+%' | tail -1)
note "our game: $loss"
# The puppet: every 5 s a line with its teleports (a jump to catch up)
# since it was made, and the poses heard. The walk's own: the last count
# less the first since the mark (the join's arrival and pat's 6 m jump
# before it are teleports too).
read -r t1 t2 < <(since | grep -oE "puppet $player: [0-9]+ frames.* [0-9]+ teleports" | grep -oE '[0-9]+ teleports' | grep -oE '[0-9]+' | sed -n '1p;$p' | tr '\n' ' ')
teleports=$([ -n "$t1" ] && [ -n "$t2" ] && echo $((t2 - t1)))
read -r p1 p2 < <(since | grep -oE "  player $player: .* ([0-9]+) poses" | grep -oE '[0-9]+ poses' | grep -oE '[0-9]+' | sed -n '1p;$p' | tr '\n' ' ')
note "the partner's puppet: ${teleports:-?} teleport(s), poses ${p1:-?} -> ${p2:-?}"
[ -n "$p1" ] && [ -n "$p2" ] && [ "$p2" -gt "$p1" ] || fail "the partner's poses stopped coming over the bad link"
[ -n "$teleports" ] || fail "no line of the partner's puppet (puppet $player: … teleports) over the walk"
[ "$teleports" -le 2 ] || fail "the partner's puppet jumped $teleports times (smoothing lost)"
# A reliable word, sent while the link drops datagrams: it arrives (the
# partner unlinks from us and asks again: pair-phone-call's request).
host_name=$(run_lines partner | grep -a 'Session-JoinedOf' | tail -1 | sed -E "s/.*Joined (.*)'s session.*/\1/")
[ -n "$host_name" ] || fail "the partner never said whose session it joined"
mark
pcmd comms unlink "$host_name"
pause 2 # settle: the unlink heard over the bad link before the new request (no line here when no link was there to break)
pcmd comms link "$host_name"
expect 'comms: (showing the link request of|link with) ' 15
reject 'session ended|session: lost|timed out'
reject_partner 'session ended|session: lost|timed out'
shotpair proof-loss-cover
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
