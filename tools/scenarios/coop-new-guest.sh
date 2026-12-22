# Join a game, then Create a new V (main menu): the code's popup, the game's own New Game, and once the new V's world loads its own prologue waits, the session is joined and the new V goes beside the host behind the fast travel's loading screen, no prompt. The mock player hosts
# spends the game: the new V's world (its lifepath start, the Watson lockdown) is no test save; saves = off keeps the instance's save untouched, and the next scenario's start loads it again
# shellcheck shell=bash disable=SC2317
ensure host
game_ip=$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')
here=$(ip -4 -o route get "$game_ip" | awk '{ for (i = 1; i < NF; i++) if ($i == "src") print $(i + 1) }')
peer host --mode region --region-far 300 --region-walk-at -1 --region-npcs 0 --body male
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
expect 'quest: own quests held from the load' 60
expect 'in the session as player [0-9]+' 60
# The lifepath's opening scene plays out first (the arrival holds until it ends,
# 90 s at most): a choice it holds our V on takes its first option.
answer_choices 'arrival: joining tandem-peer behind the fast travel.s loading screen|arrival: beside tandem-peer already|arrival: given up' 150
reject 'arrival: given up'
expect 'coop notice: Joined tandem-peer.s session \[Session-JoinedOf\]' 90
# The new V is the one this host is joined with next time.
expect 'campaign: our V noted for [0-9.]+:[0-9]+' 10
shot coop-new-guest
note 'look: the new V stands beside the mock player, free to move (no prologue restriction left on it), its own prologue quest not advancing'
pause 20 # settle: 20 s beside the host, in which the arrival must not give up
reject 'arrival: given up'
