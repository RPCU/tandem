# Two games: the partner's V earns XP, street cred, eddies and a gun in our world, then our game stops answering (its line lost); at home it is told why it is there and what the evening gave, and the numbers are those its own V grew by
# shellcheck shell=bash disable=SC2317,SC2154,SC2034
# needs two games
# progression.md, "What the player sees" (Evening.reds): said once, after the
# gains are given and saved. EXTRA: more tandem.ini keys for both games
# (`name=...`). HOW: lost (default; our game is stopped) or left (`coop leave`).
# To look at: pair-evening-sum-lost and -sum: both lines whole on the
# partner's screen, not cut.
PARTNER_KEYS="host_world=on ${EXTRA_PARTNER:-}"
# shellcheck disable=SC2086 # (split)
ensure host host_world=on ${EXTRA_HOST:-}
partner_join
expect_partner "home: in the host.s world; our V.s record begins" 20
pquery kinds vitem kinds

pquery money0 money
pquery xp0 vitem xp Level StreetCred
pquery cash vitem cash 4321
expect_value "$cash" = given
pquery earned vitem earn 6000 Level StreetCred
pcmd test give Items.Preset_Lexington_Default
expect_partner 'test give: Items.Preset_Lexington_Default given' 10
pause 6 # settle: XP and eddies are handled on the next frames, the record writes every few seconds

pquery money1 money
pquery xp1 vitem xp Level StreetCred
note "in our world: eddies $money0 > $money1, XP $xp0 > $xp1 (kinds $kinds)"
pmark
if [ "${HOW:-lost}" = left ]; then
  pcmd coop leave
else
  $game stop >/dev/null 2>&1 || true
fi
expect_partner "save: home: loading our own save" 60
expect_partner "coop notice: .*\[HostWorld-Home[A-Za-z]*\]" 150
sleep 1.5 # settle: the line is drawn
pshot pair-evening-sum-home
expect_partner "coop notice: .*\[Evening-Sum\]" 60
pause 13 # settle: the line of the way home (12 s) is over, the sum is drawn after it
pshot pair-evening-sum-sum

pquery money2 money
pquery xp2 vitem xp Level StreetCred
note "at home: eddies $money2, XP $xp2"
note "said: $(psince | grep -aoE 'coop notice: .*\[(HostWorld|Evening)[^]]*\]' | tr '\n' '|')"
expect_value "$money2" = "$money1"
expect_value "$xp2" = "$xp1"
reject_partner 'watchdog: game thread silent'
