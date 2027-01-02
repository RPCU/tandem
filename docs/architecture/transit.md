# Scripted transit and quest vehicles

The wheel of a car something else drives a partner about in (a cab, a scene's
ride), or that the host's quest put there and its V never drove, is no guest's: getting in there gives the passenger's seat, or a back one
(`TandemPillion.StoryWheel`; 0.5.7, not run in game).
One still on the street that the announcing game's quest has (marked so, kept from
dying, or held by a scene: `kTrafficQuest`) is boarded by nobody else before its
owner's V (`TandemTraffic.PartnersQuests`): a guest at the Delamain's wheel before the
host got in left it parked for good (stage test of The Heist, 2027-01-02).

## Inside the plugin

- **Scripted transit and quest vehicles** (`scripts/tandem/Transit.reds`,
  engine-knowledge §13.27). Each game sends its V's ride as `Transit`
  (kind, flags, the metro's stations, the vehicle, the seat; reliable,
  kept by the host for late joiners):
  - _A ride its game runs_ (`Ride`: a Delamain cab, a car an NPC drives, an
    AV; `Scene` when a story scene runs it: the player state machine's
    vehicle state Scene, tier 3+, or the `VehicleScene` tag). The rule "the
    driver's game owns the car" becomes "the game that moves the vehicle
    owns it": a V in a vehicle its own world moves, driving or not (for
    every AV `IsDriver` is false), sends that vehicle's `VehicleState`, so
    the others spawn its copy and seat the puppet as for a car it drives.
    NPCs seated in it (Panam at the wheel, Judy beside the host) go as
    `NpcSeat` (host to guests, kept while seated): a guest seats the proxy
    in the copy, deletes a seated proxy only once it is out of its seat, and
    puts the controller back when it gets out. The host's own vehicle is
    never moved nor reserved by anyone else: a remote player's puppet sits
    in it only in a seat nobody holds (`TandemVehicles.FreeSlot`; a seat the
    scene's passenger holds is never taken), else in another free one, else
    it is hidden until one frees.
  - _The host's quest scene vehicle_ (`Scene` with `kTransitSeats`): the
    quest runs on the host, so the scene and its vehicle are the host's,
    and nothing a guest does moves, reserves or empties a seat of it. A
    guest's V on foot within 20 m of the copy, up and out of combat, is
    asked once the ride has been open within its reach for 1 s (its seats
    settled: the copy, the puppet and the NPCs riding it seat over the first
    frames, a body re-seated on the way leaving its seat free for a moment;
    asked then, a guest chose a seat already taken and was told 6 s late,
    scene-ride-full 2026-12-23; `TandemTransit.Settled`), the game's way (a notice and two input hints, the keys co-op
    offers use): **Ride with NAME** (the phone key) or **Follow** (the
    reject key held); nothing chosen in 6 s while still near is riding;
    walking off (30 m) or getting into a car of its own is following.
    - _Ride, a free seat_ (a passenger or gunner seat nobody holds nor
      reserved, `AIVehicleAgent.IsSeatReserved`, nor claimed by a rider's
      word with its body still on the way: a partner whose seat is in that
      car, an NPC whose `NpcSeat` names it, `TandemTransit.Claimed`; never
      the driver's):
      seated in it, as the scene seats a companion. A seat the host's
      scene later wants (an NPC reserves it, or is mounted in it beside the
      puppet) is given up on the host, once per seat said
      (`puppets::YieldsSeat`, `TandemSeats.CheckSeat`): the puppet sits in
      another free seat or is hidden until one frees; the guest's own V
      keeps its seat there, the NPC's proxy taking another (to check in
      game: scenario `ride-seat-wanted`).
    - _No free seat_ (two-seat cars: the host with Panam or Johnny
      beside it, an NPC driving the host; 2026-11-27, the user's rule: a
      seat or nothing): the guest is not asked to ride. Within 20 m of the
      copy it is told once "No seat for you in NAME's ride: follow it, and
      join them when it is over" (`Transit-Full`) and follows; a seat taken
      between the question and the answer follows the same way. Before,
      such a guest was **carried along**: hidden, held by restrictions,
      mounted to the copy's `trunk_body` slot (or placed in the cabin 5
      times a second), its puppet hidden everywhere (`Transit` `Along`, kind
      4, which no game sends any more; its notice `Transit-RidingAlong`
      gone). A guest watching the host's moment is still carried with the
      host's V, unseen (`Spectate.reds` `Follow`, [`story.md`](story.md),
      "Spectating"): the watch's carry, not the ride's. As in GTA Online
      and Far Cry, a full car cannot be entered. Until 2026-12-15 every session start took
      those eight restrictions off our V (`TandemTransit.Restrict`) for a
      save made while carried, which no release made (the carry went
      before 0.2.0): it took a quest's own off too (a hub's `NoCombat`, a
      scene's `NoMovement` or `Invulnerable`). Gone. Still carried: a
      guest watching the host's view (`Spectate.reds` `Follow`, mounted to
      the copy of the host's vehicle), which is the watch, not a ride.
    - _Follow_ (chosen, or no free seat): nothing is done to the guest's V,
      the host's seat restrictions included (`Restrictions.reds` `IsRide`,
      core `records::kRide`: before 2026-12-13 a guest within 40 m wore the
      host's NoDriving, VehicleBlockExit and VehicleNoInteraction, and a car
      of its own could not be driven, left or entered:
      [`story-audit.md`](story-audit.md), finding 1). The host's marker sits
      on its car (Markers.reds); when the host's scene ride ends, the host
      offers everyone far from it to join (the regroup offer, "Join NAME",
      Travel.reds), so a guest left behind is brought to the destination
      if it says yes.
    - _The end, whatever ends it_: the host's V rides nothing any more (or
      another vehicle), the copy goes, the guest goes down (a downed V is
      never asked), or the session ends with the guest's world staying
      (`TandemTransit.LeaveRide`: the copy no longer moves): out of its
      seat. A shooting section inside the ride (V
      leans out: the state machine leaves Scene for Combat, no cinematic
      tier, no `VehicleScene` tag) is sent as `Ride` and is the same ride:
      the guest keeps its seat, and the host's regroup offer waits for the
      ride's real end (`TandemTransit.RideGoesOn`; to verify in game:
      scenario `scene-ride`, the host's `our ride: kind` lines through the
      Heist's escape).
    - _An answer holds for the ride_ (by its vehicle, until the host rides
      nothing): the host's fast-forward or seat change does not ask again.
      A guest that vanishes is the host's PlayerLeft as always.
    - _Rejected: an extra seat on the guest's copy only._ The host's game
      owns the car and its seats; the copy must look like the host's car
      (an extra body would sit where the host's world has nobody, or in
      Panam's lap), the host's game would still have to place the guest's
      puppet somewhere, and the scene could later seat someone where the
      guest sits.
  - _The NCART metro_ (`Metro`): V mounts an `ncartMetroObject` the
    `ue_metro` quest drives. **Deliberate exception to "one world, one
    owner": every game that rides runs its own train**, with its own
    passengers, and no train is ever copied or shared (no `Seat`, no
    `VehicleState`, the host lists no NPCs while it rides, a guest keeps
    its train's passengers). It is consistent because a metro ride is a
    scripted transit, not world state: the train follows a fixed line on
    a timetable, nothing on it outlives the ride, nobody else can act on
    it, and the only shared facts are where the rider is (its `PlayerState`,
    as always) and when it gets off; a shared train would need one game to
    run the other's quest. Elsewhere the rider's puppet sits in a train of
    that world when one is where the rider is (the entity the rider rides,
    if streamed there too, or the observer's own train, within 60/150 m,
    kept until 300 m; never the train the observer just got off, which its
    own ride's end may take out of the world with the puppet seated, the
    freeze of engine `vehicles.md` §13.101: the puppet gets off it within a
    quarter second, `TandemTransit.m_leftTrain`), in the rider's seat if
    free; otherwise it is hidden
    (PuppetVisibility.reds, reason `metro`; `noseat` for a puppet with no
    free seat), placed along the
    ride twice a second so the map marker follows, with a notice ("… is
    riding the NCART toward Japantown South"). When the ride ends it is
    shown again where the rider is, the exit station ("… got off the
    NCART at …").
  - _Skipping a ride_: the ride's own fast-forward is a tenfold speed-up of
    the world (`customFFTimeDilation`), not a teleport: kept, on the host
    too (it compresses a ride its owner runs alone; the clock moves on by
    what the ride takes either way), with what the network drives exempted
    as from a slow motion (Time.reds), and flagged (`kTransitSkipping`).
  - _Jumps_: a metro station's fast travel, or any other teleport of the
    rider, is the interpolation's teleport (Time and smoothing): the
    puppet is put there. A fast-forwarded train (≈ 250 m/s, 8 m per
    state) is motion, not a teleport.
  - _Follow-up, built: a guest gunner's fire._ shots from a seat travel as `Shot`, hits as
    `NpcHit` (the guest's own weapon); a vehicle's mounted weapons and its
    gunner seat are the vehicle owner's to give (`GunnerRequest`,
    `MountedFire`: the owner's real guns fire at the gunner's point, their
    hits the gunner's game's; the
    `VehicleFire{vehicle owner, weapon slot, target point, projectiles}`
    planned here before it was built), and NPC chase cars are shared world
    vehicles (`Chase`): [`vehicle-combat.md`](vehicle-combat.md).
  - Not yet verified in game: scenarios `metro`, `ride`, `scene-ride`,
    `scene-ride-full` (a two-seat car: follow, not asked),
    `scene-ride-follow` (a free back seat, follow chosen);
    `scene-ride-combat` (the scene turns into a shooting section: the seat
    kept; the mock host's `--scene-seconds`);
    `tools/game.sh cmd ride` logs our ride, the vehicle's seats and
    everyone's rides; `ride along` / `ride follow` answer the question;
    `ride npc [RECORD]` seats an NPC in our vehicle (a host test of
    `NpcSeat`).
