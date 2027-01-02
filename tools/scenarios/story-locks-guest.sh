# As a guest: the host's scene takes our weapons and our jump beside it and gives them back as we walk off; what our own waiting story leaves on a free V (no weapons, no phone) is lifted by itself; the phone is never the host's to take
# shellcheck shell=bash disable=SC2317
ensure join quest_freeze=on
allow_fallback 'stray lock' # put on our V on purpose below
cmd teleport home
# region: the host stands 5 m from our V and stays there as we go.
peer host --mode region --region-far 5 --region-walk-at -1 --region-npcs 0 --body male --restrict GameplayRestriction.NoCombat,GameplayRestriction.NoJump,GameplayRestriction.NoPhone --restrict-at 4 --restrict-for 60
expect 'in the session as player' 30
expect 'quest: own quests frozen' 10
expect 'story: our V freed from its own story, which waits' 40
expect 'story: GameplayRestriction.NoCombat on, with the host.s moment' 15
expect 'story: GameplayRestriction.NoJump on, with the host.s moment' 5
# Away from it: everything back at once.
mark
at h10
expect 'story: GameplayRestriction.NoCombat off' 10
expect 'story: GameplayRestriction.NoJump off' 5
# A lock of our own story's (a quest's node would): nothing in the session
# would ever lift it.
mark
cmd story restrict on GameplayRestriction.NoCombat
cmd story restrict on GameplayRestriction.NoPhone
expect 'story: GameplayRestriction.NoCombat (lifted: nothing had it on our V any more|off, our own story.s, which waits)' 10
expect 'story: GameplayRestriction.NoPhone (lifted: nothing had it on our V any more|off, our own story.s, which waits)' 10
happened 4 'locks lifted, each by the end of its reason'
reject 'watchdog: game thread silent'
# A human checks once: the weapon wheel and the phone open, and our V jumps and
# sprints, a few metres past the host's scene.
