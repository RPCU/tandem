# Two games and the harness's own relay on this machine: an invite-only host, the partner joins by its code; the host's line is cut and comes back from another address, then its game is killed and started again: the partner waits in the host's world and is back by itself each time, while a stranger that knows the host's ID is refused
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# relay.md, "Host IDs"; session.md, "Coming back by itself". The host reaches
# the relay through tandem-peer shape (SHAPE_PORT): killed, its line is cut;
# started again, the relay hears it from another port, a new address. The
# partner asks the relay itself. No direct path, no address of the host given
# to anyone: each return goes through the relay. (A guest whose own game starts
# again has no secret left: it needs a code, by design.)
# shellcheck disable=SC2034 # (read by partner_join)
shape_port=${SHAPE_PORT:-27450}
# (Each session of the run comes from this machine's one address; a player who
# moves has another. The relay's cap is 2 per address.)
relay_here --max-sessions-per-source 8
here_ip=${RELAY%:*}
mkdir -p "$out"
shaper=''
# (Under a name of its own: each mock player started here ends every running
# tandem-peer first, and cut the host's line with it, 2026-12-28.)
cp -f build/linux/peer/tandem-peer build/linux/peer/tandem-shape
line_up() {
  nohup build/linux/peer/tandem-shape shape "$shape_port" "$RELAY" --latency 5 >>"$out/shape.log" 2>&1 &
  shaper=$!
  peer_started "$shaper"
}
# (Killed whole: its sockets go with it, so the next one's are others.)
line_down() {
  kill -KILL "$shaper" 2>/dev/null || true
  wait "$shaper" 2>/dev/null || true
}
line_up
# (The harness's own trap goes with it: tools/scenario.sh.)
trap 'kill $shaper 2>/dev/null || true; phase_report; early_stop; mirrors_stop; relay_stop' EXIT
expect_peer '^shape: ' 11 "$out/shape.log" 0
ensure host campaign=invite "relay=$here_ip:$shape_port" direct=off host_world=on
# (A game that ran with these settings already has another code by now: another
# relay, another line.)
expect 'join code [0-9A-Z-]+ \(relay' 40
code=$(since | grep -oE 'join code [0-9A-Z-]+ \(relay' | tail -1 | awk '{ print $3 }')
PARTNER_KEYS="host_world=on relay=$RELAY direct=off"
PARTNER_JOIN_ADDRESS=$code
partner_join
expect_partner 'in the session as player [0-9]+ \(host .*through the relay\)' 5
expect_partner "the host's ID heard: [0-9a-f]{8}" 15
staged
# relayed MSG: how many times the relay said it.
relayed() { grep -c "\"msg\":\"$1\"" "$out/relay.log" || true; }
# stranger WHEN: one that knows the host's ID (an old guest) and has no code:
# refused, in the relay's words for any host not open; nobody joins.
id=$(remote "sed -n 's/^id:\([0-9a-f]\{32\}\) .*/\1/p' '$pdir/red4ext/plugins/tandem/recent.txt' | head -1")
[ -n "$id" ] || fail "not staged: the partner kept no ID of the host"
stranger() {
  local before after
  before=$(relayed 'guest joined')
  peer join --host-id "$id" --relay "$RELAY" --mode idle --body male --name Stranger
  expect_peer 'session ended: .*not open to a join by its ID' 20
  after=$(relayed 'guest joined')
  expect_value "$after" = "$before"
  reject 'Stranger joined'
  note "a stranger $1: refused"
}
# back HOW SECS: the partner is in again by itself, where it stood, in a new
# session of the host on the relay.
back() {
  # (A wait that ran out just before says how long our game took, no more.)
  if pawait 'session: (back by itself, in place|waited for the host in vain)' "$2" | has 'in vain'; then
    fail "not staged: past the 120 s a guest waits, $((SECONDS - cut_at)) s from the cut"
  fi
  expect_partner 'session: back by itself, in place' 5
  reject_partner 'session: waited for the host in vain'
  reject_partner 'save: leave session -> loading'
  expect 'joined \(player [0-9]+|is back on a new connection|back from away' 15
  expect_value "$(relayed 'session opened')" '>' "$opened"
  note "the partner is back after $1: $((SECONDS - cut_at)) s from the cut"
}
stranger 'while the session runs'
# ---- the host's line cut 12 s, back from another address ----
opened=$(relayed 'session opened')
mark
pmark
cut_at=$SECONDS
line_down
expect_partner "story: our line is lost: waiting in the host's world" 15
pause 3 # measure: the cut 12 s and more, past the guest's 5 s of silence
line_up
# (A new session, so a new code: the old one is held for the old address.)
expect 'join code [0-9A-Z-]+ \(relay' 40
back "the host's address changed" 60
pshot pair-invite-back-moved
stranger 'after the host moved'
kill -0 "$shaper" 2>/dev/null || fail "not staged: the host's line went down by itself (shape.log)"
# ---- the host's game killed and started again ----
# (In play for a while first: lost again within 10 s, the same 120 s go on.)
pause 12 # measure: the guest's next wait is a whole one
remote "[ -s '$dir/red4ext/plugins/tandem/session.key' ]" || fail "our game noted no session of its own beside its key (session.key)"
opened=$(relayed 'session opened')
pmark
cut_at=$SECONDS
$game stop >/dev/null || fail "not staged: our game did not stop"
remote "[ -s '$dir/red4ext/plugins/tandem/session.key' ]" || fail "not staged: our game ended with a word, its note is gone: no crash"
# (Started at once: its start takes some 95 s of the partner's 120.)
$game start >"$out/start.log" 2>&1 &
starter=$!
expect_partner "story: our line is lost: waiting in the host's world" 20
wait "$starter" || fail "not staged: our game did not start again: $(tail -1 "$out/start.log")"
mark
mark_line=0
mirror "$dir/$mark_file" 0
note "our game plays again $((SECONDS - cut_at)) s after it was killed"
# The partner waits 120 s: a slower start decides nothing.
if psince | has 'session: waited for the host in vain'; then
  fail "not staged: our game took $((SECONDS - cut_at)) s to be back, past the 120 s a guest waits"
fi
expect "this game's last session was cut short: its guests are let back in this one" 20
back "the host's game was killed" 60
pshot pair-invite-back-crashed
stranger 'after the host started again'
# ---- a session ended with a word leaves no note ----
pcmd coop leave
cmd coop leave
expect 'coop: left the session' 10
gone=''
for _ in $(seq 1 10); do
  gone=$(remote "[ -e '$dir/red4ext/plugins/tandem/session.key' ] || echo gone")
  [ -z "$gone" ] || break
  sleep 1
done
expect_value "$gone" = gone
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
