# A guest's locks

**A guest's locks** (the user, 2027-01-02: "it needs to be coherent else a
guest can be just locked of everything"; `locks_test.cpp`,
`tests/scripts/Locks.reds`, `story-locks-guest`, not run in game): a lock
holds while its reason does. Who puts one on a guest's V, and what takes it
off:

<!-- prettier-ignore -->
| Lock | Its reason | Off |
| --- | --- | --- |
| the host's set (weapons, sprint, jump, hacks, vehicles...) | the host's moment, within 40 m (50 to leave) of it, from its own V | the ledger (`Restrictions.Update`): walked off, taken away, apart, in the host's eyes, line lost, session over: the next check (0.25 s); the host's quest lifts them: 1.5 s later (`kLockLinger`: a tier down and up between two sections moves nothing) |
| NoCombat, Invulnerable | the host's scene of tier 3, 4 within 30 m (35 to leave) | the same |
| NoMovement, NoCameraControl, NoCombat, Invulnerable | in the host's eyes | the same, at once. Only offered them: NoCombat beside the scene, nothing elsewhere (`Posture::Holds`) |
| NoCombat, NoWorldInteractions, Invulnerable | our line lost, waited for | the line back, or the leave |
| its own story's: restrictions, scene tier 2 to 4, a call left up, a lock on fast travel | none: it waits, frozen, and would never lift them | as it arrives (`FreeFromOurStory`; `TandemCloseOwn`), what comes back in the 30 s after (`KeepFreed`; NoCombat for as long as it waits) |
| the host's glitches (`StoryEffect`) | the host's, within 30 m (35 to leave) | each tick (`FollowEffects`) |
| the game's own (a seat, a body carried, water, a takeover, a call, a fist fight) | what our V does | the game |
| a partner's optics, the pillion, the way down and up | each its own | `Optics.reds`, `PillionSeat.reds`, `Revive.reds` |
| saving | the session | the leave (`save: unlocked`) |

Under them all a net (core `story::Locks`, `LiftStray`, once a second): a
restriction, or a quest's lock on fast travel, on a V free to act (no scene,
seat, body, water, takeover, menu, trip; grouped, its story frozen) that
nothing above holds for 3 s is lifted and registered (`stray lock`,
[`degradations.md`](degradations.md)). The ledger follows what our V wears
(`CheckHeld`): swept by a fast travel or a death, they come back while the
moment lasts, and its end still leaves nothing.
