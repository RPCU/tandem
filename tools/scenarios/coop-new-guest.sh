# Join a game, then Create a new V (main menu): the code's popup, the game's own New Game, and once the new V's world loads its lifepath's opening plays untouched until it lets our V go, then our own story is held, the session's story joined and the new V goes beside the host behind the fast travel's loading screen, no prompt. The mock player hosts
# spends the game: the new V's world (its lifepath start, the Watson lockdown) is no test save; saves = off keeps the instance's save untouched, and the next scenario's start loads it again
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-23, three lifepaths: nomad 00:33, street 00:38, corpo 00:44 (instance a)
# (hostworld-young makes its V the same way, in the host's world.)
if [ -z "${new_v_ready:-}" ]; then
  ensure host
fi
game_ip=$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')
here=$(ip -4 -o route get "$game_ip" | awk '{ for (i = 1; i < NF; i++) if ($i == "src") print $(i + 1) }')
# The mock stands on the test field, not 300 m to the side of the new V: from
# the nomad's garage in the Badlands that was in the air, and our V fell twice
# as it landed beside it (`landing lost`, 00:18 2026-12-23).
read -r hx hy hz _ <<<"$(spot test-field)"
peer host --mode region --region-at "$hx,$hy,$hz" --region-far 0 --region-walk-at -1 --region-npcs 0 --body male
cmd exit menu
expect 'exit: to the main menu' 15
# The main menu up, its saves read again after its world came (a pick
# taken while it reads them loads nothing: coop-campaign-open).
mark
# (On 2.51 the menu reads its saves before its world line, which a second
# exit did not log at all: the read is the menu's sign.)
expect 'campaign: reading the metadata of [0-9]+ save' 30
await 'main menu world: not a game' 10 >/dev/null || note "no main menu world line"
menu_up
cmd coop join "$here:27450"
expect 'coop: main menu page save:.*Create a new V' 15
cmd coop pick create a new v
expect 'session: the join arrives beside the host' 10
expect 'coop: main menu: a new game, the session \(role 2\) starts as its world loads' 10
# The game's own pages, each with its default (tools/scenario.sh new_game).
new_game "create a new v"
loaded 'session: starting as join of' 900
# Never frozen from the load (q000's lifepath switch then waits for ever:
# a black screen at tier 5, 2026-12-22): watched instead, saving locked.
expect 'quest: a new V joins: its opening plays first' 60
reject 'quest: own quests held from the load'
expect 'in the session as player [0-9]+' 60
expect 'coop notice: .* \[Session-OpeningFirst\]' 60
expect 'quest: the new V.s opening holds our V \(tier [0-9]\)' 60
# The opening plays until our V walks free (each lifepath's first scene,
# a few minutes; Story.reds OpeningTick gives the arrival up at 10 min): a
# choice it holds our V on takes its first option. LIFEPATH=street and
# corpo run the same.
# (Its tutorial popups closed as a player does: C, CONTINUE.)
POPUP_KEY=46 answer_choices 'quest: the new V.s opening: |quest: the new V.s opening holds our V past 10 min' 660
reject 'quest: the new V.s opening holds our V past 10 min'
reject 'quest: the new V.s opening: no sign of it'
expect 'quest: the new V.s opening: it let our V go in [0-9]+ s: own quests held \(frozen\)' 1
expect 'story: joining the host.s story' 10
answer_choices 'arrival: joining tandem-peer behind the fast travel.s loading screen|arrival: beside tandem-peer already|arrival: given up' 150
reject 'arrival: given up'
expect 'coop notice: Joined tandem-peer.s session \[Session-JoinedOf\]' 90
expect 'story: our V freed from its frozen opening' 10
# The new V is the one this host is joined with next time.
expect 'campaign: our V noted for [0-9.]+:[0-9]+' 10
shot coop-new-guest
note 'look: the new V stands beside the mock player, free to move (no prologue restriction left on it), its own prologue quest not advancing'
pause 20 # settle: 20 s beside the host, in which the arrival must not give up
reject 'arrival: given up'
