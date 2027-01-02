# Two games: a doorman of the partner's own story stands at Lizzie's Bar, where our world has nobody; once it has joined, its V beside ours there, he is switched off and gone from its world, before its V's eyes too; back at home by its own save
# shellcheck shell=bash disable=SC2317,SC2154,SC2034
# needs two games
# docs/architecture/story.md, "The host's world", item 2 (Overlay::GoesNow).
# The real session of 2027-01-01: this community's people of the guest's own
# save stood at the bar beside both players all the visit long, waiting to be
# out of its V's sight. He is an entry only the story switches, which both
# test saves have off: put on in the partner's world alone, before it joins.
# Nothing stays: test games never save, the partner goes home by its own save.
#   pair-hostworld-people-partner-before   the doorman in its own world
#   pair-hostworld-people-partner-joined   the same spot once it has joined
PARTNER_KEYS="host_world=on"
people="c #q000_corpo_com_lizzies_club lizzies_guard"
said='own: c #q000_corpo_com_lizzies_club lizzies_guard:'
# partner_reads WORDS SECS: how he stands in the partner's world, asked every
# 2 s until it reads so.
partner_reads() {
  local words=$1 secs=$2 start=$SECONDS
  while :; do
    pmark
    pcmd story own look "$people"
    expect_partner "$said" 10
    if psince | has -E "$said $words"; then return 0; fi
    ((SECONDS - start < secs)) || return 1
    sleep 2 # settle: his state is only answered when asked, no line comes by itself: asked again
  done
}
if ! declare -F happened >/dev/null; then
  happened() { note "HAPPENED: $1 $2"; }
fi
ensure host host_world=on
at kabuki-barman
mark
cmd story own look "$people"
expect "$said (0 on|not in our world)" 10
# ---- the partner's own world, before it joins ----
ready=''
! early_done || ready=1
# shellcheck disable=SC2086 # (PARTNER_KEYS: tandem.ini keys, split)
output=$(pgame ensure off $PARTNER_KEYS 2>&1) || fail "the partner game ($partner) is not running this build: $(tail -1 <<<"$output")"
! grep -qE '^launched|reloaded' <<<"$output" || ready=''
pmark
[ -n "$ready" ] || partner_reset
pat kabuki-barman
pmark
pcmd story own on block_door "$people"
expect_partner 'own: test: .* switched on: asked' 5
partner_reads '[1-9][0-9]* on, [0-9]+ out, [1-9][0-9]* as bodies' 40 || fail "he never came into the partner's own world: $(psince | grep -a "$said" | tail -1)"
pshot pair-hostworld-people-partner-before
happened 1 "person of the partner's own story where our world has nobody"
# ---- joined: gone ----
# (partner_join resets its world once more: put on again when that took him.)
partner_join
expect_partner 'home: in the host.s world; our V.s record begins' 20
pmark
pcmd story own on block_door "$people"
expect_partner 'own: test: .* switched on: asked' 5
pat kabuki-barman
partner_reads '0 on, [0-9]+ out, 0 as bodies' 60 || fail "he still stands in the host's world on the partner's screen: $(psince | grep -a "$said" | tail -1)"
pshot pair-hostworld-people-partner-joined
reject_partner 'degraded: fallback host entry: #q000_corpo_com_lizzies_club'
# ---- home ----
pmark
pcmd coop leave
expect_partner 'home: our V.s record written; loading our own save' 20
expect_partner 'home: our V.s co-op gains are given and saved' 120
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
