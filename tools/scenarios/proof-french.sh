# Two games, the partner's game in French: tandem's texts there are the French ones of Text.reds (each probed key as its game shows it, its notices on screen), ours stay English
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# The partner's on-screen language is set with its game stopped
# (tools/instance.sh settings, INSTANCE_LANGUAGE) and put back at the end.
# (Each with a French text of its own: Party-Metres, "{1} m" in both, told
# nothing.)
keys=(Session-YouLeft Session-JoinedOf Party-Down)
french() { awk -v k="Tandem-$1" '/^public class TandemTextFrench/ { f = 1 } f && index($0, "\"" k "\"") { sub(/.*", "/, ""); sub(/"\);.*/, ""); print; exit }' scripts/tandem/Text.reds; }
ensure host
pgame stop >/dev/null 2>&1 || true
INSTANCE_LANGUAGE=fr-fr tools/instance.sh settings "$partner" | sed 's/^/  partner: /' || fail "the partner's language could not be set"
partner_join
pause 3 # settle: the screenshots show the join's notices
shotpair proof-french-joined
pmark
fails=0
for key in "${keys[@]}"; do
  pcmd text probe "$key"
  pause 1 # settle: a loop: its probe answered before the line is read (no failure here: the language goes back below)
  line=$(psince | grep -F "text probe: $key = " | tail -1)
  want=$(french "$key")
  got=$(sed -E 's/.*text probe: [^=]+ = "(.*)"; english.*/\1/' <<<"$line")
  note "$key: \"$got\" (French: \"$want\")"
  [[ $line == *"language fr-fr"* ]] || {
    note "the partner's game is not in French: ${line:-no probe}"
    fails=$((fails + 1))
  }
  [ "$got" = "$want" ] || fails=$((fails + 1))
done
shotpair proof-french-notice
# Ours, in English, as before.
mark
cmd text probe Session-YouLeft
expect 'text probe: Session-YouLeft = "You left the co-op session"' 5
# The partner back in English (stopped, set, started again: the harness
# reads it at the end), whatever the verdict.
pcmd coop leave
# Its goodbye heard here before it stops.
expect 'player [0-9]+ left' 12
pgame stop >/dev/null 2>&1 || true
INSTANCE_LANGUAGE=en-us tools/instance.sh settings "$partner" >/dev/null || note "the partner's language was not put back to English"
pgame ensure off >/dev/null 2>&1 || note "the partner did not start again"
[ "$fails" -eq 0 ] || fail "$fails French text(s) not shown as Text.reds has them"
reject 'watchdog: game thread silent'
