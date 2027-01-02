// One set of NPCs (docs/architecture/npcs.md, milestone 5; per-player regions:
// docs/architecture/regions.md). Every game runs the NPCs around its own V
// (m_known): it announces each one to the players linked with it and sends
// where they all are ten times a second. The others show each one as a
// proxy (m_proxies): the same record and appearance with its brain off
// (TandemProxies.Pacify), moved by tandem's controller like a remote player.
// "The host" in the comments below reads "the NPC's owner": the host's game
// was the only owner before regions.
//
// Fights: a hit on a proxy goes to its owner (Combat.reds), which applies it
// to the real NPC with its whole outcome (Outcomes.reds); health, poise,
// wounds, knock-outs and death come back to everyone who sees it.
//
// An NPC changes owner when its owner's V leaves it with another player
// near (Regions.reds: Give, Take): the giver's body becomes a proxy in
// place, the receiver's proxy wakes up.

public class TandemNpcKnown {
  public let id: EntityID;
  public let npc: Uint32;
  // The placed id it was announced with (TandemPlaced; none: not placed).
  public let placed: EntityID;
  // One taken over: where our game first saw it (TandemNpcProxy.post).
  public let post: Vector4;
  public let seen: Bool;
  // Health last sent (fraction 0..1; -1 none yet), with whether our game
  // cannot kill it now (1: Protected), and whether we said it died.
  public let health: Float;
  public let protect: Int32;
  public let dead: Bool;
  // Poise last sent (fraction; -1 none yet), and whether it was knocked out.
  public let poise: Float;
  public let down: Bool;
  // The last guest who hit it, and when: its killer when the game names none.
  public let lastHitBy: Uint32;
  public let lastHitAt: Float;
  // Which Vs it has detected, as last said (Detected's mask).
  public let detects: Int32;
  // How far from our V its senses trace every target, as last set
  // (KeepSight; 0: never set, the preset's own).
  public let sightTick: Float;
  // Its attitude to each V as last said (TandemAttitudes.Say), once said,
  // and when it was last read.
  public let attitudes: Int32;
  public let attitudesSaid: Bool;
  public let attitudesAt: Float;
  // When our own V last hit it (KillerOf: a guest's later hit or takedown
  // wins over the game naming our V).
  public let lastOwnHitAt: Float;
  // In the last whole round's states (its slice runs only then; `listing`:
  // in the states of the round in progress), and when its slower part last
  // ran (0: never; ShareSlow, npcs::SliceUrgent).
  public let listed: Bool;
  public let listing: Bool;
  public let slicedAt: Float;
  // When it was last scaled (Scaling.Own; 0: not yet, or a new body), and
  // whether its animation was sampled once (npcs::ScaleDue, SampleDue).
  public let scaledAt: Float;
  public let sampled: Bool;
  // Its records in NpcAnims and Scaling, as they last returned them: a
  // round looks none up (each lookup a walk of every NPC we run).
  public let animSent: ref<TandemNpcAnimSent>;
  public let scaled: ref<TandemScaled>;
  // The vehicle carrying our V it was seen seated in, and the seat, as
  // sent (NpcSeat): Panam at the wheel of the quest car we ride in.
  public let seatVehicle: EntityID;
  public let seat: CName;
  // Since when it sits in a vehicle not shared (0: it does not; RideOf).
  public let rideAt: Float;
  // Regions. A proxy we took over: one of our spawned entities (deleted when
  // it leaves the shared world), when its brain was switched on (0: checked
  // already), and until when a body spawned again for it may be missing.
  public let managed: Bool;
  public let wokeAt: Float;
  public let pendingUntil: Float;
  // When it was last said pinned (DropReborn, RePin; 0: never).
  public let pinAt: Float;
  public let record: TweakDBID;
  public let appearance: CName;
  // Where its body stood at the last round (DropReborn), once read.
  public let at: Vector4;
  public let atSet: Bool;
  // Whose vehicle that is, as sent: a player, or a shared world vehicle
  // (TandemStreet.SeatOwner).
  public let seatOwner: Uint32;
  // Its level (Levels.reds): the round it was last worked out in, our
  // modifier on it, its level and maximum health as last told to the
  // guests, and when they were last read.
  public let levelGen: Int32;
  public let levelSeen: Bool;
  public let levelMod: ref<gameStatModifierData>;
  public let levelShift: Float;
  public let levelSent: Float;
  public let healthSent: Float;
  public let levelAt: Float;
  // Its rarity (1 + gamedataNPCRarity; 0: never said), HitShapeArmor over
  // Armor and DamageReductionExplosion as last told (Levels.reds).
  public let raritySent: Int32;
  public let armorShareSent: Float;
  public let blastSent: Float;
}

public class TandemNpcProxy {
  public let npc: Uint32;
  public let id: EntityID;
  public let ready: Bool;
  // Our controller keeps its body against its own behaviour tree, as last
  // told to the plugin (HoldBody).
  public let keepsController: Bool;
  // No puppet slot for its body (SlotFor): it waits, asked again after
  // npcs::kSlotRetry (since slotAt); an idle one far off gave its own up.
  public let slotWaits: Bool;
  public let slotAt: Float;
  // When the entity first existed: the controller waits for its rig to load.
  public let seenAt: Float;
  // The host's NPC died: the proxy is a corpse, no longer moved or hit.
  // Our V was paid its defeat or knock-out (BountyManager.CompleteBounty:
  // level XP, street cred, its bounty): once per NPC, whatever body shows it
  // (the game's own guard, the body's m_awarded, is set by a queued event
  // and gone with the body: a new one after it got up, DefeatCredit and
  // KnockOut in one tick).
  public let rewarded: Bool;
  public let dead: Bool;
  // The host's health for it (fraction), applied once the proxy exists.
  public let health: Float;
  // The host's poise for it (fraction, -1 none yet); knocked out (a
  // non-lethal hit: its body lies there, still to be hit).
  public let poise: Float;
  public let down: Bool;
  // Its owner's cuts (NpcWound), in order: part + 8 * wound, + 64 while
  // the cut is still to be our hit's request (its sound, our perk); when
  // and where the last came; how many of them its present body has had
  // (TandemOutcomes.ShowWounds: a body made after them gets them too).
  public let wounds: array<Int32>;
  public let woundAt: Float;
  public let woundPosition: Vector4;
  public let woundsShown: Int32;
  // Its owner's NPC died before its body came (Die): the death owed to the
  // body when it comes (Ready), by whom, with or without its pool.
  public let deathOwed: Bool;
  public let deathKiller: Uint32;
  public let deathPool: Bool;
  // Where its spawn put it: which of its entry it is (StandIns.reds).
  public let post: Vector4;
  // A body of before our own load (NoteRetold): what it carried is not given
  // twice (TandemLoot.Emptied); its knock-out's was taken off it already.
  public let retold: Bool;
  public let emptied: Bool;
  // Its cuts put on again once its ragdoll was laid with more bodies than
  // its owner's (TandemOutcomes.Recut).
  public let recut: Bool;
  // Its owner's word on its attitude to each V as last applied
  // (TandemAttitudes.Mirror; npcs::AttitudeMask's form), once there is one.
  public let attitudes: Int32;
  public let attitudesSet: Bool;
  // Consistency checks (Check): since when the host has no such NPC, and
  // since when its body is gone (0: not so).
  public let orphanSince: Float;
  public let goneSince: Float;
  // Where the host says it sits (NpcSeat: whose vehicle, which seat; owner
  // 0: on foot), whether that is still to do, and where it sits here.
  public let seatOwner: Uint32;
  public let seatSlot: CName;
  public let seatChanged: Bool;
  public let seatRetryAt: Float;
  public let seatedIn: EntityID;
  public let seatedSlot: CName;
  // Seated, whether it still is (CheckSeated): when to look next, since when
  // it is out of its seat (0: not), and how often it was seated again since
  // it was last found in it.
  public let seatCheckAt: Float;
  public let seatLostAt: Float;
  public let seatTries: Int32;
  // Seated again, it slips out each time: not before then, and the wait now.
  public let seatAgainAt: Float;
  public let seatAgainWait: Float;
  // Said to sit and not seated yet, or not sitting yet in its seat: out of
  // sight (WaitUnseen), since when; whether it waited too long (SeatLate: said,
  // a player's passenger seen all the same), until its seat is said again; when its body was last told to
  // sit, its rig loaded (0: not yet).
  public let seatWaits: Bool;
  public let seatWaitAt: Float;
  // (...since when its street car has no body here: seatWaitAt starts once
  // it has one)
  public let seatNoCarAt: Float;
  public let seatLate: Bool;
  public let seatSatAt: Float;
  // Asked into its seat's workspot (TandemVehicles.SeatSpot).
  public let seatSpot: Bool;
  // On a bike and its hips never said that it sits: drawn all the same, as it is.
  public let seatAsIs: Bool;
  // How often its seat's workspot was left and taken again, its hips not saying
  // that it sits (NeverSits); 0 once drawn.
  public let seatAgain: Int32;
  // Animated out of our camera's sight too, as it sits (KeepAwake).
  public let seatAwake: Bool;
  // In its seat by its bones (npcs::ReadHips): what the last look read, when
  // the next is, and the reading it was last said drawn with (0: none).
  public let hips: Int32;
  public let hipsAt: Float;
  public let hipsSaid: Int32;
  // Out of a seat: our controller goes back on at this time.
  public let reattachAt: Float;
  // What it was spawned from (to bring it back, see Rebody).
  public let record: TweakDBID;
  public let appearance: CName;
  // The look asked and not worn, while its template loads to say whether
  // our game has that look (CheckLook; no token: nothing to check).
  public let lookAsked: CName;
  public let lookToken: ref<ResourceToken>;
  // Which of its look's variants its owner's game draws it in (0: not known).
  public let variant: Uint64;
  // Its owner's game cannot kill it now (NpcHealth's kNpcProtected): said
  // of our lethal hit on it (LastOfHealth).
  public let protect: Bool;
  // Its owner's NPC lies defeated, alive (NpcHealth's kNpcDefeated), and our
  // body lies limp with it (FollowDefeat); since when our body is down here
  // with no word of it from its owner (CheckDownHere; 0: not).
  public let defeated: Bool;
  public let limp: Bool;
  public let downHereAt: Float;
  // A new body laid down unconscious (LayDown): when last, how many times.
  public let laidAt: Float;
  public let layTries: Int32;
  // Regions: its body is the game's own entity (an NPC of ours we handed
  // over): never deleted, hidden when its proxy goes, woken up when the
  // session ends.
  public let native: Bool;
  // Its row in the owners' levels (TandemLevels.RowOf) and its entry in the
  // scaling (TandemScaling.Proxy), as last found.
  public let levelRow: Int32;
  public let scaled: ref<TandemScaled>;
  // Our modifier on it for the host's NPC's level (Levels.reds).
  public let levelMod: ref<gameStatModifierData>;
  public let levelShift: Float;
  // Our Health multiplier for its owner's NPC's maximum health (Levels.reds;
  // 0 or 1: none).
  public let healthMod: ref<gameStatModifierData>;
  public let healthFit: Float;
  // Our modifiers for its owner's NPC's defences its rarity scales
  // (Levels.reds; 0: none): HitShapeArmor over Armor, and
  // DamageReductionExplosion.
  public let armorMod: ref<gameStatModifierData>;
  public let armorFit: Float;
  public let blastMod: ref<gameStatModifierData>;
  public let blastFit: Float;
  // Since when its body has been far from its owner's NPC (Check; 0: not).
  public let strayAt: Float;
  // When our controller was last given back to it (KeepController; 0: never).
  public let controllerAt: Float;
}

// A proxy taken out of its seat, deleted a moment later (a body is deleted
// once it is no longer mounted, as System.reds does for puppets).
public class TandemNpcLeaving {
  public let id: EntityID;
  public let at: Float;
}

// A proxy that came a moment ago: which of our own NPCs is the same person
// is decided once its owner's word on what it is has had time to come
// (TandemNpcs.MergeTwins).
public class TandemTwinPending {
  public let npc: Uint32;
  public let owner: Uint32;
  public let record: TweakDBID;
  public let at: Vector4;
  public let since: Float;
}

// What another game computed for a hit it forwarded to our V, per damage
// type (gameAttackComputed's order): our game's rules may lower it, never
// raise it (Combat.reds CapForwarded).
// A hit another game computed, queued on our V (Forward): the damage the
// sender computed, and the armour penetration it sent.
public class TandemSentDamage {
  public let values: array<Float>;
  public let pierce: Float;
  // Another V's (PartnerFire.reds): which shot of theirs (0: none).
  public let shot: Uint32;
}

// Kept on the hit itself, set by the tick before the hit is queued: the
// hit queue's pipelines run in a parallel job, several hits at once on as
// many threads, each hit on one (research engine/combat.md §13.227), so
// what they ask of a hit is never in an array two of them change.
@addField(gameHitEvent)
public let tandemForwarded: ref<TandemSentDamage>;

// One our game ran that died, until the game has paid its killer (PayFallen).
public class TandemFallen {
  public let npc: Uint32;
  public let id: EntityID;
  public let killer: Uint32;
  public let at: Float;
}

public class TandemNpcs {
  private let m_game: GameInstance;
  // Our V where the last check saw it, and when it last moved far at once.
  private let m_vAt: Vector4;
  private let m_vJumpedAt: Float;
  private let m_clockAt: Float;
  private let m_checkedAt: Float;
  private let m_rebuilds: Int32;
  private let m_known: array<ref<TandemNpcKnown>>;
  private let m_last: Float;
  // The NPCs we share that stand near a V (Near): their places go 30 times
  // a second between two whole lists (netcode.md, NPC motion).
  private let m_lastNear: Float;
  // The dead we ran whose share is still to be paid (PayFallen).
  private let m_fallen: array<ref<TandemFallen>>;
  private let m_nearBodies: array<wref<NPCPuppet>>;
  private let m_nearIds: array<Uint32>;
  private let m_nearDetected: array<Int32>;
  private let m_nearRecords: array<TweakDBID>;
  // The near list the round in progress fills (RoundEnd makes it the one
  // ShareNear sends: the last whole round's until then).
  private let m_nextNearBodies: array<wref<NPCPuppet>>;
  private let m_nextNearIds: array<Uint32>;
  private let m_nextNearDetected: array<Int32>;
  private let m_nextNearRecords: array<TweakDBID>;
  // The round over frames (npcs.md, "The round in slices"): running since
  // m_roundAt; its NPCs (Around), their verdicts and known records
  // (Budget), the next one to take; what its first frame worked out; the
  // listed ones and their bodies (their states, read fresh at its end).
  private let m_roundOn: Bool;
  private let m_roundAt: Float;
  // Bodies kept from one frame to another are weak, here and in the three
  // lists below: a load keeps the session, and an NPC held past its world
  // was destroyed with the next one's systems, its persistent state's count
  // given back already (research re.md §13.642).
  private let m_roundAround: array<wref<NPCPuppet>>;
  private let m_roundVerdicts: array<Int32>;
  private let m_roundKnowns: array<ref<TandemNpcKnown>>;
  private let m_roundNext: Int32;
  private let m_roundHides: Bool;
  private let m_roundRiding: Bool;
  private let m_roundLedger: Bool;
  private let m_roundWithdrawn: Int32;
  private let m_roundTried: Int32;
  private let m_roundListed: array<ref<TandemNpcKnown>>;
  // What AdmitOf answered for each candidate this round (Admit), which
  // HoldBackDue reads at its end rather than asking again.
  private let m_roundAdmitIds: array<EntityID>;
  private let m_roundAdmits: array<Int32>;
  private let m_roundBodies: array<wref<NPCPuppet>>;
  // This round's states (Share): ids, places, orientations, detected masks.
  private let m_shareIds: array<Uint32>;
  private let m_sharePositions: array<Vector4>;
  private let m_shareOrientations: array<Quaternion>;
  private let m_shareDetected: array<Int32>;
  private let m_proxies: array<ref<TandemNpcProxy>>;
  // Regions: our V is inside a higher-ranked linked player's region: that
  // game populates the streets we both see, so our crowd is turned off and
  // what still spawns there is hidden. Alone in our region, our crowd is on.
    private let m_quiet: Bool;
  // ... unless tandem.ini own_crowd = keep: our crowd stays as the engine
  // runs it, said as `own crowd kept` while covered. m_kept: covered
  // meanwhile.
  private let m_keepRead: Bool;
  private let m_keep: Bool;
  private let m_kept: Bool;
  // Since when a linked player that outranks us has been unplaced (0: none
  // is), and whether we now take it to be with us.
  private let m_unplacedSince: Float;
  private let m_coveredSince: Float;
  private let m_assumeTogether: Bool;
  private let m_lastQuiet: Float;
  // When our crowd's density last changed (Traffic.reds waits after it).
  private let m_densityAt: Float;
  // The overlap: this game's setting (read once), the share of our crowd we
  // keep now, the null areas we keep (by the player whose region each
  // covers), and the NPCs left to their vehicle's fate.
  private let m_overlap: String;
  private let m_overlapRead: Bool;
  private let m_share: Float;
  private let m_nullPlayers: array<Uint32>;
  private let m_nullIds: array<Uint64>;
  private let m_nullLogged: Bool;
  private let m_riders: Int32;
  private let m_hidden: Int32;
  private let m_hiddenIds: array<EntityID>;
  // Our own story's people out of the host's (OwnStorysGone).
  private let m_storyGone: array<EntityID>;
  // The share round's lookup (LookUp), one entry per NPC of Around's list,
  // in its order: the NPC we run with that entity (Find), whether it is a
  // remote V's puppet (IsPuppet), a proxy (IsProxyEntity), one we hold back
  // (m_hiddenIds). Each was a walk of its list per NPC, every round.
  private let m_lookKnown: array<ref<TandemNpcKnown>>;
  private let m_lookPuppet: array<Bool>;
  private let m_lookProxy: array<Bool>;
  private let m_lookHidden: array<Bool>;
  // Those of them kept in the world, nowhere for our V (HoldBack,
  // TandemVisibility.Absent; "faded" in the logs), never hidden
  // for good: brought back when the session ends (ShowHeldBack).
  private let m_fadedIds: array<EntityID>;
  // Those of them found fighting though held back (CheckCalm), said once.
  private let m_heldActs: array<EntityID>;
  // Of those, the ones our V may talk to (a side character in its dialogue,
  // faded rather than hidden for good: Suppress), those lent to our V near
  // them now and the proxy that stood in for each (0: none), when last
  // looked at (LendNear).
  private let m_lendable: array<EntityID>;
  private let m_lentIds: array<EntityID>;
  private let m_lentProxies: array<Uint32>;
  // Of the lendable, our own vendors: lent for a talk under way only.
  private let m_talkVendors: array<EntityID>;
  private let m_lendAt: Float;
  // Who stands in for our own copies of the placed (StandIns.reds).
  private let m_stands: ref<TandemStandIns>;
  // Our own NPCs to hold back, since when our game saw each (SuppressSoon).
  private let m_freshIds: array<EntityID>;
  // Seated in the vehicles of ours we share (RefreshSeated): who, when read,
  // and how many the NPCs around our V lacked.
  private let m_seatedRiders: array<wref<NPCPuppet>>;
  private let m_seatedIds: array<EntityID>; // theirs, in the same order
  private let m_seatedAt: Float;
  private let m_seatedMissing: Int32;
  // The NPCs that came into our world (TandemAttitudes.TakeAttached), and
  // those of them within our region the NPCs around our V lacked
  // (RefreshUnlisted): when read, how many.
  private let m_attachedIds: array<EntityID>;
  private let m_unlisted: array<wref<NPCPuppet>>;
  private let m_unlistedIds: array<EntityID>; // theirs, in the same order
  private let m_unlistedAt: Float;
  private let m_unlistedLogged: Int32;
  // The budget a receiver holds (npcs::Shares): how many we share it cut
  // and how many candidates it kept waiting, as last said.
  private let m_budgetCut: Int32;
  private let m_budgetWait: Int32;
  private let m_budgetKnown: array<ref<TandemNpcKnown>>;
  // Riders the round's candidates were (Admit).
  private let m_roundRiders: Int32;
  // NPCs admitted to the shared world in this share round (the perf line's
  // slow tick names them).
  private let m_roundAdmitted: Int32;
  // The share's slower part in slices (Slice): the pass's NPCs as it began,
  // how many of them are done, when it began; the new ones this round sent
  // ahead of their slice (npcs::SliceUrgent).
  private let m_slice: array<ref<TandemNpcKnown>>;
  private let m_sliceDone: Int32;
  private let m_slicePassAt: Float;
  private let m_roundFresh: Int32;
  private let m_roundUrgent: Int32;
  // NPCs scaled, sampled and read whole in this tick, by the round or a
  // slice (the slow tick's line: perf.hpp TickNote), and the slices'
  // passes (each NPC's turn: npcs::ScaleDue, SampleDue).
  private let m_tickScaled: Int32;
  private let m_tickSampled: Int32;
  private let m_tickFull: Int32;
  private let m_slicePasses: Int32;
  // (test: npc seats off) proxies are not seated in shared vehicles.
  private let m_noStreetSeats: Bool;
  // When our V was last seen mounted (FollowSeat waits 5 s after it).
  private let m_rodeAt: Float;
  // No proxy seated before this (npcs::kSeatEvery, game-wide: FollowSeat).
  private let m_seatGateAt: Float;
  // The proxy past every seat gate this tick whose vehicle is nearest our V
  // (SeatIn), seated after the tick's proxies (Follow); how near.
  private let m_seatBid: ref<TandemNpcProxy>;
  private let m_seatBidMetres: Float;
  private let m_noSeatHold: Bool;
  // (test: npc seats hold) every seated proxy waits out of sight instead of
  // being mounted (FollowSeat, §13.154); so it does when the slide guard is
  // off (asked again every 5 s).
  private let m_seatsHold: Bool;
  private let m_seatsOffSaid: Bool;
  // A rider kept out of sight upright in its seat: said once a session.
  private let m_uprightSaid: Bool;
  private let m_guardOff: Bool;
  private let m_guardAt: Float;
  private let m_seatWaits: Int32;
  // (test: npc hide off) our own NPCs held back keep their looks.
  private let m_noHide: Bool;
  // (test: npc hide fade) every one is faded, none hidden irreversibly.
  private let m_fadeAll: Bool;
  private let m_faded: Int32;
  private let m_freshAt: array<Float>;
  // (npc list) NPCs that came or went in sight (TandemSight): proxies whose
  // body came, our own we held back, proxies that left; and our own held
  // back later because they were in sight.
  private let m_popIn: Int32;
  private let m_popOut: Int32;
  private let m_popWaited: Int32;
  // Proxies put back where their owner says (Check).
  private let m_strays: Int32;
  // Host: guests' status effects waiting for their puppet (the instigator).
  private let m_pendingEffects: array<TandemNpcEvent>;
  private let m_pendingSince: array<Float>;
  // Our player id in the session, and the game time (Tick).
  private let m_you: Uint32;
  private let m_now: Float;
  // The body whose melee hit last landed on our V, and when (LastMeleeBy).
  private let m_meleeBy: EntityID;
  private let m_meleeAt: Float;
  // The attack records other games named that ours lacks and what stood in
  // for each (pairs, one index), each logged once a session (Combat.reds
  // AttackRecord; SessionStarted clears them). One record has two stand-ins
  // (a shove, a bullet): "none" from a melee hit hid the bullet's line.
  private let m_standIns: array<TweakDBID>;
  private let m_standInsBy: array<TweakDBID>;
  // Guest: the host's NPCs' melee hits on our V waiting for their proxy to
  // be drawn landing them (TandemFight.MeleeHold): the hit, its armour
  // penetration, when it runs.
  private let m_held: array<ref<gameHitEvent>>;
  private let m_heldPierce: array<Float>;
  private let m_heldUntil: array<Float>;
  // Host: how far each NPC is in noticing each guest, gathered by Share and
  // sent every other round (5 Hz; Stealth.reds shows it on the guest).
  private let m_awareNpcs: array<Uint32>;
  private let m_awarePlayers: array<Uint32>;
  private let m_awareLevels: array<Float>;
  private let m_rounds: Int32;
  // Guest: proxies on their way out of a seat.
  private let m_leaving: array<ref<TandemNpcLeaving>>;
  // How they animate (NpcAnims.reds): sampled here, followed on proxies.
  private let m_anims: ref<TandemNpcAnims>;
  // Guest: the consistency checks (Check): when they last ran, and the
  // NPCs the host shares that we do not show, since when.
  private let m_lastCheck: Float;
  private let m_lastRefit: Float;
  private let m_missingIds: array<Uint32>;
  private let m_missingSince: array<Float>;
  // The last proxies that went, how and when: a respawn from the record
  // says what took the one before (phone-regroup 2026-12-01: 13 respawns,
  // their cause not in the log).
  private let m_goneIds: array<Uint32>;
  private let m_goneAt: array<Float>;
  private let m_goneWhy: array<String>;
  // NPCs of ours handed over in a street car whose body had left our world
  // (the traffic took the car and its riders as it was handed over): no
  // proxy until that car's body is here, then one in their seat (Lost,
  // Carried). Their seat's owner and slot, and when they were noted.
  private let m_carriedIds: array<Uint32>;
  private let m_carriedOwners: array<Uint32>;
  private let m_carriedSlots: array<CName>;
  private let m_carriedAt: array<Float>;
  // NPCs of ours handed over with no body here (streamed out as our V
  // left): each is owed a proxy, which the next check spawns (Owe).
  private let m_owedIds: array<Uint32>;
  private let m_owedAt: array<Float>;
  // Each V's level, the session's, and our NPCs' or proxies' (Levels.reds).
  private let m_levels: ref<TandemLevels>;
  // Enemies tougher for each extra player near them (Scaling.reds).
  private let m_scaling: ref<TandemScaling>;
  // The session's dead (Ledger.reds), and the proxies whose twin among our
  // own NPCs is still to be found.
  private let m_ledger: ref<TandemLedger>;
  private let m_twins: array<ref<TandemTwinPending>>;
  // Stand-ins announced whose person of ours just streamed in there, and
  // what came about each since: taken in order a moment later
  // (npcs::StandInWaits).
  private let m_waiting: array<TandemNpcEvent>;
  // Hand-overs to us whose body is not here yet (npcs::TakeWaits), and since
  // when.
  private let m_takes: array<TandemRegionEvent>;
  private let m_takesAt: array<Float>;
  // Which fifth of those held back is looked at this round (ReleaseHeld).
  private let m_releaseTurn: Int32;
  // The bosses we run and show (Bosses.reds).
  private let m_bosses: ref<TandemBosses>;
  // Ours fighting a puppet animate as seen (AnimFocus.reds).
  private let m_focus: ref<TandemAnimFocus>;

  public func Ledger() -> ref<TandemLedger> {
    return this.m_ledger;
  }

  public func Levels() -> ref<TandemLevels> {
    return this.m_levels;
  }

  public func Scaling() -> ref<TandemScaling> {
    return this.m_scaling;
  }

  public func Anims() -> ref<TandemNpcAnims> {
    return this.m_anims;
  }

  public func Bosses() -> ref<TandemBosses> {
    return this.m_bosses;
  }

  // An owner's word: how many players one of its NPCs is scaled for, on its
  // proxy if it is there.
  public func SetScale(npc: Uint32, players: Int32) -> Void {
    this.m_scaling.Word(npc, players);
    let proxy = this.FindProxy(npc);
    if IsDefined(proxy) && proxy.seenAt > 0.0 && !proxy.dead {
      let body = this.ProxyBody(proxy.id) as ScriptedPuppet;
      if IsDefined(body) {
        proxy.scaled = this.m_scaling.Proxy(npc, body, proxy.scaled);
      }
    }
  }

  // An NPC's level and maximum health as its owner says (the host, or a
  // guest for an NPC of its own, regions.md), on our proxy of it if it is
  // there.
  public func SetLevel(npc: Uint32, level: Float, health: Float) -> Void {
    this.m_levels.OnNpc(npc, level, health);
    let proxy = this.FindProxy(npc);
    if IsDefined(proxy) && proxy.seenAt > 0.0 {
      // (A body handed over in place is the game's own: ProxyBody.)
      let body = this.ProxyBody(proxy.id) as ScriptedPuppet;
      if IsDefined(body) {
        this.m_levels.Proxy(proxy, body, this.m_scaling.HealthFactor(npc, body.GetEntityID()));
        this.ApplyHealth(proxy);
      }
    }
  }

  // An NPC's rarity and the defences it scales as its owner says (the
  // host, or a guest for an NPC of its own), on our proxy of it if it is
  // there (Levels.reds).
  public func SetRarity(npc: Uint32, rarity: Int32, armorShare: Float, blast: Float) -> Void {
    this.m_levels.OnRarity(npc, rarity, armorShare, blast);
    let proxy = this.FindProxy(npc);
    if IsDefined(proxy) && proxy.seenAt > 0.0 {
      let body = this.ProxyBody(proxy.id) as ScriptedPuppet;
      if IsDefined(body) && this.m_levels.Proxy(proxy, body, this.m_scaling.HealthFactor(npc, body.GetEntityID())) {
        this.ApplyHealth(proxy);
      }
    }
  }

  // Each living proxy once a second: its owner's count of players (a word
  // that came before its body, a rule that changed), then its level and
  // maximum health again (what the engine set on its body after it
  // spawned). True on the frame it runs.
  private func RefitProxies(now: Float) -> Bool {
    if now - this.m_lastRefit < 1.0 {
      return false;
    }
    this.m_lastRefit = now;
    for proxy in this.m_proxies {
      if !proxy.dead && proxy.seenAt > 0.0 {
        let body = this.ProxyBody(proxy.id) as ScriptedPuppet;
        if IsDefined(body) && !body.IsDead() {
          proxy.scaled = this.m_scaling.Proxy(proxy.npc, body, proxy.scaled);
          if this.m_levels.Proxy(proxy, body, this.m_scaling.HealthFactorKept(proxy.npc, body.GetEntityID(), proxy.scaled)) {
            this.ApplyHealth(proxy);
          }
        }
      }
    }
    return true;
  }

  // Host: the NPCs we share (Scenes.reds asks which of them act in a scene).
  public func Known() -> array<ref<TandemNpcKnown>> {
    return this.m_known;
  }

  public static func Range() -> Float {
    return TandemRegionRules.Share();
  }

  // What we share at most (protocol.hpp kMaxNpcsShared; the endpoint cuts
  // the list into datagrams). The nearest first (Share): a busy street had
  // 78 within the 100 m share (a Kabuki crossing, 2026-11-23).
  public static func MaxShared() -> Int32 {
    return TandemNpcRules.MaxShared();
  }

  // Within this of a V (ours or a partner's), an NPC's place goes 30 times a
  // second, not 10: where a player looks closely (netcode.md, NPC motion).
  public static func NearRange() -> Float {
    return TandemNpcRules.NearRange();
  }

  public static func NearInterval() -> Float {
    return TandemNpcRules.NearInterval();
  }

  // A session started: each stand-in is said again in it (its fallback is
  // the session's, read at its end and by the other players).
  public func SessionStarted() -> Void {
    ArrayClear(this.m_standIns);
    ArrayClear(this.m_standInsBy);
  }

  public func Start(game: GameInstance) -> Void {
    this.m_game = game;
    this.m_anims = new TandemNpcAnims();
    this.m_anims.Start(game, this);
    this.m_levels = new TandemLevels();
    this.m_levels.Start(game);
    this.m_scaling = new TandemScaling();
    this.m_scaling.Start(game);
    this.m_ledger = new TandemLedger();
    this.m_ledger.Start(game);
    this.m_bosses = new TandemBosses();
    this.m_bosses.Start(game);
    this.m_focus = new TandemAnimFocus();
    this.m_focus.Start(game);
    this.m_stands = new TandemStandIns();
    this.m_stands.Start(game, this);
    this.m_share = 1.0;
    // The plugin's plan of null areas outlives our scripts (a save loaded
    // inside the session runs no Stop): forgotten, so each cover is placed
    // anew here, not taken for placed already (our crowd spawned inside it
    // until its next step). The old world's areas went with it.
    TandemRegions.NullSteps(0.0, false);
  }

  // The recorder, solo (System.reds RecordTick): the NPCs around our V as a
  // host shares them, nothing else (no hits to take, no crowd change).
  public func RecordTick(now: Float) -> Void {
    this.m_you = 0u;
    this.m_now = now;
    this.m_anims.Events(now, 0u);
    if now - this.m_last >= 0.1 {
      this.m_last = now;
      this.Share();
    }
  }

  public func Tick(now: Float, you: Uint32) -> Void {
    this.m_you = you;
    this.m_now = now;
    this.m_tickScaled = 0;
    this.m_tickSampled = 0;
    this.m_tickFull = 0;
    this.m_levels.Tick(now);
    // Who runs which NPC first (regions): a hand-over moves an NPC between
    // the two lists below.
    this.TakeRegionEvents(now);
    // The owner's side: the NPCs our game runs.
    this.TakeHits();
    // What the game changed on our NPCs' animation since the last frame.
    this.m_anims.Events(now, you);
    // (the perf line's parts of the "npcs" section: plugin/src/perf.hpp)
    TandemNative.PerfMark(27);
    let begins = this.RoundDue(now);
    if begins {
      this.m_last = now;
      this.SharePart(34);
      this.UpdateQuiet();
      this.SharePart(27);
    }
    let begun = this.TickRound(now, begins);
    this.SharePart(48);
    this.Slice(begun);
    this.PayFallen();
    // Scaled, sampled and read whole in this tick (perf.hpp TickNote).
    TandemNative.PerfNote(4, this.m_tickScaled);
    TandemNative.PerfNote(5, this.m_tickSampled);
    TandemNative.PerfNote(10, this.m_tickFull);
    // The proxies' side: the NPCs the players linked with us run.
    TandemNative.PerfMark(28);
    this.Follow(now);
    TandemNative.PerfMark(29);
    let refit = this.RefitProxies(now);
    this.m_bosses.Tick(this, now, you);
    TandemNative.PerfMark(30);
    this.m_ledger.Tick(now, you, this);
    this.TakePlayerHits();
    TandemNative.PerfMark(31);
    // (Never on the frame of the other walk over every proxy: the next.)
    if !refit && now - this.m_lastCheck >= 1.0 {
      this.m_lastCheck = now;
      this.Check(now);
    }
    if now - this.m_lendAt >= 0.5 || now < this.m_lendAt {
      this.m_lendAt = now;
      this.LendNear();
    }
    let outcomes = TandemOutcomes.Of(this.m_game);
    if IsDefined(outcomes) {
      outcomes.Tick(now, you, this);
      TandemAssists.Tick(this.m_game);
    }
  }

  // Whether a round begins on this frame: none running, the last begun
  // 0.1 s ago or more. One running since a clock that went back (a load),
  // or for over a second (it cannot: the pace takes every NPC by
  // kRoundPassS), is dropped first.
  private func RoundDue(now: Float) -> Bool {
    if this.m_roundOn && (now < this.m_roundAt || now - this.m_roundAt > 1.0) {
      TandemNative.Log(s"npcs: a share round of \(this.m_roundAt) s dropped at \(now) s, \(this.m_roundNext) of \(ArraySize(this.m_roundAround)) done");
      this.RoundDrop();
    }
    return !this.m_roundOn && (now - this.m_last >= 0.1 || now < this.m_last);
  }

  // The round: Around and Budget on its first frame (`begins`), its NPCs
  // over the next ones, a budget a frame (RoundStep), its end once all are
  // done. The near list between, from the last whole round. True on the
  // round's first frame (its slices wait for the next one).
  private func TickRound(now: Float, begins: Bool) -> Bool {
    let begun = false;
    if begins {
      this.m_lastNear = now;
      begun = this.RoundBegin();
      TandemNative.PerfNote(11, 1);
    } else if this.m_roundOn {
      TandemNative.PerfNote(11, 2);
      if this.RoundStep(false) {
        TandemNative.PerfNote(11, 3);
        this.RoundEnd();
        // The whole list said: the near list's next after its interval.
        this.m_lastNear = now;
      }
      this.SharePart(27);
    }
    if !begun && now - this.m_lastNear >= TandemNpcs.NearInterval() {
      this.m_lastNear = now;
      this.ShareNear();
    }
    return begun;
  }

  // A new id of our own range: our player id minus one in the top 8 bits
  // (tandem/regions.hpp MakeNpcId; the host's are as they always were, and
  // so are the recorder's, solo: m_you 0). The counter is the plugin's: a
  // save loaded inside the session makes this script anew, while the
  // session still holds the ids it gave (research §13.349).
  private func NewId() -> Uint32 {
    return TandemRegions.NewNpcId(this.m_you);
  }

  // The body of a proxy: one of our spawned entities, or (handed over in
  // place) the game's own.
  public func ProxyBody(id: EntityID) -> ref<Entity> {
    let body = GameInstance.GetDynamicEntitySystem().GetEntity(id);
    if !IsDefined(body) {
      body = GameInstance.FindEntityByID(this.m_game, id);
    }
    return body;
  }

  // A proxy leaves: deleted when it is ours; a body of the game's own (an
  // NPC of ours we handed over) is hidden for good instead: it belongs to
  // another player's world now. One that holds a weapon is kept out of the
  // way in the world, as HoldBack does: HideIrreversibly on an armed
  // NPC took the game down a moment later (engine/npcs.md §13.154).
  private func Dispose(proxy: ref<TandemNpcProxy>) -> Void {
    if proxy.native {
      let body = GameInstance.FindEntityByID(this.m_game, proxy.id) as ScriptedPuppet;
      // Its owner's level off it: it may be back one day (ReleaseHeld).
      this.m_levels.ReleaseProxy(proxy, proxy.id);
      if IsDefined(body) && !ArrayContains(this.m_hiddenIds, proxy.id) {
        let transactions = GameInstance.GetTransactionSystem(this.m_game);
        let right = transactions.GetItemInSlot(body, t"AttachmentSlots.WeaponRight");
        let left = transactions.GetItemInSlot(body, t"AttachmentSlots.WeaponLeft");
        if IsDefined(right) || IsDefined(left) || EntityID.IsDefined(TandemPlaced.IdOf(body)) {
          TandemProxies.OutOfFight(body);
          TandemVisibility.Absent(this.m_game, body, true);
          this.m_faded += 1;
          ArrayPush(this.m_fadedIds, proxy.id);
        } else {
          TandemWheels.HideForGood(body);
        }
        ArrayPush(this.m_hiddenIds, proxy.id);
      }
    } else {
      TandemEntities.Delete(proxy.id);
    }
  }

  // Our V rides the NCART: every game runs its own train, passengers and
  // all, so those NPCs are not shared (the host's would float along the
  // line on the guests' screens, with no train under them).
  private func OnMetro() -> Bool {
    let player = GetPlayer(this.m_game);
    let car: wref<VehicleObject>;
    return IsDefined(player) && VehicleComponent.GetVehicle(this.m_game, player, car) && TandemTransit.IsMetro(this.m_game, player, car);
  }

  // ---- guest: the host's NPCs hitting our V ----

  // Each hit runs on our V through our own damage system (the target's side
  // of the hit by our game's rules), from the NPC's proxy when we have it.
  // A melee hit waits until its proxy is drawn landing it (the host decided
  // it a network trip and an interpolation delay ahead of what we see), so
  // a block, a parry or a dodge is timed against the swing on our screen,
  // as in single player (docs/architecture/combat-coverage.md).
  private func TakePlayerHits() -> Void {
    let damage = GameInstance.GetDamageSystem(this.m_game);
    for hit in TandemNative.TakePlayerHits() {
      let proxy: ref<ScriptedPuppet>;
      let known = hit.npc != 0u ? this.FindProxy(hit.npc) : null;
      if IsDefined(known) {
        // (A body of our own game handed over in place is no spawned entity.)
        proxy = this.ProxyBody(known.id) as ScriptedPuppet;
      }
      let event = TandemCombat.PlayerHitEvent(this.m_game, hit, proxy);
      if IsDefined(event) {
        let hold = (hit.flags & 4) != 0 && IsDefined(proxy) ? TandemFight.MeleeHold(hit.npc) : 0.0;
        if hold > 0.005 && ArraySize(this.m_held) < 16 {
          ArrayPush(this.m_held, event);
          ArrayPush(this.m_heldPierce, hit.pierce);
          ArrayPush(this.m_heldUntil, this.m_now + hold);
          // (each hit: a scenario awaits one after its mark; once per game
          // run, an earlier one hid it, 2026-12-06)
          TandemNative.LogDebug(s"npcs: npc \(hit.npc)'s melee hit on our V held \(hold * 1000.0) ms, until its proxy lands it");
        } else {
          this.RunPlayerHit(damage, event, hit.pierce);
        }
        TandemNative.Log(s"npcs: hit by npc \(hit.npc)\(IsDefined(proxy) ? "" : " (no proxy)"): \(hit.physical) physical, \(hit.thermal) thermal, \(hit.electric) electric, \(hit.chemical) chemical, type \(hit.attackType), attack \(TandemNames.Of(hit.attack))");
      }
    }
    let i = 0;
    while i < ArraySize(this.m_held) {
      if this.m_now >= this.m_heldUntil[i] {
        this.RunPlayerHit(damage, this.m_held[i], this.m_heldPierce[i]);
        ArrayErase(this.m_held, i);
        ArrayErase(this.m_heldPierce, i);
        ArrayErase(this.m_heldUntil, i);
      } else {
        i += 1;
      }
    }
  }

  private func RunPlayerHit(damage: ref<DamageSystem>, event: ref<gameHitEvent>, pierce: Float) -> Void {
    this.Forward(event, pierce);
    this.NoteMeleeLanding(event);
    damage.QueueHitEvent(event, event.target);
  }

  // A melee hit as it lands on our V: what vanilla's defence reads of it
  // (DamageManager.ProcessDefensiveState, final.reds (2.50):178173): our
  // block and parry states, and its attacker's facing against ours (blocked
  // or parried only from more than 135 degrees,
  // IsValidDirectionToDefendMeleeAttack :178131), the attacker being the
  // NPC's proxy (research §13.219).
  private func NoteMeleeLanding(event: ref<gameHitEvent>) -> Void {
    let v = event.target;
    let attacker = event.attackData.GetInstigator();
    if !IsDefined(v) || !IsDefined(attacker) || !AttackData.IsMelee(event.attackData.GetAttackType()) {
      return;
    }
    let stats = GameInstance.GetStatsSystem(this.m_game);
    let id = Cast<StatsObjectID>(v.GetEntityID());
    this.m_meleeBy = attacker.GetEntityID();
    this.m_meleeAt = this.m_now;
    let angle = Vector4.GetAngleBetween(attacker.GetWorldForward(), v.GetWorldForward());
    let away = Vector4.Distance(attacker.GetWorldPosition(), v.GetWorldPosition());
    TandemNative.LogDebug(s"npcs: npc \(TandemCombat.ProxyNpc(this.m_game, attacker))'s melee hit lands on our V: blocking \(stats.GetStatValue(id, gamedataStatType.IsBlocking)), parrying \(stats.GetStatValue(id, gamedataStatType.IsDeflecting)), facing \(angle) degrees from its proxy's (defended above 135), the proxy \(away) m off");
  }

  // The body whose melee hit last landed on our V (NoteMeleeLanding), if
  // within `seconds` (the test pilot's `target attacker`).
  public func LastMeleeBy(seconds: Float) -> EntityID {
    if !EntityID.IsDefined(this.m_meleeBy) || this.m_now - this.m_meleeAt > seconds {
      return EntityID.FromHash(0ul);
    }
    return this.m_meleeBy;
  }

  // Guest: the host's NPCs' hits on our V queued in our damage system
  // (Combat.reds), until their pipeline ends: what the sender computed is
  // on the hit (tandemForwarded).
  public func IsForwarded(hit: ref<gameHitEvent>) -> Bool {
    return IsDefined(hit) && IsDefined(hit.tandemForwarded);
  }

  // The damage the sender computed, as the hit was queued here.
  public func ForwardedSent(hit: ref<gameHitEvent>, out sent: array<Float>) -> Bool {
    let forwarded = IsDefined(hit) ? hit.tandemForwarded : null;
    if !IsDefined(forwarded) {
      return false;
    }
    sent = forwarded.values;
    return true;
  }

  public func NoteStandIn(attack: TweakDBID, standIn: TweakDBID) -> Void {
    let i = 0;
    while i < ArraySize(this.m_standIns) {
      if this.m_standIns[i] == attack && this.m_standInsBy[i] == standIn {
        return;
      }
      i += 1;
    }
    if ArraySize(this.m_standIns) >= 64 {
      return;
    }
    ArrayPush(this.m_standIns, attack);
    ArrayPush(this.m_standInsBy, standIn);
    TandemNative.Log(s"combat: attack \(TandemNames.Of(attack)) unknown here, stood in by \(TandemNames.Of(standIn)) (its damage: at most the sender's)");
    // A hit that names no attack (the mock player's) has nothing to stand
    // in for; a record this game lacks (a mod's) is the fallback.
    if TDBID.IsValid(attack) {
      TandemDegraded.Fallback("record substituted", s"attack \(TandemNames.Of(attack)) unknown here: stood in by \(TandemNames.Of(standIn))");
    }
  }

  public func ForwardedPierce(hit: ref<gameHitEvent>, out pierce: Float) -> Bool {
    let forwarded = IsDefined(hit) ? hit.tandemForwarded : null;
    if !IsDefined(forwarded) {
      return false;
    }
    pierce = forwarded.pierce;
    return true;
  }

  // A hit another game computed, about to be queued on our V: the host's
  // NPC's, another V's area effect (Outcomes.reds). The tick, before the
  // hit is queued (the queue publishes it to the pipeline's job).
  public func Forward(hit: ref<gameHitEvent>, pierce: Float) -> Void {
    let sent = new TandemSentDamage();
    sent.values = hit.attackComputed.GetAttackValues();
    sent.pierce = pierce;
    hit.tandemForwarded = sent;
  }

  // Its pipeline ended (the hit's own job: only the hit is changed).
  public func Forget(hit: ref<gameHitEvent>) -> Void {
    if IsDefined(hit) {
      hit.tandemForwarded = null;
    }
  }

  // The session is over: the host's NPCs go, our crowd comes back. (Our own
  // NPCs hidden meanwhile stay hidden until they stream out.)
  public func End() -> Void {
    // The slices' pass and a round in progress: none of this session's NPCs
    // kept for the next.
    this.RoundDrop();
    ArrayClear(this.m_slice);
    this.m_sliceDone = 0;
    for proxy in this.m_proxies {
      TandemNative.UnregisterPuppet(TandemNative.NpcPuppetId(proxy.npc));
      this.Unseat(proxy);
      if proxy.native {
        // Ours before we handed it over, and nobody runs it any more: back
        // to our own game.
        let own = GameInstance.FindEntityByID(this.m_game, proxy.id) as ScriptedPuppet;
        // Its owner's level off it: our own game's NPC again.
        this.m_levels.ReleaseProxy(proxy, proxy.id);
        if IsDefined(own) && !proxy.dead {
          TandemProxies.Wake(own);
        }
        this.ShowSeatless(proxy, own);
      } else {
        TandemEntities.Delete(proxy.id);
      }
    }
    for leaving in this.m_leaving {
      TandemEntities.Delete(leaving.id);
    }
    ArrayClear(this.m_leaving);
    ArrayClear(this.m_proxies);
    // Host: our NPCs are scaled to our V again, and for one player.
    for known in this.m_known {
      this.m_levels.Release(known, known.id);
      // A proxy we took over is one of our spawned entities, the game never
      // streams it out (Gone): it goes with the session as the proxies do,
      // or it stood for good beside our own copy shown again below.
      if known.managed {
        this.DeleteTaken(known);
      }
    }
    this.m_scaling.End();
    this.m_ledger.End();
    this.m_bosses.End();
    this.m_focus.End();
    this.m_stands.End();
    ArrayClear(this.m_twins);
    ArrayClear(this.m_waiting);
    ArrayClear(this.m_takes);
    ArrayClear(this.m_takesAt);
    ArrayClear(this.m_known);
    ArrayClear(this.m_fallen);
    this.m_anims.Clear();
    ArrayClear(this.m_missingIds);
    ArrayClear(this.m_missingSince);
    ArrayClear(this.m_goneIds);
    ArrayClear(this.m_goneAt);
    ArrayClear(this.m_goneWhy);
    ArrayClear(this.m_carriedIds);
    ArrayClear(this.m_carriedOwners);
    ArrayClear(this.m_carriedSlots);
    ArrayClear(this.m_carriedAt);
    this.m_uprightSaid = false;
    ArrayClear(this.m_owedIds);
    ArrayClear(this.m_owedAt);
    this.ShowHeldBack();
    this.Stop();
  }

  // The session is over in a world that stays: our own NPCs held back for
  // a proxy that stood in their place (HoldBack: brain off, reactions off,
  // faded out) are ours alone again, as a lent one is given its brain and
  // its body (LendOut). They stayed frozen and unseen until they streamed
  // out: a guest leaving beside its own Misty or Judy kept an empty room.
  // One hidden for good (the unarmed crowd, out of sight) comes back with
  // its next streaming, as before.
  private func ShowHeldBack() -> Void {
    let shown = 0;
    for id in this.m_fadedIds {
      let body = GameInstance.FindEntityByID(this.m_game, id) as ScriptedPuppet;
      if IsDefined(body) && !body.IsDead() {
        this.ShowOwn(body);
        shown += 1;
      }
    }
    if shown > 0 {
      TandemNative.Log(s"npcs: \(shown) of our own NPCs held back are ours again (brain on, faded in): the session is over");
    }
  }

  // A proxy out of its seat at once (the session is over). Deleting a body
  // just taken out of a car copy was not seen to hurt (§13.6: the vehicle's
  // deletion does); seated proxies only exist with a ride going on.
  private func Unseat(proxy: ref<TandemNpcProxy>) -> Void {
    let body = this.ProxyBody(proxy.id) as GameObject;
    if EntityID.IsDefined(proxy.seatedIn) && IsDefined(body) {
      TandemVehicles.LeaveSeatSpot(this.m_game, body, proxy.seatedIn);
      TandemVehicles.Unseat(this.m_game, body, proxy.seatedIn, proxy.seatedSlot);
    }
    if EntityID.IsDefined(proxy.seatedIn) {
      TandemNative.HoldPuppet(TandemNative.NpcPuppetId(proxy.npc), false);
    }
    let none = EntityID.FromHash(0ul);
    proxy.seatedIn = none;
    this.KeepAwake(proxy);
  }

  // The game's crowd back as it was (leaving the session), and our difficulty.
  public func Stop() -> Void {
    let system = TandemCombat.System(this.m_game);
    if IsDefined(system) {
      system.Outcomes().End();
    }
    this.m_levels.End();
    this.m_scaling.End();
    ArrayClear(this.m_hiddenIds);
    ArrayClear(this.m_storyGone);
    ArrayClear(this.m_fadedIds);
    ArrayClear(this.m_heldActs);
    ArrayClear(this.m_lendable);
    ArrayClear(this.m_lentIds);
    ArrayClear(this.m_lentProxies);
    ArrayClear(this.m_talkVendors);
    if this.m_kept {
      this.m_kept = false;
      TandemDegraded.Over("own crowd kept");
    }
    if this.m_quiet || this.m_share < 0.95 {
      GameInstance.GetCommunitySystem(this.m_game).ResetDensityModifier();
      this.m_quiet = false;
    }
    TandemStreet.SpawnersOff(false);
    this.m_share = 1.0;
    this.UpdateNullAreas(false);
  }

  public func Hidden() -> Int32 {
    return this.m_hidden;
  }

  // Since our crowd's density last changed (a large number: never).
  public func DensityFor() -> Float {
    return this.m_densityAt > 0.0 && this.m_now >= this.m_densityAt ? this.m_now - this.m_densityAt : 1000.0;
  }

  // tandem.ini own_crowd = keep: our crowd is never held back (UpdateQuiet,
  // Admitted; Traffic.reds ShareNew).
  public func KeepsOwnCrowd() -> Bool {
    if !this.m_keepRead {
      this.m_keepRead = true;
      this.m_keep = Equals(TandemNative.Setting("own_crowd"), "keep");
    }
    return this.m_keep;
  }

  // Our own crowd is off (our V deep in a linked player's region): no save
  // meanwhile (Saves.reds).
  public func Quiet() -> Bool {
    return this.m_quiet;
  }

  // ---- regions: our crowd, and what we hold back ----

  // Our own crowd where a higher-ranked linked player's region covers the
  // world (its game populates what we both see; regions.md §6). Deep inside
  // it (45 m of its V, back beyond 60 m) our crowd is off. Around it, by
  // this game's `overlap` setting: "density", the crowd's density follows
  // the part of our region no cover overlaps; "area", a crowd null area is
  // kept over each cover (pedestrians and traffic spawn nowhere in it); "off",
  // nothing more. Alone in our region our game is the single-player game.
  private func ReadOverlap() -> Void {
    if !this.m_overlapRead {
      this.m_overlapRead = true;
      this.m_overlap = TandemNative.Setting("overlap");
    }
  }

  // Covered as UpdateQuiet last found us: our crowd off, or kept (own_crowd).
  private func Covered() -> Bool {
    return this.m_quiet || this.m_kept;
  }

  // own_crowd = keep: nothing of our crowd is switched off, thinned or
  // hidden; while covered the registry says so.
  private func KeepCrowd(step: TandemNpcQuiet, by: Uint32) -> Void {
    if step.crowd == 1 && !this.m_kept {
      this.m_kept = true;
      TandemDegraded.Chosen("own crowd kept", s"inside player \(by)'s region: tandem.ini own_crowd = keep");
    } else if step.crowd == 2 && this.m_kept {
      this.m_kept = false;
      TandemDegraded.Over("own crowd kept");
    }
  }

  private func UpdateQuiet() -> Void {
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    this.ReadOverlap();
    let covered = this.Covered();
    let here = player.GetWorldPosition();
    let unplaced = false;
    let by = TandemRegionRules.CoveredBy(here, TandemNpcRules.QuietRange(covered), unplaced);
    // A player that outranks us and has said nothing of where it is: we
    // wait three seconds, then take it to be with us (a host that sends no
    // state, as before regions; a mock host standing idle). Covered for a
    // second before the crowd goes: at a join the others' places are not all
    // known yet (a guest 1 km away was covered for 0.14 s, its street emptied
    // and filled again: regions-apart). The rule: npcs::QuietStep.
    let step = TandemNpcRules.QuietStep(unplaced, by != 0u, covered, this.m_unplacedSince, this.m_coveredSince, this.m_now);
    this.m_unplacedSince = step.unplacedSince;
    this.m_assumeTogether = step.assumeTogether;
    if step.wait {
      return;
    }
    this.m_coveredSince = step.coveredSince;
    if this.KeepsOwnCrowd() {
      this.KeepCrowd(step, by);
      return;
    }
    let crowd = GameInstance.GetCommunitySystem(this.m_game);
    if step.crowd == 1 {
      this.m_quiet = true;
      this.m_share = 0.0;
      this.m_densityAt = this.m_now;
      crowd.ChangeDensityModifier(0.0);
      // Density 0 leaves the traffic and the parked cars: their spawners too.
      TandemStreet.SpawnersOff(true);
      TandemNative.Log(s"npcs: guest, own crowd off (inside player \(by)'s region)");
    } else if step.crowd == 2 {
      this.m_quiet = false;
      this.m_share = 1.0;
      this.m_densityAt = this.m_now;
      crowd.ResetDensityModifier();
      TandemStreet.SpawnersOff(false);
      TandemNative.Log("npcs: own region, own crowd on");
    }
    if Equals(this.m_overlap, "area") {
      this.UpdateNullAreas(true);
    }
    if this.m_quiet {
      return;
    }
    if Equals(this.m_overlap, "density") {
      // Thinner as the two regions overlap more (tenths: no change on
      // every step of a walk).
      let share = TandemRegions.CrowdShare(here.X, here.Y, here.Z, false);
      let density = TandemNpcRules.DensityStep(share, this.m_share);
      if density != 0 {
        this.m_share = share;
        if density == 2 {
          crowd.ResetDensityModifier();
        } else {
          crowd.ChangeDensityModifier(share);
        }
        TandemNative.Log(s"npcs: own crowd at \(share) (a higher-ranked player's region overlaps ours)");
      }
    }
  }

  // Seated in a vehicle, an NPC of ours is shared together with it
  // (npcs::RideOf; traffic.md, "Occupants"): 0 as any other (on foot, its
  // vehicle shared, carrying our V, or the one its seat was sent in), 1 a
  // rider of a vehicle we hold back (Traffic.reds takes it out with its
  // riders), 2 waits for its vehicle to be shared, 3 leaves the shared
  // world (its vehicle still not shared kRideWait on). A quest NPC, a police
  // unit, one in a fight, down or taken over stays shared: its copies stand
  // (NpcAnims.reds NoteUnread: `workspot unread`). A guest's own crowd car
  // inside the host's region was held back while its driver, who walked to
  // it, was shared: the copy stood in the street (pair-crowd-crossings
  // 2026-12-05).
  private func RideOf(npc: ref<NPCPuppet>, known: ref<TandemNpcKnown>, carrier: ref<VehicleObject>) -> Int32 {
    let ride: wref<VehicleObject>;
    let mounted = VehicleComponent.GetVehicle(this.m_game, npc, ride) && IsDefined(ride);
    let body = mounted ? ride.GetEntityID() : EntityID.FromHash(0ul);
    let traffic = TandemTraffic.Of(this.m_game);
    let shared = this.SharedRide(body, known, carrier, traffic);
    let waited = this.RideWaited(known, mounted, shared);
    return TandemNpcRules.RideOf(mounted, shared, this.HeldRide(body, traffic), this.KeepsShared(npc, known), IsDefined(known), waited);
  }

  // The vehicle body it sits in is shared: a street car the others have, the
  // one carrying our V, or the one its seat was sent in (it stays seated in
  // it: ShareSeat).
  private func SharedRide(body: EntityID, known: ref<TandemNpcKnown>, carrier: ref<VehicleObject>, traffic: ref<TandemTraffic>) -> Bool {
    if IsDefined(known) && EntityID.IsDefined(known.seatVehicle) {
      return true;
    }
    if IsDefined(carrier) && carrier.GetEntityID() == body {
      return true;
    }
    return IsDefined(traffic) && EntityID.IsDefined(body) && traffic.IdOfBody(body) != 0u;
  }

  // The vehicle body it sits in is one we hold back (Traffic.reds).
  private func HeldRide(body: EntityID, traffic: ref<TandemTraffic>) -> Bool {
    return IsDefined(traffic) && EntityID.IsDefined(body) && traffic.HoldsBack(body);
  }

  // Shared whatever it rides: a quest NPC, a police unit, one in a fight,
  // down, or a proxy we took over.
  private func KeepsShared(npc: ref<NPCPuppet>, known: ref<TandemNpcKnown>) -> Bool {
    if TandemRegionRules.SharedInAnyRide(npc) || NPCPuppet.IsInCombat(npc) {
      return true;
    }
    return IsDefined(known) && (known.managed || known.down);
  }

  // How long one we share has sat in a vehicle not shared (0: it does not).
  private func RideWaited(known: ref<TandemNpcKnown>, mounted: Bool, shared: Bool) -> Float {
    if !IsDefined(known) {
      return 0.0;
    }
    if !mounted || shared {
      known.rideAt = 0.0;
      return 0.0;
    }
    if known.rideAt <= 0.0 {
      known.rideAt = this.m_now;
    }
    return this.m_now - known.rideAt;
  }

  // One we share leaves the shared world with its vehicle (RideOf 1 or 3):
  // said once here, gone for the others (not listed: Sweep).
  private func Withdrawn(npc: ref<NPCPuppet>, known: ref<TandemNpcKnown>, carrier: ref<VehicleObject>) -> Bool {
    if !IsDefined(known) {
      return false;
    }
    let ride = this.RideOf(npc, known, carrier);
    if ride != 1 && ride != 3 {
      return false;
    }
    known.rideAt = 0.0;
    TandemNative.Log(s"npcs: \(known.npc) \(TandemNames.Of(npc.GetRecordID())) sits in a vehicle \(ride == 1 ? "we hold back" : "not shared"): out of the shared world with it");
    return true;
  }

  // Seated in a vehicle of our world that we do not share (a traffic car
  // held back inside a cover, Traffic.reds): it follows its vehicle.
  private func RidesUnshared(npc: ref<ScriptedPuppet>) -> Bool {
    let ride: wref<VehicleObject>;
    if !VehicleComponent.GetVehicle(this.m_game, npc, ride) || !IsDefined(ride) {
      return false;
    }
    let traffic = TandemTraffic.Of(this.m_game);
    return !IsDefined(traffic) || traffic.IdOfBody(ride.GetEntityID()) == 0u;
  }

  // A crowd null area over each cover, as the plugin's plan says (it
  // follows each V in steps and renews an area before it runs out: an area
  // lasts 12 s by itself, should we stop). Not saved.
  private func UpdateNullAreas(on: Bool) -> Void {
    let steps = TandemRegions.NullSteps(this.m_now, on);
    if ArraySize(steps) == 0 {
      return;
    }
    let crowd = GameInstance.GetCommunitySystem(this.m_game);
    for step in steps {
      let i = ArrayFindFirst(this.m_nullPlayers, step.player);
      if i >= 0 {
        crowd.DisableCrowdNullArea(this.m_nullIds[i]);
        ArrayErase(this.m_nullPlayers, i);
        ArrayErase(this.m_nullIds, i);
      }
      if step.place {
        let box: Box;
        box.Min = Vector4(-60.0, -60.0, -40.0, 1.0);
        box.Max = Vector4(60.0, 60.0, 40.0, 1.0);
        let at: WorldTransform; // assigned on every path
        WorldTransform.SetIdentity(at);
        WorldTransform.SetPosition(at, Vector4(step.x, step.y, step.z, 1.0));
        let id = crowd.EnableDynamicCrowdNullArea(box, at, false, 12.0);
        ArrayPush(this.m_nullPlayers, step.player);
        ArrayPush(this.m_nullIds, id);
        if !this.m_nullLogged {
          this.m_nullLogged = true;
          TandemNative.Log(s"npcs: crowd null area \(id) over player \(step.player)'s region at (\(step.x), \(step.y), \(step.z))");
        }
      } else {
        this.m_nullLogged = false;
        TandemNative.Log(s"npcs: crowd null area over player \(step.player)'s region removed");
      }
    }
  }

  // (test) what our game holds back now.
  public func OverlapReport() -> String {
    let covers = TandemRegions.Covers();
    return s"overlap: \(this.m_overlap), \(ArraySize(covers)) cover(s), own crowd \(this.m_quiet ? "off" : s"at \(this.m_share)"), \(ArraySize(this.m_nullIds)) null area(s), \(this.m_hidden) NPC(s) hidden so far, \(this.m_riders) rider(s) left to their vehicle; \(TandemStreet.SpawnersReport())";
  }

  // An NPC of ours that we do not add to the shared world: brain off and out
  // of sight for good (a new spawn inside a higher-ranked player's region,
  // or the twin of an NPC that player runs).
  // Our own NPCs we hide (Vendors.reds: our vendor behind its owner's proxy).
  public func HiddenIds() -> array<EntityID> {
    return this.m_hiddenIds;
  }

  // ... but not in the frames it streams in: hidden on the tick it was first
  // seen, a fresh NPC took the game down a moment later (a riding guest,
  // three rides in three: 0xc0000005 at +0x253048, a component with no
  // owner yet told of the entity's visibility, twice right after these
  // lines; and at +0x2AE4A10; engine/npcs.md §13.154). It is held back a
  // second after our game first saw it, and not announced meanwhile.
  private func SuppressSoon(npc: ref<ScriptedPuppet>) -> Void {
    let id = npc.GetEntityID();
    let i = this.NoteFresh(id);
    let waited = this.m_now - this.m_freshAt[i];
    // Not before the player's eyes: it walks on (unannounced) until it is
    // out of sight, 20 s at most, then fades; one placed, held for its
    // stand-in, at once into it where it stands beside (one on top of the
    // other for 20 s at a corner our V travelled to: the block, sim.md,
    // 2026-12-24). npcs::AdmitNew announces the others our V sees.
    let seen = waited >= 1.0 && TandemSight.Seen(this.m_game, npc, 1.8, 0.5);
    if TandemNpcRules.HoldsNow(waited, seen, seen && this.StandsFor(npc as NPCPuppet) == 3) {
      ArrayErase(this.m_freshIds, i);
      ArrayErase(this.m_freshAt, i);
      this.Suppress(npc);
    } else if seen && waited < 1.2 {
      this.m_popWaited += 1;
    }
  }

  // When our game first looked at one it may hold back: where it is in the
  // lists.
  private func NoteFresh(id: EntityID) -> Int32 {
    let i = ArrayFindFirst(this.m_freshIds, id);
    if i >= 0 {
      return i;
    }
    if ArraySize(this.m_freshIds) >= 256 {
      ArrayErase(this.m_freshIds, 0);
      ArrayErase(this.m_freshAt, 0);
    }
    ArrayPush(this.m_freshIds, id);
    ArrayPush(this.m_freshAt, this.m_now);
    return ArraySize(this.m_freshIds) - 1;
  }

  // Who stands in here for this copy of ours (TandemStandIns.For).
  private func StandsFor(npc: ref<NPCPuppet>) -> Int32 {
    return this.m_stands.For(npc, TandemPlaced.IdOf(npc));
  }

  // Our own copies held back whom nobody stands in for any more (that game
  // went, handed it on, or its body never came) are ours again, and shared
  // from the next round: their brain and body back, as the session's end
  // gives them (ShowHeldBack). Not one lent to our V, one kept out for the
  // session's dead, nor a vendor that died in it, nor where another player's
  // world has nobody (npcs::TheirWorld). Every `step`th of them, from
  // `turn` on: a fifth a round, each twice a second.
  private func ReleaseHeld(turn: Int32, step: Int32) -> Void {
    let held = this.m_fadedIds;
    let i = turn;
    while i < ArraySize(held) {
      let id = held[i];
      i += step;
      let npc = GameInstance.FindEntityByID(this.m_game, id) as NPCPuppet;
      let entry = this.m_stands.EntryOf(id);
      if IsDefined(npc) && EntityID.IsDefined(entry) && !this.HeldForGood(npc, id) {
        let stands = this.m_stands.For(npc, entry);
        if TandemNpcRules.Released(stands, this.m_stands.Empty(npc, entry, stands), this.TheirWorldEmpty(npc, stands)) {
          ArrayRemove(this.m_fadedIds, id);
          ArrayRemove(this.m_hiddenIds, id);
          ArrayRemove(this.m_lendable, id);
          this.m_stands.Released(id);
          this.ShowOwn(npc);
          TandemNative.Log(s"npcs: our own \(EntityID.ToDebugString(id)) \(TandemNames.Of(npc.GetRecordID())) back: nobody stands in for it any more");
        }
      }
    }
  }

  // Nobody stands in for this one of ours (`stands` 0) where another player's
  // world decides who does (npcs::TheirWorld).
  private func TheirWorldEmpty(npc: ref<NPCPuppet>, stands: Int32) -> Bool {
    if stands != 0 {
      return false;
    }
    let unplaced = false;
    let at = npc.GetWorldPosition();
    let covered = TandemRegionRules.CoveredBy(at, TandemRegionRules.Share(), unplaced) != 0u;
    let near = covered && TandemRegionRules.CoveredBy(at, TandemNpcRules.TheirPeople(), unplaced) != 0u;
    return TandemNpcRules.TheirWorld(covered, near, covered && !near && TandemLedger.QuestNpc(npc));
  }

  private func HeldForGood(npc: ref<NPCPuppet>, id: EntityID) -> Bool {
    return npc.IsDead() || ArrayContains(this.m_lentIds, id) || this.m_stands.Given(id) || this.m_ledger.KeepsOut(npc, this) || TandemVendors.IsBuried(npc);
  }

  private func ShowOwn(body: ref<ScriptedPuppet>) -> Void {
    TandemProxies.Wake(body);
    let reactions = body.GetStimReactionComponent();
    if IsDefined(reactions) {
      reactions.Toggle(true);
    }
    TandemVisibility.Absent(this.m_game, body, false);
  }

  // Every round, each of ours waiting to be held back (SuppressSoon), listed
  // this round or not: one the lists dropped after its first look was never
  // looked at again, and stood unshared on our screen only, out of sight 8 s
  // (pair-crowd-same, 2026-12-23). Its verdict is asked again (AdmitOf): the
  // twin of a proxy and a vendor dead in the session are held back where no
  // region covers them too (always so on the host; forgotten as uncovered,
  // they were never hidden: two of one NPC on its screen), one in a fight or
  // in a vehicle is not. One to announce waits on while covered (seen now,
  // it is held back once out of sight unless announced before); uncovered,
  // it is a candidate again.
  private func HoldBackDue(hides: Bool, carrier: ref<VehicleObject>) -> Void {
    let fresh = this.m_freshIds;
    for id in fresh {
      let npc = GameInstance.FindEntityByID(this.m_game, id) as NPCPuppet;
      if IsDefined(npc) && !IsDefined(this.Find(id)) {
        // Asked once a round: the answer Admit had this round, if it asked
        // (both asked it of the same waiting NPCs: 64 askings, 7.8 + 3.4 ms
        // mean at an arrival, ab138 2026-12-24).
        let asked = ArrayFindFirst(this.m_roundAdmitIds, id);
        let admit = asked >= 0 ? this.m_roundAdmits[asked] : this.AdmitOf(npc, hides, carrier);
        if admit >= 2 && admit <= 4 {
          this.SuppressSoon(npc);
        } else if admit == 5 {
          this.ForgetUncovered(npc, id, hides);
        }
      }
    }
  }

  // (HoldBackDue) one no cover holds any more waits to be held back no more.
  private func ForgetUncovered(npc: ref<NPCPuppet>, id: EntityID, hides: Bool) -> Void {
    let unplaced = false;
    let by = hides ? TandemRegionRules.CoveredBy(npc.GetWorldPosition(), TandemRegionRules.Share(), unplaced) : 0u;
    let i = ArrayFindFirst(this.m_freshIds, id);
    if by == 0u && !unplaced && i >= 0 {
      ArrayErase(this.m_freshIds, i);
      ArrayErase(this.m_freshAt, i);
    }
  }

  private func Suppress(npc: ref<ScriptedPuppet>) -> Void {
    let id = npc.GetEntityID();
    // (Nor a proxy of ours on its way out, no longer in our lists: hidden for
    // good, its scene lets it go at once, and its deletion waited 2 s for a
    // leave nothing gives any more: `body deleted late`, pair-armed-leave,
    // 2026-12-24.)
    if ArrayContains(this.m_hiddenIds, id) || TandemWheels.BodyLeaving(id) {
      return;
    }
    // A vendor's shop stays its own V's (Vendors.reds): what it goes by is
    // read now, while it stands there.
    let vendors = TandemVendors.Of(this.m_game);
    if IsDefined(vendors) {
      vendors.Keep(npc);
    }
    // A side character a scene holds (its talk choice is on this body): our
    // V may talk to it later (LendNear), so it is faded, never hidden for good.
    // A vendor in the middle of its talk with our V too (NoteTalkVendor).
    let lendable = this.NoteLendable(npc) || this.NoteTalkVendor(npc);
    // One our V's own conversation holds near it now is lent at once, never
    // held back first: pacified and faded for the moment before LendNear
    // lent her, Misty's talk choice, up on our board as the scene began,
    // was gone 27 s on (pair-listen-vendor, 2026-12-06; research story.md
    // §13.240).
    if lendable && this.LendsNow(npc, true) {
      ArrayPush(this.m_hiddenIds, id);
      this.m_hidden += 1;
      this.LendOut(npc, false);
    } else {
      this.HoldBack(npc, lendable);
    }
  }

  // The ids of bodies held back, or just streamed in, that are gone from our
  // world: one that streams in again (a placed NPC keeps its id) is a new
  // body, weighed again, not left shown beside its owner's proxy; and the
  // lists do not grow for hours.
  private func ForgetGoneIds() -> Void {
    let i = ArraySize(this.m_hiddenIds) - 1;
    while i >= 0 {
      if !IsDefined(GameInstance.FindEntityByID(this.m_game, this.m_hiddenIds[i])) {
        ArrayErase(this.m_hiddenIds, i);
      }
      i -= 1;
    }
    this.m_stands.ForgetGone();
    let f = ArraySize(this.m_freshIds) - 1;
    while f >= 0 {
      if !IsDefined(GameInstance.FindEntityByID(this.m_game, this.m_freshIds[f])) {
        ArrayErase(this.m_freshIds, f);
        ArrayErase(this.m_freshAt, f);
      }
      f -= 1;
    }
    // A faded body gone (streamed out): its id may come back as another,
    // which the session's end would wake and fade in (ShowHeldBack).
    let d = ArraySize(this.m_fadedIds) - 1;
    while d >= 0 {
      let held = GameInstance.FindEntityByID(this.m_game, this.m_fadedIds[d]) as ScriptedPuppet;
      if !IsDefined(held) {
        ArrayRemove(this.m_heldActs, this.m_fadedIds[d]);
        ArrayErase(this.m_fadedIds, d);
      } else {
        this.CheckCalm(held, this.m_fadedIds[d]);
      }
      d -= 1;
    }
  }

  // One held back in the world fights on, or again, its brain off (its
  // behaviour runs on without the AI component, research npcs.md §13.154):
  // put at rest once more, said once a body.
  private func CheckCalm(held: ref<ScriptedPuppet>, id: EntityID) -> Void {
    if held.IsDead() || ArrayContains(this.m_lentIds, id) || TandemVisibility.PlaysNow(held) || !NPCPuppet.IsInCombat(held) {
      return;
    }
    // Its time ran for a scene, as it should: stopped again, no fallback.
    if TandemVisibility.BackToRest(held as NPCPuppet) {
      return;
    }
    let doing = TandemVisibility.Doing(held);
    let still = TandemVisibility.OnlyItsState(held as NPCPuppet);
    TandemProxies.Pacify(held);
    TandemProxies.OutOfFight(held);
    if still {
      TandemNative.LogDebug(s"npcs: our own \(EntityID.ToDebugString(id)) held back was in combat by its state alone (\(doing)): calm again");
    } else if !ArrayContains(this.m_heldActs, id) {
      ArrayPush(this.m_heldActs, id);
      TandemDegraded.Fallback("held back acts", s"our own \(TandemNames.Of(held.GetRecordID())) (\(EntityID.ToDebugString(id))) is in combat though held back (\(doing)): put at rest again");
    }
  }

  // One of ours another game's proxy stands in for, out of the way: its
  // brain and reactions off, faded or hidden for good.
  private func HoldBack(npc: ref<ScriptedPuppet>, lendable: Bool) -> Void {
    let id = npc.GetEntityID();
    TandemNative.LogDebug(s"npcs: holding back our own \(EntityID.ToDebugString(id)) \(TandemNames.Of(npc.GetRecordID()))");
    let seen = TandemSight.Seen(this.m_game, npc, 1.8, 0.5);
    if seen {
      this.m_popOut += 1;
    }
    TandemProxies.Pacify(npc);
    TandemProxies.OutOfFight(npc);
    // Nor does it react to anything: its reactions off, as vanilla turns a
    // dead NPC's (ReactionManagerComponent.OnHighLevelStateDataEvent). With
    // its brain off it still took a lure's stimulus and could take its
    // squad's one Investigate ticket (the member nearest the device) and
    // stand: on a guest, which holds back the street the host runs, its own
    // NPCs called by a lure turned to look and never went (research
    // §13.205).
    let reactions = npc.GetStimReactionComponent();
    if IsDefined(reactions) {
      reactions.Toggle(false);
    }
    if !this.m_noHide && seen {
      // In sight all the same (a twin that gives way, 20 s up).
      TandemVisibility.Absent(this.m_game, npc, true, lendable);
      this.m_faded += 1;
      ArrayPush(this.m_fadedIds, id);
    } else if !this.m_noHide {
      // HideIrreversibly on an NPC that holds a weapon took the game down a
      // moment later, three times in three (0xc0000005 at +0x253048: a
      // component with no owner told of the visibility change; gangers and
      // a quest's armed freaks, never the unarmed crowd: engine/npcs.md
      // §13.154). An armed one stays in the world, unseen and out of the way,
      // its weapon with it (TandemVisibility.Absent).
      let transactions = GameInstance.GetTransactionSystem(this.m_game);
      let right = transactions.GetItemInSlot(npc, t"AttachmentSlots.WeaponRight");
      let left = transactions.GetItemInSlot(npc, t"AttachmentSlots.WeaponLeft");
      // So is one placed in the world, which may be asked back (ReleaseHeld)
      // and which the ledger finds by its id: hidden for good, the scene
      // detaches it (vehicles.md §13.194), and the ledger took the next one
      // of a group too, 0.14 s later, then the last (niwaki-plaza,
      // 2026-12-24: three gone for one death, as the place was entered
      // again). One of an entry somebody died of is placed too.
      if IsDefined(right) || IsDefined(left) || this.m_fadeAll || lendable || EntityID.IsDefined(TandemPlaced.IdOf(npc)) {
        TandemVisibility.Absent(this.m_game, npc, true, lendable);
        this.m_faded += 1;
        ArrayPush(this.m_fadedIds, id);
      } else {
        // On the game thread's frame, a crowd passer-by by its own manager:
        // hidden from this tick (a job thread), the scene detached it beside
        // its own detach phase and the crowd's walk wrote through it once
        // freed (vehicles.md §13.194).
        TandemWheels.HideForGood(npc);
      }
    }
    ArrayPush(this.m_hiddenIds, id);
    this.m_hidden += 1;
  }

  // Proxies of a higher-ranked player's NPCs came where NPCs of ours stand:
  // a placed NPC (a vendor at its stall, a guard at its post) is in both
  // games. Ours gives way, the proxy stands in its place. Which of ours is
  // the same person (tandem/twins.hpp): the one of the static id its owner
  // named, else the nearest of the same record with a dynamic id, one of
  // ours to one proxy (two identical guards side by side are two pairs).
  // Decided for all the proxies of a batch together, a moment after they
  // came (their owner's word on what they are comes by another queue).
  private func MergeTwins(now: Float) -> Void {
    if ArraySize(this.m_twins) == 0 {
      return;
    }
    let due: array<ref<TandemTwinPending>>;
    let waiting: array<ref<TandemTwinPending>>;
    for pending in this.m_twins {
      if TandemNpcRules.TwinDue(pending.since, now) {
        ArrayPush(due, pending);
      } else {
        ArrayPush(waiting, pending);
      }
    }
    if ArraySize(due) == 0 {
      return;
    }
    this.m_twins = waiting;
    this.m_stands.Round(now); // who stands in for whom, asked anew
    let theirRecords: array<TweakDBID>;
    let theirPlaces: array<Vector4>;
    let theirEntities: array<EntityID>;
    for pending in due {
      ArrayPush(theirRecords, pending.record);
      ArrayPush(theirPlaces, pending.at);
      ArrayPush(theirEntities, TandemRegions.PlacedOf(pending.npc));
    }
    let candidates: array<ref<TandemNpcKnown>>;
    let bodies: array<ref<ScriptedPuppet>>;
    let ourRecords: array<TweakDBID>;
    let ourPlaces: array<Vector4>;
    let ourEntities: array<EntityID>;
    let ourBusy: array<Bool>;
    let none = EntityID.FromHash(0ul);
    for known in this.m_known {
      let own = this.GivesWayTo(known, due);
      if IsDefined(own) {
        ArrayPush(candidates, known);
        ArrayPush(bodies, own);
        ArrayPush(ourRecords, own.GetRecordID());
        ArrayPush(ourPlaces, own.GetWorldPosition());
        ArrayPush(ourEntities, this.EntryOf(known, own));
        ArrayPush(ourBusy, TandemRegionRules.Engaged(this.m_game, own));
      }
    }
    if ArraySize(candidates) == 0 {
      return;
    }
    let pairs = TandemRegions.MatchTwins(theirRecords, theirPlaces, theirEntities, ourRecords, ourPlaces, ourEntities, ourBusy);
    let i = 0;
    while i < ArraySize(pairs) && i < ArraySize(due) {
      let ours = pairs[i];
      if ours >= 0 && ours < ArraySize(candidates) {
        let known = candidates[ours];
        TandemNative.SendNpcGone(known.npc, 0, 0u, 0);
        this.m_anims.Forget(known.npc);
        this.GivesWay(known, bodies[ours]);
        this.ForgetKnown(known.npc);
        TandemNative.Log(s"regions: our npc \(known.npc) is the twin of player \(due[i].owner)'s \(due[i].npc) (\(EntityID.IsDefined(theirEntities[i]) ? "the same placed NPC" : "by record and place")): ours gives way");
      }
      i += 1;
    }
  }

  // One of ours may be a twin of those looked for (`due`), not one of them:
  // of our own world, or one we took over, placed (its member id says who it
  // is) while more stand in for its entry's people than there are.
  private func MayGiveWay(known: ref<TandemNpcKnown>, due: array<ref<TandemTwinPending>>) -> Bool {
    let stays = known.managed && !(EntityID.IsDefined(known.placed) && this.m_stands.OneTooMany(known.placed));
    return TandemNpcRules.TwinCandidate(known.dead, known.down, stays) && !this.IsDue(due, known.npc);
  }

  // Its body, when it may give way to one of those looked for.
  private func GivesWayTo(known: ref<TandemNpcKnown>, due: array<ref<TandemTwinPending>>) -> ref<ScriptedPuppet> {
    let own = this.MayGiveWay(known, due) ? GameInstance.FindEntityByID(this.m_game, known.id) as ScriptedPuppet : null;
    return IsDefined(own) && this.StoodInHere(known, own) ? own : null;
  }

  // A placed one of our own world gives way only to one that stands in for
  // it, all of its entry weighed (twins::StandsFor): the stand-in of one we
  // hold back took one of the two we run, which blinked on every screen.
  private func StoodInHere(known: ref<TandemNpcKnown>, own: ref<ScriptedPuppet>) -> Bool {
    let entry = TandemPlaced.IdOf(own);
    return known.managed || !EntityID.IsDefined(entry) || this.m_stands.For(own as NPCPuppet, entry) != 0;
  }

  private func EntryOf(known: ref<TandemNpcKnown>, body: ref<ScriptedPuppet>) -> EntityID {
    return known.managed ? this.m_stands.EntryFor(known.placed) : TandemPlaced.IdOf(body);
  }

  // One we have just taken over: our own copy of it, shared already (its game
  // went before one of the two gave way), does now.
  private func WatchTaken(known: ref<TandemNpcKnown>, body: ref<ScriptedPuppet>) -> Void {
    if known.managed && EntityID.IsDefined(known.placed) {
      this.WatchTwin(known.npc, this.m_you, known.record, body.GetWorldPosition());
    }
  }

  private func IsDue(due: array<ref<TandemTwinPending>>, npc: Uint32) -> Bool {
    for pending in due {
      if pending.npc == npc {
        return true;
      }
    }
    return false;
  }

  // Its body goes as its twin takes its place: one we spawned at once, one of
  // our own world, placed, once its twin's body is seen here (the next
  // rounds: AdmitOf, HoldTwin; it has been here a while), any other now.
  private func GivesWay(known: ref<TandemNpcKnown>, body: ref<ScriptedPuppet>) -> Void {
    if known.managed {
      this.DeleteTaken(known);
    } else if EntityID.IsDefined(TandemPlaced.IdOf(body)) {
      let i = this.NoteFresh(known.id);
      this.m_freshAt[i] = this.m_now - 1.0;
    } else {
      this.Suppress(body);
    }
  }

  // Its twin among our own NPCs, or among those we took over, is looked for
  // (MergeTwins) as another game's NPC comes to be shown here.
  private func WatchTwin(npc: Uint32, owner: Uint32, record: TweakDBID, at: Vector4) -> Void {
    let pending = new TandemTwinPending();
    pending.npc = npc;
    pending.owner = owner;
    pending.record = record;
    pending.at = at;
    pending.since = this.m_now;
    ArrayPush(this.m_twins, pending);
  }

  // A guest talks to an NPC another game runs (scene-replay.md §14): our
  // own copy of a side character, held back (a vendor's default dialogue
  // casts it, and its talk choice is on its body), is lent to our V near it
  // (npcs::Lend): shown with its brain on, the proxy that stands in for it
  // out of sight; given back (held back again, the proxy shown) once our V
  // is beyond 10 m and no scene holds our V. Twice a second.
  private func LendNear() -> Void {
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) || ArraySize(this.m_lendable) == 0 {
      return;
    }
    let scenes = GameInstance.GetSceneSystem(this.m_game).GetScriptInterface();
    let held = PlayerPuppet.GetSceneTier(player) >= 2;
    let kept: array<EntityID>;
    for id in this.m_lendable {
      let body = GameInstance.FindEntityByID(this.m_game, id) as ScriptedPuppet;
      let metres = IsDefined(body) && !body.IsDead() ? Vector4.Distance(body.GetWorldPosition(), player.GetWorldPosition()) : -1.0;
      let inScene = IsDefined(scenes) && scenes.IsEntityInScene(id);
      let lent = ArrayFindFirst(this.m_lentIds, id);
      let verdict = TandemNpcRules.Lend(lent >= 0, inScene, metres, held, this.OwnerTalks(lent >= 0 ? this.m_lentProxies[lent] : this.StandInNpc(body)));
      if ArrayContains(this.m_talkVendors, id) {
        verdict = this.TalkVendorVerdict(verdict, lent, held);
      }
      if verdict == 1 {
        this.LendOut(body, true);
      } else if verdict == 2 {
        this.TakeBack(id, body);
      }
      if IsDefined(body) {
        ArrayPush(kept, id);
      }
    }
    this.m_lendable = kept;
    this.HideLentProxies();
  }

  // A proxy made anew (Rebody, sent again), or come only after ours was lent
  // to our V, stands beside ours, seen: out of the way as the first was.
  private func HideLentProxies() -> Void {
    let i = 0;
    while i < ArraySize(this.m_lentIds) {
      let own = GameInstance.FindEntityByID(this.m_game, this.m_lentIds[i]) as ScriptedPuppet;
      let proxy = this.m_lentProxies[i] != 0u ? this.FindProxy(this.m_lentProxies[i]) : IsDefined(own) ? this.StandIn(own) : null;
      let body = IsDefined(proxy) ? this.ProxyBody(proxy.id) as GameObject : null;
      if IsDefined(own) && IsDefined(body) && !TandemVisibility.IsAway(body) {
        this.m_lentProxies[i] = proxy.npc;
        TandemVisibility.Absent(this.m_game, body, true, false, true);
      }
      i += 1;
    }
  }

  // One we hold back now: lendable (npcs::Lendable), kept for LendNear.
  private func NoteLendable(npc: ref<ScriptedPuppet>) -> Bool {
    let id = npc.GetEntityID();
    let scenes = GameInstance.GetSceneSystem(this.m_game).GetScriptInterface();
    let vendorIds = TandemVendors.IdsOf(npc);
    let lendable = TandemNpcRules.Lendable(IsDefined(scenes) && scenes.IsEntityInScene(id), npc.IsCrowd(), ArraySize(vendorIds) > 0);
    if lendable && !ArrayContains(this.m_lendable, id) {
      ArrayPush(this.m_lendable, id);
    }
    return lendable;
  }

  // Our own vendor, held back while our V is in a talk with it (we join
  // beside Viktor, or its owner walks in on our talk): lent as a side
  // character is, for that talk alone. Its choices, its shop's with them, are
  // on this body: held back at once, none came up, our V stayed in the scene
  // and no trade prompt shows beside a scene (Vendors.reds Prompt), so its
  // shop was out of reach until our V walked off (vendor-guest, 2026-12-25).
  // Its owner's V may be in a talk with it too (we join a host at Viktor's from
  // our own talk with him): noted all the same, lent once that talk is over
  // (LendNear) if ours still holds our V.
  private func NoteTalkVendor(npc: ref<ScriptedPuppet>) -> Bool {
    let id = npc.GetEntityID();
    let held = PlayerPuppet.GetSceneTier(GetPlayer(this.m_game)) >= 2;
    let vendorIds = TandemVendors.IdsOf(npc);
    if npc.IsCrowd() || ArraySize(vendorIds) == 0 || !held || !this.LendsNow(npc, false) {
      return false;
    }
    ArrayPush(this.m_lendable, id);
    ArrayPush(this.m_talkVendors, id);
    return true;
  }

  // (LendNear) such a vendor: lent only while a scene holds our V, back as it
  // ends or once its owner's is dead; its proxy trades with our V from then.
  private func TalkVendorVerdict(verdict: Int32, lent: Int32, held: Bool) -> Int32 {
    if lent < 0 {
      return held ? verdict : 0;
    }
    let proxy = this.FindProxy(this.m_lentProxies[lent]);
    return !held || (IsDefined(proxy) && proxy.dead) ? 2 : verdict;
  }

  // One our scene holds near our V: lent (LendNear), or lent at once
  // without being held back first (Suppress: `held` false, its brain, its
  // reactions and its body as they were).
  private func LendOut(body: ref<ScriptedPuppet>, held: Bool) -> Void {
    let proxy = this.StandIn(body);
    let npc = IsDefined(proxy) ? proxy.npc : 0u;
    let shown: ref<GameObject> = null;
    if IsDefined(proxy) {
      shown = this.ProxyBody(proxy.id) as GameObject;
    }
    // Ours where the proxy stands, should ours have stopped short of its
    // spot while held back; the proxy is its owner's NPC at it. One in a
    // workspot is at its spot already (Misty meditating 3.9 m from her
    // counter on both games: research story.md §13.240). The proxy is out of
    // the way while ours stands in it.
    let moved = -1.0;
    if held {
      TandemVisibility.Absent(this.m_game, body, false);
    }
    if IsDefined(shown) {
      if held && !GameInstance.GetWorkspotSystem(this.m_game).IsActorInWorkspot(body) {
        moved = Vector4.Distance(shown.GetWorldPosition(), body.GetWorldPosition());
        GameInstance.GetTeleportationFacility(this.m_game).Teleport(body, shown.GetWorldPosition(), TandemYawAngles(shown.GetWorldYaw()));
      }
      TandemVisibility.Absent(this.m_game, shown, true, false, true);
    }
    if held {
      TandemProxies.Wake(body);
      let reactions = body.GetStimReactionComponent();
      if IsDefined(reactions) {
        reactions.Toggle(true);
      }
    }
    ArrayPush(this.m_lentIds, body.GetEntityID());
    ArrayPush(this.m_lentProxies, npc);
    TandemNative.Log(s"npcs: our own \(EntityID.ToDebugString(body.GetEntityID())) \(TandemNames.Of(body.GetRecordID())) lent to our V near it (\(held ? "held back before" : "never held back"); proxy \(npc) out of sight; ours moved \(moved) m to its place, -1: not moved): we talk to it as its owner does");
  }

  // One our V's own scene holds within reach now (npcs::Lend, as LendNear
  // would answer at its next pass).
  private func LendsNow(body: ref<ScriptedPuppet>, owners: Bool) -> Bool {
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return false;
    }
    let scenes = GameInstance.GetSceneSystem(this.m_game).GetScriptInterface();
    let inScene = IsDefined(scenes) && scenes.IsEntityInScene(body.GetEntityID());
    let metres = Vector4.Distance(body.GetWorldPosition(), player.GetWorldPosition());
    return TandemNpcRules.Lend(false, inScene, metres, PlayerPuppet.GetSceneTier(player) >= 2, owners && this.OwnerTalks(this.StandInNpc(body))) == 1;
  }

  // A partner's copy stands in for one of ours, where ours is.
  public static func StoodInFor(game: GameInstance, body: ref<ScriptedPuppet>) -> Bool {
    let system = GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemSystem") as TandemSystem;
    let npcs = IsDefined(system) ? system.Npcs() : null;
    return IsDefined(npcs) && npcs.StandInNpc(body) != 0u;
  }

  // A character with a name of its own is already seen near ours, alive, as a
  // partner's game has it: that one is it, wherever it walked (Viktor at V's
  // chair, ours still at his desk 5 m away: two of him, 2026-12-31). Gangers
  // and police share their names.
  public static func ShownElsewhere(game: GameInstance, body: ref<ScriptedPuppet>) -> Bool {
    let system = TandemSystem.Of(game);
    let npcs = IsDefined(system) ? system.Npcs() : null;
    if !IsDefined(npcs) || body.IsCharacterGanger() || body.IsCharacterPolice() {
      return false;
    }
    return npcs.SameNamedNear(body, 40.0);
  }

  private func SameNamedNear(body: ref<ScriptedPuppet>, reach: Float) -> Bool {
    let named = TweakDBInterface.GetCharacterRecord(body.GetRecordID());
    if !IsDefined(named) || !IsNameValid(named.DisplayName()) {
      return false;
    }
    let at = body.GetWorldPosition();
    for proxy in this.m_proxies {
      let shown = proxy.native || proxy.dead ? null : this.ProxyBody(proxy.id) as GameObject;
      if IsDefined(shown) && Vector4.Distance(shown.GetWorldPosition(), at) < reach {
        let other = TweakDBInterface.GetCharacterRecord(proxy.record);
        if IsDefined(other) && Equals(other.DisplayName(), named.DisplayName()) {
          return true;
        }
      }
    }
    return false;
  }

  // The NPC of the proxy that stands in for one of ours (0: none).
  private func StandInNpc(body: ref<ScriptedPuppet>) -> Uint32 {
    let proxy = IsDefined(body) ? this.StandIn(body) : null;
    return IsDefined(proxy) ? proxy.npc : 0u;
  }

  // Its owner's V is in a conversation with that NPC: it acts in a
  // conversation we listen in on (Listen.reds).
  private func OwnerTalks(npc: Uint32) -> Bool {
    if npc == 0u {
      return false;
    }
    let story = TandemStorySystem.Get(this.m_game);
    let listen = IsDefined(story) ? story.ListenIn() : null;
    return IsDefined(listen) && listen.Acts(npc);
  }

  private func TakeBack(id: EntityID, body: ref<ScriptedPuppet>) -> Void {
    let i = ArrayFindFirst(this.m_lentIds, id);
    if i < 0 {
      return;
    }
    let npc = this.m_lentProxies[i];
    ArrayErase(this.m_lentIds, i);
    ArrayErase(this.m_lentProxies, i);
    if IsDefined(body) {
      TandemProxies.Pacify(body);
      TandemProxies.OutOfFight(body);
      let reactions = body.GetStimReactionComponent();
      if IsDefined(reactions) {
        reactions.Toggle(false);
      }
      TandemVisibility.Absent(this.m_game, body, true, true);
      // (One lent at once was never held back before: ShowHeldBack.)
      if !ArrayContains(this.m_fadedIds, id) {
        ArrayPush(this.m_fadedIds, id);
      }
    }
    let proxy = this.FindProxy(npc);
    if IsDefined(proxy) {
      let shown = this.ProxyBody(proxy.id) as GameObject;
      if IsDefined(shown) {
        TandemVisibility.Absent(this.m_game, shown, false);
      }
    }
    TandemNative.Log(s"npcs: our own \(EntityID.ToDebugString(id)) given back: held back again (proxy \(npc) shown)");
  }

  // The proxy that stands in for one of ours: the same record within 3 m.
  private func StandIn(body: ref<ScriptedPuppet>) -> ref<TandemNpcProxy> {
    let best: ref<TandemNpcProxy> = null;
    let bestMetres = 3.0;
    let record = body.GetRecordID();
    let at = body.GetWorldPosition();
    for proxy in this.m_proxies {
      let shown = this.ProxyBody(proxy.id) as GameObject;
      if !proxy.native && !proxy.dead && proxy.record == record && IsDefined(shown) {
        let metres = Vector4.Distance(shown.GetWorldPosition(), at);
        if metres < bestMetres {
          best = proxy;
          bestMetres = metres;
        }
      }
    }
    return best;
  }

  // Someone stands in here for this one of our own (its proxy may still be on
  // its way): that person, dead or alive (Ledger.reds Buries).
  public func StoodIn(npc: ref<NPCPuppet>) -> Bool {
    return this.StandsFor(npc) != 0;
  }

  // A proxy here stands, alive, for the placed NPC of that entity: its
  // owner's world runs it (a death of its copy elsewhere is on its way, or
  // not yet applied by its game), so the ledger lays no body of it beside it.
  public func ShowsAlive(entity: EntityID) -> Bool {
    if !EntityID.IsDefined(entity) {
      return false;
    }
    for proxy in this.m_proxies {
      if !proxy.dead && !proxy.down && TandemRegions.PlacedOf(proxy.npc) == entity {
        return true;
      }
    }
    return false;
  }

  // One we run, alive, is that placed NPC (a quest NPC of ours the ledger
  // spared, Ledger.reds Buries): the ledger lays no body of it beside it.
  public func RunsAlive(entity: EntityID) -> Bool {
    if !EntityID.IsDefined(entity) {
      return false;
    }
    for known in this.m_known {
      if known.placed == entity && !known.dead && !known.down {
        return true;
      }
    }
    return false;
  }

  // How many of a placed entry's people lie here, dead or knocked out: ours,
  // one we took over, or a proxy (Ledger.reds Buries).
  public func LyingOf(entry: EntityID) -> Int32 {
    let lying = 0;
    for known in this.m_known {
      if (known.dead || known.down) && TandemRegions.OfEntry(known.placed, entry) && IsDefined(GameInstance.FindEntityByID(this.m_game, known.id)) {
        lying += 1;
      }
    }
    for proxy in this.m_proxies {
      if (proxy.dead || proxy.down) && !proxy.native && TandemRegions.OfEntry(TandemRegions.PlacedOf(proxy.npc), entry) && IsDefined(this.ProxyBody(proxy.id)) {
        lying += 1;
      }
    }
    return lying;
  }

  // Ours to run, shared (Known).
  public func Runs(id: EntityID) -> Bool {
    return IsDefined(this.Find(id));
  }

  public func HoldsBack(id: EntityID) -> Bool {
    return ArrayContains(this.m_hiddenIds, id);
  }

  // Our own copy of a vendor the session says died elsewhere (Vendors.reds):
  // out of the shared world if we announced it, then out of sight for good.
  // False when there is no living copy of ours to hide.
  public func Bury(id: EntityID) -> Bool {
    let own = GameInstance.FindEntityByID(this.m_game, id) as ScriptedPuppet;
    if !IsDefined(own) || own.IsDead() || this.IsProxyEntity(id) {
      return false;
    }
    // Not out of a fight: once it is over (the ledger asks each round, a
    // vendor's word again while it stands: Vendors.reds).
    if NPCPuppet.IsInCombat(own) {
      return false;
    }
    let known = this.Find(id);
    if IsDefined(known) {
      if known.dead || known.down {
        return false; // the one that died is ours
      }
      TandemNative.SendNpcGone(known.npc, 0, 0u, 0);
      this.m_anims.Forget(known.npc);
      this.ForgetKnown(known.npc);
    }
    // A body that streamed in again is a new one: hidden again.
    ArrayRemove(this.m_hiddenIds, id);
    this.Suppress(own);
    return true;
  }

  private func ForgetKnown(npc: Uint32) -> Void {
    let kept: array<ref<TandemNpcKnown>>;
    for known in this.m_known {
      if known.npc != npc {
        ArrayPush(kept, known);
      }
    }
    this.m_known = kept;
    this.NearForget(npc);
  }

  // One no longer ours (handed over, gone) leaves the near list now, and
  // the one the round in progress fills: the near list is the last whole
  // round's, said between rounds, never of an NPC we no longer run.
  private func NearForget(npc: Uint32) -> Void {
    let i = ArraySize(this.m_nearIds) - 1;
    while i >= 0 {
      if this.m_nearIds[i] == npc {
        ArrayErase(this.m_nearIds, i);
        ArrayErase(this.m_nearBodies, i);
        ArrayErase(this.m_nearDetected, i);
        ArrayErase(this.m_nearRecords, i);
      }
      i -= 1;
    }
    i = ArraySize(this.m_nextNearIds) - 1;
    while i >= 0 {
      if this.m_nextNearIds[i] == npc {
        ArrayErase(this.m_nextNearIds, i);
        ArrayErase(this.m_nextNearBodies, i);
        ArrayErase(this.m_nextNearDetected, i);
        ArrayErase(this.m_nextNearRecords, i);
      }
      i -= 1;
    }
  }

  // ---- the owner's side ----

  // Between two whole lists: where the NPCs near a V are now (the list Share
  // made). Only reads them, and one native call.
  private func ShareNear() -> Void {
    let ids: array<Uint32>;
    let positions: array<Vector4>;
    let orientations: array<Quaternion>;
    let detected: array<Int32>;
    let n = ArraySize(this.m_nearIds);
    let i = 0;
    while i < n {
      let npc = this.m_nearBodies[i];
      // Not one whose id another NPC wears since (npcs::Reborn): the round's
      // first frame drops it.
      if IsDefined(npc) && npc.IsAttached() && !npc.IsDead() && Equals(npc.GetRecordID(), this.m_nearRecords[i]) {
        ArrayPush(ids, this.m_nearIds[i]);
        ArrayPush(positions, npc.GetWorldPosition());
        ArrayPush(orientations, npc.GetWorldOrientation());
        ArrayPush(detected, this.m_nearDetected[i]);
      }
      i += 1;
    }
    if ArraySize(ids) > 0 {
      TandemNative.SendNearNpcStates(ids, positions, orientations, detected);
    }
  }

  // Near one of these places (the Vs).
  private static func NearAny(at: Vector4, vs: array<Vector4>) -> Bool {
    for v in vs {
      if Vector4.Distance(at, v) <= TandemNpcs.NearRange() {
        return true;
      }
    }
    return false;
  }

  // A whole round in one call (the recorder's share, outside a session;
  // the tests).
  private func Share() -> Void {
    if this.m_roundOn {
      this.RoundDrop();
    }
    if this.RoundBegin() {
      this.RoundStep(true);
      this.RoundEnd();
    }
  }

  // The round's first frame: who is around (Around) and who is shared
  // (Budget), kept for its next frames. False: no player, no round.
  private func RoundBegin() -> Bool {
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return false;
    }
    TandemNative.PerfNote(7, ArraySize(this.m_known));
    this.SharePart(35);
    this.DropReborn();
    this.SharePart(27);
    for known in this.m_known {
      known.seen = false;
      known.listing = false;
    }
    this.m_roundFresh = 0;
    this.m_roundUrgent = 0;
    ArrayClear(this.m_roundListed);
    ArrayClear(this.m_roundBodies);
    ArrayClear(this.m_roundAdmitIds);
    ArrayClear(this.m_roundAdmits);
    ArrayClear(this.m_nextNearBodies);
    ArrayClear(this.m_nextNearIds);
    ArrayClear(this.m_nextNearDetected);
    ArrayClear(this.m_nextNearRecords);
    ArrayClear(this.m_awareNpcs);
    ArrayClear(this.m_awarePlayers);
    ArrayClear(this.m_awareLevels);
    let watched = this.Watched(player);
    // On the NCART none are listed: the ones known go (NpcGone, out of range).
    this.m_roundRiding = this.OnMetro();
    this.SharePart(36);
    this.m_stands.Round(this.m_now);
    let around = this.Around(player, this.OtherVs(watched));
    ArrayClear(this.m_roundAround);
    for npc in around {
      ArrayPush(this.m_roundAround, npc);
    }
    this.SharePart(27);
    TandemNative.PerfNote(2, ArraySize(this.m_roundAround));
    let here = player.GetWorldPosition();
    // Inside another world (cyberspace, a braindance) the NPCs are that
    // world's: none is hidden, as before.
    this.m_roundHides = !this.m_roundRiding && !TandemElsewhere.Inside(this.m_game);
    this.m_roundWithdrawn = 0;
    this.m_roundRiders = 0;
    this.m_roundAdmitted = 0;
    this.m_roundTried = 0;
    // The session's dead near us, if any (Ledger.reds).
    this.m_roundLedger = TandemNpcRules.LedgerOn(this.m_roundHides, this.m_you, this.m_ledger.On(), TandemRegions.DeathsNear(here.X, here.Y, here.Z, 2000.0));
    // No more than a receiver's puppet slots hold, the nearest first.
    this.SharePart(37);
    this.m_roundVerdicts = this.Budget(around, here, this.m_roundRiding, watched);
    this.SharePart(27);
    this.m_roundKnowns = this.m_budgetKnown;
    this.m_roundNext = 0;
    this.m_roundAt = this.m_now;
    this.m_roundOn = true;
    return true;
  }

  // The round's NPCs, from where the last frame left off: as many as this
  // frame's budget takes, every one by kRoundPassS (npcs::RoundTakes; all
  // at once: `all`). True once all are done. One whose body went since the
  // first frame (deleted, detached, another NPC's now), or that is no
  // longer ours (handed over, forgotten), is left out: not seen, as if not
  // around (Sweep decides); one that became ours meanwhile (a hand-over)
  // is never admitted again, nor one held back since.
  // script logic: the round's walk, each NPC's checks on what the game
  // says; the rules are core's (RoundTakes, Listed, the verdicts).
  private func RoundStep(all: Bool) -> Bool {
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      this.m_roundNext = ArraySize(this.m_roundAround);
      return true;
    }
    let pools = GameInstance.GetStatPoolsSystem(this.m_game);
    let watched = this.Watched(player);
    let vs: array<Vector4>;
    for v in watched {
      if IsDefined(v) {
        ArrayPush(vs, v.GetWorldPosition());
      }
    }
    let carrier = this.Carrier(player);
    let total = ArraySize(this.m_roundAround);
    let start = TandemNative.PerfTickUs();
    while this.m_roundNext < total && (all || TandemNpcRules.RoundTakes(this.m_roundNext, total, this.m_now - this.m_roundAt, TandemNative.PerfTickUs() - start)) {
      let i = this.m_roundNext;
      this.m_roundNext += 1;
      this.RoundOne(this.m_roundAround[i], this.m_roundKnowns[i], this.m_roundVerdicts[i], player, watched, vs, pools, carrier);
    }
    return this.m_roundNext >= total;
  }

  // One NPC of the round (RoundStep), as its first frame found it: `known`
  // what we knew of it then, `verdict` the budget's (Budget).
  // script logic: one NPC's checks on what the game says now, against the
  // first frame's; the rules are core's (Listed, the verdicts).
  private func RoundOne(npc: ref<NPCPuppet>, known: ref<TandemNpcKnown>, verdict: Int32, player: ref<PlayerPuppet>, watched: array<ref<GameObject>>, vs: array<Vector4>, pools: ref<StatPoolsSystem>, carrier: ref<VehicleObject>) -> Void {
    if !IsDefined(npc) || !npc.IsAttached() {
      return;
    }
    let id = npc.GetEntityID();
    if IsDefined(known) && (!ArrayContains(this.m_known, known) || NotEquals(npc.GetRecordID(), known.record)) {
      return;
    }
    known = this.Buried(npc, id, known, this.m_roundLedger);
    // New to us: ours to add to the shared world when it is in our region
    // (the radius), is not a remote player's puppet, a proxy or one we
    // hold back, no higher-ranked linked player's region covers it
    // (npcs::Candidate, AdmitNew), and the budget has room (Budget: 1).
    let ours = IsDefined(known);
    if verdict == 1 && !IsDefined(known) {
      if IsDefined(this.Find(id)) || ArrayContains(this.m_hiddenIds, id) {
        return;
      }
      this.SharePart(32);
      this.m_roundTried += 1;
      known = this.Admit(npc, id, this.m_roundHides, carrier);
      this.SharePart(27);
      ours = IsDefined(known);
    } else if this.Withdrawn(npc, known, carrier) {
      // Not listed: gone from the shared world (Sweep), a candidate again.
      ours = false;
      this.m_roundWithdrawn += 1;
    } else if verdict == 3 {
      // Past the budget, the farthest: gone from the shared world (Sweep),
      // a candidate again.
      ours = false;
    }
    // One we run stays ours past what one round carries (npcs::kMaxListed): it is
    // left out of this round's states, not dropped. The dead are handled
    // below (npcs::Listed).
    let listed = TandemNpcRules.Listed(ours, ArraySize(this.m_roundListed), this.m_roundRiding, npc.IsDead());
    if (listed & 1) != 0 {
      known.seen = true;
    }
    if (listed & 2) != 0 {
      known.listing = true;
      this.SharePart(38);
      this.ShareListed(npc, known, player, watched, vs, pools, carrier);
      this.SharePart(27);
    }
    this.m_focus.Note(npc, ours, this.m_you);
  }

  // The round's end: held back, the budget said, Sweep, and its states,
  // every listed NPC's place read now (one whole list, one time: a list
  // half of another frame would teach the receivers a wrong pace).
  private func RoundEnd() -> Void {
    this.m_roundOn = false;
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    let carrier = this.Carrier(player);
    TandemNative.PerfNote(0, this.m_roundAdmitted);
    TandemNative.PerfNote(3, this.m_roundTried);
    this.m_focus.Round();
    this.SharePart(39);
    // (Not in the round's first frame, its dearest: one shown again is a
    // candidate a round later.)
    this.m_releaseTurn = (this.m_releaseTurn + 1) % 5;
    this.ReleaseHeld(this.m_releaseTurn, 5);
    this.HoldBackDue(this.m_roundHides, carrier);
    this.SharePart(27);
    this.SayBudget(this.m_roundVerdicts);
    // Not listed: dead (a corpse stays known, reported dead once, until it
    // goes), or gone.
    this.SharePart(40);
    let around: array<ref<NPCPuppet>>;
    for npc in this.m_roundAround {
      if IsDefined(npc) {
        ArrayPush(around, npc);
      }
    }
    this.Sweep(player, around);
    this.SharePart(41);
    this.m_riders = this.m_roundWithdrawn + this.m_roundRiders;
    for known in this.m_known {
      known.listed = known.listing;
    }
    ArrayClear(this.m_shareIds);
    ArrayClear(this.m_sharePositions);
    ArrayClear(this.m_shareOrientations);
    ArrayClear(this.m_shareDetected);
    let n = ArraySize(this.m_roundListed);
    let i = 0;
    while i < n {
      let known = this.m_roundListed[i];
      let body = this.m_roundBodies[i];
      // Still ours, its body still that NPC, alive: one that died, went or
      // was handed over since its frame is not said alive.
      if known.listed && !known.dead && IsDefined(body) && body.IsAttached() && !body.IsDead() && Equals(body.GetRecordID(), known.record) && ArrayContains(this.m_known, known) {
        ArrayPush(this.m_shareIds, known.npc);
        ArrayPush(this.m_sharePositions, body.GetWorldPosition());
        ArrayPush(this.m_shareOrientations, body.GetWorldOrientation());
        ArrayPush(this.m_shareDetected, known.detects);
      }
      i += 1;
    }
    this.m_nearBodies = this.m_nextNearBodies;
    this.m_nearIds = this.m_nextNearIds;
    this.m_nearDetected = this.m_nextNearDetected;
    this.m_nearRecords = this.m_nextNearRecords;
    TandemNative.PerfNote(6, ArraySize(this.m_shareIds));
    TandemNative.PerfNote(9, this.m_roundUrgent);
    TandemNative.SendNpcStates(this.m_shareIds, this.m_sharePositions, this.m_shareOrientations, this.m_shareDetected);
    this.m_rounds += 1;
    if this.m_rounds % 2 == 0 {
      TandemNative.SendNpcAwareness(this.m_awareNpcs, this.m_awarePlayers, this.m_awareLevels);
    }
    ArrayClear(this.m_roundAround);
    ArrayClear(this.m_roundKnowns);
    ArrayClear(this.m_roundBodies);
    this.m_roundNext = 0;
  }

  // A round that cannot go on (a load, the session's end): nothing of it
  // said; the next begins afresh.
  private func RoundDrop() -> Void {
    this.m_roundOn = false;
    this.m_roundNext = 0;
    ArrayClear(this.m_roundAround);
    ArrayClear(this.m_roundKnowns);
    ArrayClear(this.m_roundVerdicts);
    ArrayClear(this.m_roundListed);
    ArrayClear(this.m_roundBodies);
    ArrayClear(this.m_roundAdmitIds);
    ArrayClear(this.m_roundAdmits);
    ArrayClear(this.m_nextNearBodies);
    ArrayClear(this.m_nextNearIds);
    ArrayClear(this.m_nextNearDetected);
    ArrayClear(this.m_nextNearRecords);
  }

  // One we run whose entity is another NPC now (npcs::Reborn): the engine
  // gave its id to another body (pair-crowd-crossings, 2026-12-06: after the
  // partner's teleport back from 510 m off, two crowd NPCs there wore the
  // ids of two it had announced at the far end, in other records and looks;
  // the host's copies of them, asked at the far end, never came, and its
  // checks spawned them as a fallback). Gone from the shared world as Sweep
  // lets one go; the body is a candidate again this round (held back when a
  // higher-ranked player's region covers it).
  private func DropReborn() -> Void {
    let kept: array<ref<TandemNpcKnown>>;
    for known in this.m_known {
      let body = GameInstance.FindEntityByID(this.m_game, known.id) as NPCPuppet;
      if IsDefined(body) && !known.dead {
        let at = body.GetWorldPosition();
        let record = body.GetRecordID();
        let jumped = known.atSet ? Vector4.Distance(at, known.at) : -1.0;
        let pinned = TandemRegionRules.Pinned(body);
        let fixed = EntityID.IsDefined(known.placed) || known.managed || pinned;
        if TandemNpcRules.Reborn(record == known.record, jumped, fixed) {
          TandemNative.Log(s"npcs: our npc \(known.npc)'s entity is another NPC now (\(TandemNames.Of(known.record)) then \(TandemNames.Of(record)), \(FloatToStringPrec(jumped, 1)) m from its last place): gone, a candidate again");
          this.Gone(known);
        } else {
          known.at = at;
          known.atSet = true;
          this.RePin(known, pinned);
          ArrayPush(kept, known);
        }
      } else {
        ArrayPush(kept, known);
      }
    }
    this.m_known = kept;
  }

  // A quest's NPC we run is pinned to us (ours for good: regions.md §14)
  // also when its quest marked it after we announced it (IsQuest comes
  // late), and again every 5 s: a pin that reached the endpoint before its
  // spawn (the two queues of one round) was dropped there, and the NPC
  // could be handed over in the middle of its quest. Said again, it is
  // nothing (the endpoint keeps one pin per NPC).
  private func RePin(known: ref<TandemNpcKnown>, pinned: Bool) -> Void {
    if pinned && (known.pinAt <= 0.0 || this.m_now - known.pinAt >= 5.0) {
      known.pinAt = this.m_now;
      TandemRegions.Pin(known.npc);
    }
  }

  // Which of the NPCs a round looks at are shared (npcs::Shares): every
  // proxy of ours must have a puppet slot on the others' games
  // (npcs::kMaxShared); the kept ones (KeepsShared) first, then the
  // nearest to any V (`watched`: what is near the partner's V counts as
  // what is near ours). Per NPC (npcs::Budgeted): 0 as it is, 1 a candidate
  // (npcs::Candidate) looked at, 2 one waiting, 3 one we share cut; and in
  // m_budgetKnown, what we know of it (null: none).
  private func Budget(around: array<ref<NPCPuppet>>, here: Vector4, riding: Bool, watched: array<ref<GameObject>>) -> array<Int32> {
    ArrayClear(this.m_budgetKnown);
    let distances: array<Float>;
    let others: array<Float>;
    let kinds: array<Int32>;
    let vs = this.OtherVs(watched);
    // Around's lookup, in its order (looked up again if another list came).
    if ArraySize(this.m_lookKnown) != ArraySize(around) {
      this.LookUp(around);
    }
    let i = 0;
    for npc in around {
      let id = npc.GetEntityID();
      let known = this.m_lookKnown[i];
      let at = npc.GetWorldPosition();
      let distance = Vector4.Distance(at, here);
      ArrayPush(others, TandemNpcs.NearestV(at, vs));
      let candidate = !IsDefined(known) && TandemNpcRules.Candidate(0, riding, npc.IsDead(), this.m_lookPuppet[i], this.m_lookProxy[i], TandemLedger.IsBody(id), this.m_lookHidden[i], distance);
      i += 1;
      let dead = IsDefined(known) && (known.dead || known.down || npc.IsDead());
      let keeps = (candidate || IsDefined(known)) && this.KeepsShared(npc, known);
      ArrayPush(this.m_budgetKnown, known);
      ArrayPush(distances, distance);
      ArrayPush(kinds, TandemNpcRules.ShareKind(candidate, IsDefined(known), dead, keeps));
    }
    return TandemNpcRules.Shares(distances, kinds, TandemNpcRules.MaxShared(), others);
  }

  // Where the other Vs are (`watched`: by player, ours left out).
  private func OtherVs(watched: array<ref<GameObject>>) -> array<Vector4> {
    let vs: array<Vector4>;
    let p = 1u;
    for v in watched {
      if p != this.m_you && IsDefined(v) {
        ArrayPush(vs, v.GetWorldPosition());
      }
      p += 1u;
    }
    return vs;
  }

  // How far `at` is from the nearest of `vs` (-1: none).
  public static func NearestV(at: Vector4, vs: array<Vector4>) -> Float {
    let nearest = -1.0;
    for v in vs {
      let metres = Vector4.Distance(at, v);
      if nearest < 0.0 || metres < nearest {
        nearest = metres;
      }
    }
    return nearest;
  }

  // A candidate the budget lets in, its verdict (AdmitOf) acted on. A
  // driver or a passenger follows its vehicle (Traffic.reds holds the car
  // back, and shares it once it is out of the cover): never hidden at the
  // wheel, not announced while in there, counted among the round's riders.
  private func Admit(npc: ref<NPCPuppet>, id: EntityID, hides: Bool, carrier: ref<VehicleObject>) -> ref<TandemNpcKnown> {
    let admit = this.AdmitOf(npc, hides, carrier);
    ArrayPush(this.m_roundAdmitIds, id);
    ArrayPush(this.m_roundAdmits, admit);
    if admit == 1 {
      this.m_roundRiders += 1;
    }
    return this.Admitted(npc, id, admit);
  }

  // What the budget cut, said when it changes (never silent: the farthest
  // NPCs of a dense street are on our screen only).
  private func SayBudget(verdicts: array<Int32>) -> Void {
    let cut = TandemNpcRules.CountOf(verdicts, 3);
    let waiting = TandemNpcRules.CountOf(verdicts, 2);
    if cut == this.m_budgetCut && waiting == this.m_budgetWait {
      return;
    }
    this.m_budgetCut = cut;
    this.m_budgetWait = waiting;
    TandemNative.Log(s"npcs: the budget of \(TandemNpcRules.MaxShared()) a game can show: \(cut) we shared went, \(waiting) farther wait (on our screen only)");
  }

  // The NPCs a round looks at: the ones we run first, then the nearest. With
  // more than one message carries, the farthest new ones wait (the region's
  // 60 m before the rest of the share's 100 m).
  // `others`: where the other Vs are (OtherVs), for the unlisted ones near them.
  private func Around(player: ref<PlayerPuppet>, others: array<Vector4>) -> array<ref<NPCPuppet>> {
    // Our V away from its body in another world (Elsewhere.reds): the NPCs
    // around it are that world's, none is shared, and the shared ones go.
    // Out to where an NPC leaves the shared world: one we run stays ours
    // until then (a hand-over is asked before, regions.hpp kLose).
    let found = player.GetNPCsAroundObject(TandemRegionRules.Lose());
    if TandemElsewhere.AwayFromBody(this.m_game) {
      ArrayClear(found);
    }
    let here = player.GetWorldPosition();
    let around: array<ref<NPCPuppet>>;
    let later: array<ref<NPCPuppet>>;
    // The round's lookup (LookUp), put in the order of `around` (LookOrder).
    this.LookUp(found);
    let order: array<Int32>;
    let laterOrder: array<Int32>;
    let i = 0;
    for npc in found {
      if IsDefined(this.m_lookKnown[i]) || Vector4.Distance(npc.GetWorldPosition(), here) <= TandemRegionRules.Radius() {
        ArrayPush(around, npc);
        ArrayPush(order, i);
      } else {
        ArrayPush(later, npc);
        ArrayPush(laterOrder, i);
      }
      i += 1;
    }
    for npc in later {
      ArrayPush(around, npc);
    }
    for j in laterOrder {
      ArrayPush(order, j);
    }
    this.LookOrder(order);
    // And whoever sits in a vehicle of ours we share, seat by seat, that
    // the NPCs around our V lack (once each).
    let more: array<ref<NPCPuppet>>;
    if !TandemElsewhere.AwayFromBody(this.m_game) {
      this.RefreshSeated(here, found);
      this.AddAsked(found);
      this.AddHeld(around, more, this.m_seatedRiders, this.m_seatedIds);
      // And those in our region the targeting system does not list.
      this.RefreshUnlisted(here, found, others);
      this.AddHeld(around, more, this.m_unlisted, this.m_unlistedIds);
    }
    this.LookUpMore(more);
    return around;
  }

  // The NPCs held from an earlier round, each as its body is now (Live),
  // once each; those added go in `more` too, for the round's look-up
  // (LookUpMore), which so keys the attached body.
  private func AddHeld(out around: array<ref<NPCPuppet>>, out more: array<ref<NPCPuppet>>, held: array<wref<NPCPuppet>>, ids: array<EntityID>) -> Void {
    let i = 0;
    while i < ArraySize(held) {
      let body = this.Live(held[i], ids[i]);
      if IsDefined(body) && !ArrayContains(around, body) {
        ArrayPush(around, body);
        ArrayPush(more, body);
      }
      i += 1;
    }
  }

  // The body an NPC held from an earlier round (a seated rider, an unlisted
  // one) has now: itself while it is attached. Once detached or gone, it is the
  // body its entity id has now (null: none). Without this a detached body
  // stayed in the round until the next refresh, beside the one the street
  // spawned again under its id (its OnGameAttached). Both were sampled as one
  // NPC, and the old one's empty hands were sent as that NPC's (optics-46,
  // 2026-12-23: npc 260's phone, none and back for 1.4 s, "npc state
  // polled" twice). Only one attached body holds an id at a time, so after
  // this the round's ref compare is a compare by id, the attached body
  // winning. IsAttached is read every round; the id is looked up only for a
  // detached one.
  private func Live(npc: ref<NPCPuppet>, id: EntityID) -> ref<NPCPuppet> {
    if IsDefined(npc) && npc.IsAttached() {
      return npc;
    }
    let body = GameInstance.FindEntityByID(this.m_game, id) as NPCPuppet;
    return IsDefined(body) && body.IsAttached() ? body : null;
  }

  // The round's lookup of `npcs` (m_lookKnown and the others, in their
  // order): one pass a list (npcs::IndexIn, by entity hash) where Find,
  // IsPuppet, IsProxyEntity and the held-back list each walked theirs per
  // NPC. The same answers (tests/scripts/NpcShare.reds TestLookUp).
  private func LookUp(npcs: array<ref<NPCPuppet>>) -> Void {
    ArrayClear(this.m_lookKnown);
    ArrayClear(this.m_lookPuppet);
    ArrayClear(this.m_lookProxy);
    ArrayClear(this.m_lookHidden);
    this.LookUpMore(npcs);
  }

  private func LookUpMore(npcs: array<ref<NPCPuppet>>) -> Void {
    let keys: array<Uint64>;
    for npc in npcs {
      let id = npc.GetEntityID();
      ArrayPush(keys, EntityID.ToHash(id));
    }
    let knownKeys: array<Uint64>;
    for known in this.m_known {
      ArrayPush(knownKeys, EntityID.ToHash(known.id));
    }
    let proxyKeys: array<Uint64>;
    for proxy in this.m_proxies {
      ArrayPush(proxyKeys, EntityID.ToHash(proxy.id));
    }
    // (a body waiting to be deleted with them, as IsProxyEntity says)
    for id in TandemWheels.LeavingBodies() {
      ArrayPush(proxyKeys, EntityID.ToHash(id));
    }
    let system = TandemSystem.Of(this.m_game);
    let puppetKeys: array<Uint64>;
    if IsDefined(system) {
      for id in system.PuppetIds() {
        ArrayPush(puppetKeys, EntityID.ToHash(id));
      }
    }
    let hiddenKeys: array<Uint64>;
    for id in this.m_hiddenIds {
      ArrayPush(hiddenKeys, EntityID.ToHash(id));
    }
    let known = TandemNpcRules.IndexIn(keys, knownKeys);
    let puppets = TandemNpcRules.IndexIn(keys, puppetKeys);
    let proxies = TandemNpcRules.IndexIn(keys, proxyKeys);
    let hidden = TandemNpcRules.IndexIn(keys, hiddenKeys);
    let i = 0;
    while i < ArraySize(keys) {
      let ours: ref<TandemNpcKnown>;
      let at = known[i];
      if at >= 0 {
        ours = this.m_known[at];
      }
      ArrayPush(this.m_lookKnown, ours);
      ArrayPush(this.m_lookPuppet, puppets[i] >= 0);
      ArrayPush(this.m_lookProxy, proxies[i] >= 0);
      ArrayPush(this.m_lookHidden, hidden[i] >= 0);
      i += 1;
    }
  }

  // The lookup put in another order: entry k is the one at order[k].
  private func LookOrder(order: array<Int32>) -> Void {
    let known: array<ref<TandemNpcKnown>>;
    let puppet: array<Bool>;
    let proxy: array<Bool>;
    let hidden: array<Bool>;
    for k in order {
      ArrayPush(known, this.m_lookKnown[k]);
      ArrayPush(puppet, this.m_lookPuppet[k]);
      ArrayPush(proxy, this.m_lookProxy[k]);
      ArrayPush(hidden, this.m_lookHidden[k]);
    }
    this.m_lookKnown = known;
    this.m_lookPuppet = puppet;
    this.m_lookProxy = proxy;
    this.m_lookHidden = hidden;
  }

  // The NPCs seated in the vehicles of ours we share within kLose of our V,
  // read seat by seat twice a second (Traffic.reds OurRiders). The NPCs
  // around our V did not list them all: the drivers of six cars of ours,
  // parked 13 to 35 m from our V, were never shared, their copies empty on
  // the partner's game (proof-seated, 2026-12-05). How many it lists that
  // the NPCs around us lack is said when it changes.
  // The NPCs around our V are the targeting system's: an NPC it does not
  // list is in nobody's shared world, and a guest near holds its own back
  // behind a proxy that never comes. Misty at her counter, held by her
  // dialogue: in our world from the first tick at Viktor's clinic (31 m),
  // never shared by the host, hidden on the guest (2026-12-05). So the NPCs
  // that came into our world within our region (regions::kRadius) are
  // looked at too, once a second, those the list lacks kept for the rounds
  // between (one not listed in a round is gone: Sweep): only one we run, or
  // a candidate near a V (npcs::Unlisted: within 12 m of one), or within
  // our region, a few each refresh (crowd as any other: two passers-by never
  // listed were on their owner's screen only, pair-crowd-same; the budget
  // keeps the puppet slots).
  // A candidate near another V counts as one near ours: a MaxTac trooper
  // the host spawned 4 m from the partner's V, 31 m from its own, was never
  // listed nor shared, its blows on the partner from no proxy (pair-arms,
  // 2026-12-06).
  // The perf line's parts inside "npc share" (plugin/src/perf.hpp: 32 the
  // admissions, 33 the unlisted walk, 27 back to the rest of the share), in
  // a session's tick only: the recorder (RecordTick) shares outside it.
  private func SharePart(section: Int32) -> Void {
    if this.m_you != 0u {
      TandemNative.PerfMark(section);
    }
  }


  private func RefreshUnlisted(here: Vector4, found: array<ref<NPCPuppet>>, others: array<Vector4>) -> Void {
    let system = TandemSystem.Of(this.m_game);
    let attitudes = IsDefined(system) ? system.Attitudes() : null;
    if IsDefined(attitudes) {
      for id in attitudes.TakeAttached() {
        if !ArrayContains(this.m_attachedIds, id) && ArraySize(this.m_attachedIds) < 1024 {
          ArrayPush(this.m_attachedIds, id);
        }
      }
    }
    TandemNative.PerfNote(1, ArraySize(this.m_attachedIds));
    if this.m_now - this.m_unlistedAt < 1.0 && this.m_now >= this.m_unlistedAt {
      return;
    }
    this.SharePart(33);
    this.m_unlistedAt = this.m_now;
    ArrayClear(this.m_unlisted);
    ArrayClear(this.m_unlistedIds);
    let kept: array<EntityID>;
    let riding = this.OnMetro();
    // Before the round lists any (its count of listed ones so far: none).
    let count = 0;
    let far = 0;
    // Who we run and the proxies, collected once: IsProxyEntity and Find
    // walk (and copy) their lists, and per NPC that came into the world they
    // took 692,000 of the walk's 733,000 instructions with 290 attached and
    // 125 proxies, up to 50 ms in game (ab138 2026-12-24).
    let knownIds: array<EntityID>;
    for known in this.m_known {
      ArrayPush(knownIds, known.id);
    }
    // (a body waiting to be deleted with them, as IsProxyEntity says)
    let proxyIds = TandemWheels.LeavingBodies();
    for proxy in this.m_proxies {
      ArrayPush(proxyIds, proxy.id);
    }
    for id in this.m_attachedIds {
      let npc = GameInstance.FindEntityByID(this.m_game, id) as NPCPuppet;
      if IsDefined(npc) {
        ArrayPush(kept, id);
        let at = npc.GetWorldPosition();
        let distance = Vector4.Distance(at, here);
        let candidate = TandemNpcRules.Candidate(count, riding, npc.IsDead(), this.IsPuppet(id), ArrayContains(proxyIds, id), TandemLedger.IsBody(id), ArrayContains(this.m_hiddenIds, id), distance);
        let unlisted = ArrayContains(found, npc) ? 0 : TandemNpcRules.Unlisted(ArrayContains(knownIds, id), candidate, distance, TandemNpcs.NearestV(at, others), far);
        if unlisted > 0 {
          ArrayPush(this.m_unlisted, npc);
          ArrayPush(this.m_unlistedIds, id);
        }
        if unlisted == 2 {
          far += 1;
        }
      }
    }
    this.m_attachedIds = kept;
    this.OwnStorysRound(here, knownIds, proxyIds);
    this.SharePart(36);
    let unlisted = ArraySize(this.m_unlisted);
    if unlisted != this.m_unlistedLogged {
      this.m_unlistedLogged = unlisted;
      TandemNative.LogDebug(s"npcs: \(unlisted) NPC(s) near us the targeting system does not list, looked at all the same");
    }
  }

  // A guest beside the host's story: a quest's person of our own world that lies
  // dead there, or stands in for one the host has here alive (our save has
  // finished the quest: Saburo lay dead by the living one, Konpeki, 2027-01-01).
  // Out of sight; ours to have again once home (our own save is loaded then).
  private func OwnStorysRound(here: Vector4, knownIds: array<EntityID>, proxyIds: array<EntityID>) -> Void {
    if TandemNative.IsHost() || !this.ByTheHostsStory() {
      return;
    }
    for id in this.m_attachedIds {
      let ours = ArrayContains(knownIds, id) || ArrayContains(proxyIds, id) || ArrayContains(this.m_storyGone, id);
      let npc = ours ? null : GameInstance.FindEntityByID(this.m_game, id) as NPCPuppet;
      if IsDefined(npc) && Vector4.Distance(npc.GetWorldPosition(), here) < 80.0 {
        this.OwnStorysGone(npc, id);
      }
    }
  }

  private func OwnStorysGone(npc: ref<NPCPuppet>, id: EntityID) -> Void {
    if this.IsPuppet(id) || TandemLedger.IsBody(id) || !TandemLedger.QuestNpc(npc) {
      return;
    }
    let twin = !ArrayContains(this.m_lentIds, id) && !ArrayContains(this.m_hiddenIds, id) && this.HasProxyOf(npc.GetRecordID());
    if !npc.IsDead() && !(twin && !TandemVisibility.PlaysNow(npc)) {
      return;
    }
    ArrayPush(this.m_storyGone, id);
    TandemVisibility.Absent(this.m_game, npc, true);
    TandemNative.Log(s"npcs: our own story's \(TandemNames.Of(npc.GetRecordID())) (\(npc.IsDead() ? "dead" : "the host's is here")) out of the host's: unseen");
  }

  private func ByTheHostsStory() -> Bool {
    let story = TandemStorySystem.Get(this.m_game);
    return IsDefined(story) && story.IsGuest() && story.HostSceneNear();
  }

  private func HasProxyOf(record: TweakDBID) -> Bool {
    for proxy in this.m_proxies {
      let body = this.ProxyBody(proxy.id) as ScriptedPuppet;
      if IsDefined(body) && body.GetRecordID() == record {
        return true;
      }
    }
    return false;
  }

  private func RefreshSeated(here: Vector4, found: array<ref<NPCPuppet>>) -> Void {
    if this.m_now - this.m_seatedAt < 0.5 {
      return;
    }
    this.m_seatedAt = this.m_now;
    ArrayClear(this.m_seatedRiders);
    ArrayClear(this.m_seatedIds);
    let traffic = TandemTraffic.Of(this.m_game);
    if !IsDefined(traffic) {
      return;
    }
    // (only the ones the NPCs around us lack: Around adds them each round)
    let riders = traffic.OurRiders(here, TandemRegionRules.Lose());
    for rider in riders {
      if !ArrayContains(found, rider) {
        ArrayPush(this.m_seatedRiders, rider);
        ArrayPush(this.m_seatedIds, rider.GetEntityID());
      }
    }
    let missing = ArraySize(this.m_seatedRiders);
    if missing != this.m_seatedMissing {
      this.m_seatedMissing = missing;
      TandemNative.LogDebug(s"npcs: \(ArraySize(riders)) seated in our shared vehicles, \(missing) of them not among the NPCs around our V");
    }
  }

  // Every round, the riders of the cars of ours near another V whose riders
  // were just asked for (Traffic.reds AskedRiders): a car passing the
  // partner is near it for a few seconds, and its riders, spawned for it,
  // waited up to RefreshSeated's half second before they were shared.
  private func AddAsked(found: array<ref<NPCPuppet>>) -> Void {
    let traffic = TandemTraffic.Of(this.m_game);
    if !IsDefined(traffic) {
      return;
    }
    let riders = traffic.AskedRiders();
    for rider in riders {
      if !ArrayContains(found, rider) && !ArrayContains(this.m_seatedIds, rider.GetEntityID()) {
        ArrayPush(this.m_seatedRiders, rider);
        ArrayPush(this.m_seatedIds, rider.GetEntityID());
      }
    }
  }

  // The same dead stay dead: our own copy of a placed NPC that died in the
  // session (in another game, or here before it streamed out) is kept out of
  // our world. Not one lying here, nor one of ours in a fight. What we know
  // of it after.
  private func Buried(npc: ref<NPCPuppet>, id: EntityID, known: ref<TandemNpcKnown>, ledger: Bool) -> ref<TandemNpcKnown> {
    if ledger && TandemNpcRules.MayBury(npc.IsDead(), ScriptedPuppet.IsUnconscious(npc), ScriptedPuppet.IsDefeated(npc), IsDefined(known), NPCPuppet.IsInCombat(npc)) && this.m_ledger.Buries(npc, this) {
      if this.Bury(id) {
        let died = TandemPlaced.IdOf(npc);
        this.m_ledger.NoteBuried(died, npc, TandemRegions.EntryDiedBy(died));
      }
      return this.Find(id);
    }
    return known;
  }

  // A candidate's verdict (npcs::AdmitNew; 0: we do not know yet whether a
  // higher-ranked player's region covers it: neither announced nor held
  // back this round). Seated in a vehicle, it is shared with that vehicle
  // (RideOf): in one not shared it waits (0); in one we hold back it is a
  // rider (1). One our V sees that is not placed in the world is announced
  // though covered (npcs::AdmitNew: a person one V sees exists for both).
  private func AdmitOf(npc: ref<NPCPuppet>, hides: Bool, carrier: ref<VehicleObject>) -> Int32 {
    return this.PosesForPhoto(npc) ? 0 : this.VerdictOf(npc, hides, carrier);
  }

  private func VerdictOf(npc: ref<NPCPuppet>, hides: Bool, carrier: ref<VehicleObject>) -> Int32 {
    let ride = this.RideOf(npc, null, carrier);
    if ride == 1 || ride == 2 {
      return ride == 1 ? 1 : 0;
    }
    let unplaced = false;
    let by = hides ? TandemRegionRules.CoveredBy(npc.GetWorldPosition(), TandemRegionRules.Share(), unplaced) : 0u;
    let covered = by != 0u;
    let placed = TandemPlaced.IdOf(npc);
    if hides && EntityID.IsDefined(placed) {
      // Its first second in our world runs from here (SuppressSoon), so that
      // it goes as its stand-in is seen.
      this.NoteFresh(npc.GetEntityID());
      return this.PlacedVerdict(npc, placed, unplaced, covered);
    }
    let seen = covered && TandemSight.Seen(this.m_game, npc, 1.8, 0.5);
    return TandemNpcRules.AdmitNew(unplaced, this.m_assumeTogether, covered, covered && this.RidesUnshared(npc), TandemRegionRules.Engaged(this.m_game, npc), TandemVendors.IsBuried(npc), hides, false, seen, EntityID.IsDefined(placed));
  }

  // One placed in the world: who stands in for it (npcs::AdmitPlaced).
  private func PlacedVerdict(npc: ref<NPCPuppet>, placed: EntityID, unplaced: Bool, covered: Bool) -> Int32 {
    let stands = this.m_stands.For(npc, placed);
    if this.OurStorysAlone(npc, placed, stands) {
      if !ArrayContains(this.m_fadedIds, npc.GetEntityID()) {
        this.Suppress(npc);
      }
      return 3;
    }
    return TandemNpcRules.AdmitPlaced(stands, unplaced, this.m_assumeTogether, covered, this.TheirWorldEmpty(npc, stands), covered && this.RidesUnshared(npc), TandemRegionRules.Engaged(this.m_game, npc), TandemVendors.IsBuried(npc), this.m_stands.Alone(npc, placed, stands));
  }

  // One our own story put where the host's world has nobody, in a fight or
  // not: the Maelstrom of a deal our V fought its way out of long ago, hostile
  // to it since, opened fire in the middle of the host's own deal (All Foods,
  // 2027-01-01). Out of the way at once, in sight too: never the host's fight.
  private func OurStorysAlone(npc: ref<NPCPuppet>, placed: EntityID, stands: Int32) -> Bool {
    return stands == 0 && !TandemNative.IsHost() && TandemLedger.QuestNpc(npc) && this.m_stands.Alone(npc, placed, stands) >= 1.5 && this.TheirWorldEmpty(npc, stands);
  }

  // Photo mode's own people: the double of our V it poses, and whoever else comes
  // while it is on (the characters it can add; our world stands still, nobody else
  // is new). Neither announced nor held back. The double is a player to the engine:
  // announced, its proxy attached as the partner's own V would, and as it went with
  // the photo mode the partner's game took its V for gone, ended the session and
  // froze (2 of 2, pair-photo, pair-review2, 2026-12-29).
  private func PosesForPhoto(npc: ref<NPCPuppet>) -> Bool {
    let photo = GameInstance.GetPhotoModeSystem(this.m_game);
    return Equals(npc.GetRecordID(), t"Character.Player_Puppet_Photomode") || IsDefined(photo) && photo.IsPhotoModeActive();
  }

  // What the verdict does: held back, or announced (what we know of it now
  // it is ours; null otherwise).
  private func Admitted(npc: ref<NPCPuppet>, id: EntityID, admit: Int32) -> ref<TandemNpcKnown> {
    if admit == 2 && this.KeepsOwnCrowd() {
      // Covered: not announced, and left as the engine runs it (own_crowd).
    } else if admit == 2 || admit == 3 {
      // Covered and doing nothing a player would miss; or our copy of a
      // vendor the session says died (Vendors.reds).
      this.SuppressSoon(npc);
    } else if admit == 4 {
      // Another game runs this placed NPC already (its proxy is here).
      this.SuppressSoon(npc);
      TandemNative.LogDebug(s"regions: our own \(EntityID.ToDebugString(id)) is a placed NPC another game runs: held back");
    } else if admit == 5 {
      // One held back a moment ago, seen now: ours to share, no more to hide.
      let fresh = ArrayFindFirst(this.m_freshIds, id);
      if fresh >= 0 {
        ArrayErase(this.m_freshIds, fresh);
        ArrayErase(this.m_freshAt, fresh);
      }
      let known = new TandemNpcKnown();
      known.id = id;
      known.npc = this.NewId();
      known.health = -1.0;
      known.poise = -1.0;
      known.record = npc.GetRecordID();
      known.appearance = npc.GetCurrentAppearanceName();
      known.at = npc.GetWorldPosition();
      known.atSet = true;
      ArrayPush(this.m_known, known);
      this.m_roundAdmitted += 1;
      TandemNative.SendNpcSpawn(known.npc, npc.GetRecordID(), npc.GetCurrentAppearanceName(), npc.GetWorldPosition(), npc.GetWorldOrientation(), TandemMods.NpcHint(npc), id);
      // A vendor placed in the world says its entity: a partner whose
      // game shows it opens its own vendor of it (Vendors.reds).
      TandemVendors.Announce(known.npc, npc);
      // Placed in the world (never the random crowd): the same id in
      // every game (TandemPlaced). Its twin there is known by it, and
      // its death is the session's to remember (Ledger.reds).
      // The NPCs of one community entry share that id (an entry with a
      // count: three of a gang at a corner): each is named under a member
      // id of the entry of its own, the first free (two live NPCs under one
      // placed id broke the protocol, the referee's ids.reused,
      // coop-arrive 2026-11-29; the others shared as ordinary NPCs showed
      // the "placed entry shared" notice on every drive through Kabuki,
      // 2026-12-23).
      let entry = TandemPlaced.IdOf(npc);
      if EntityID.IsDefined(entry) {
        let placed = TandemRegions.PlacedFree(known.npc, entry, this.PlacedOfEntry(entry), EntityID.IsStatic(id));
        if EntityID.IsDefined(placed) {
          known.placed = placed;
          TandemRegions.Placed(known.npc, placed);
        } else {
          TandemDegraded.Fallback("placed entry shared", s"npc \(known.npc): every member id of placed \(EntityID.ToDebugString(entry)) is taken (one community entry): shared as an ordinary NPC");
        }
      }
      // A quest or story NPC, a police unit: ours for good.
      if TandemRegionRules.Pinned(npc) {
        TandemRegions.Pin(known.npc);
      }
      return known;
    }
    return null;
  }

  // The member ids of a community entry our own NPCs carry (the session's
  // list may not have the ones announced this round yet).
  private func PlacedOfEntry(entry: EntityID) -> array<EntityID> {
    let ours: array<EntityID>;
    for known in this.m_known {
      if EntityID.IsDefined(known.placed) && TandemRegions.OfEntry(known.placed, entry) {
        ArrayPush(ours, known.placed);
      }
    }
    return ours;
  }

  // One we run, in this round's states (room left): its place, what it has
  // detected (its awareness, the near list, its sight for its shots), its
  // animation while it settles after an event; the rest (ShareSlow: its
  // animation sample and scaling on its turn among them) in its slice, or
  // now when it cannot wait (npcs::SliceUrgent; every round in the
  // recorder's share, outside a session). The perf marks (perf.hpp): 49
  // senses, 54 anims.
  // script logic: what the game says gathered and handed on (states, the
  // near list, a change logged); the rules are core's (WakeDue, NearAny,
  // SliceUrgent).
  private func ShareListed(npc: ref<NPCPuppet>, known: ref<TandemNpcKnown>, player: ref<PlayerPuppet>, watched: array<ref<GameObject>>, vs: array<Vector4>, pools: ref<StatPoolsSystem>, carrier: ref<VehicleObject>) -> Void {
    // Taken over a moment ago: did its brain come back?
    if TandemNpcRules.WakeDue(known.wokeAt, this.m_now) {
      known.wokeAt = 0.0;
      if !TandemProxies.Awake(npc) {
        this.Respawn(known, npc);
      }
    }
    let sharedAt = npc.GetWorldPosition();
    ArrayPush(this.m_roundListed, known);
    ArrayPush(this.m_roundBodies, npc);
    this.SharePart(49);
    let mask = this.Detected(npc, watched);
    if (mask & TandemStealth.BitOf(this.m_you)) != 0 {
      TandemAssists.Fights(npc);
    }
    this.SharePart(38);
    let detectedBefore = known.detects;
    // One in a workspot (a bench, a stall) is placed by it on both games
    // (NpcAnims.reds): it stays in the 10 Hz list only.
    if TandemNpcs.NearAny(sharedAt, vs) && !GameInstance.GetWorkspotSystem(this.m_game).IsActorInWorkspot(npc) {
      ArrayPush(this.m_nextNearBodies, npc);
      ArrayPush(this.m_nextNearIds, known.npc);
      ArrayPush(this.m_nextNearDetected, mask);
      ArrayPush(this.m_nextNearRecords, known.record);
    }
    let changed = mask != known.detects;
    if changed {
      // Said when it changes: which NPC puts a guest in combat (a riding
      // guest went in and out of combat twice with the host out of it,
      // and nothing named the NPC: 2026-11-21).
      TandemNative.Log(s"stealth: our npc \(known.npc) \(TandemNames.Of(npc.GetRecordID())) has detected players \(mask) (bit: player - 1; was \(known.detects)), \(this.SenseLine(npc, watched))");
      known.detects = mask;
    }
    this.SharePart(49);
    this.Notice(known.npc, npc, watched, mask);
    // Whether it sees each puppet, for its shots at them (the engine keeps
    // no line of sight to a puppet out of cover: research §13.440), each
    // round: a look older than combat::kPuppetLookGap (0.5 s) is no sight,
    // and two slices may be that far apart.
    TandemShots.Look(npc, watched, this.m_you);
    this.SharePart(38);
    let fresh = !(known.slicedAt > 0.0);
    if this.m_you == 0u || TandemNpcRules.SliceUrgent(known.slicedAt, known.lastHitAt, known.lastOwnHitAt, changed, this.m_roundFresh) {
      if fresh {
        this.m_roundFresh += 1;
      }
      this.m_roundUrgent += 1;
      this.ShareSlow(npc, known, player, watched, pools, carrier, detectedBefore, 38);
    } else if this.m_anims.Settling(known.npc) {
      // Read on an animation event and not settled yet: every round until
      // it is, not on its turn only (NpcAnims.Settling).
      this.SampleAnim(npc, known, 1, 38);
    }
  }

  // Its animation sample (`kind`: npcs::SampleKind, 1 the sample, 2 the
  // full read), counted for the slow tick's line.
  private func SampleAnim(npc: ref<NPCPuppet>, known: ref<TandemNpcKnown>, kind: Int32, back: Int32) -> Void {
    this.SharePart(54);
    known.sampled = true;
    this.m_tickSampled += 1;
    this.m_tickFull += kind / 2;
    known.animSent = this.m_anims.Sample(npc, known.npc, this.m_you, EntityID.IsDefined(known.seatVehicle), kind == 2, known.animSent);
    this.SharePart(back);
  }

  // Its slower part (npcs.md, "The round in slices"): how far its senses
  // trace the puppets, its attitudes, health, level, scaling, seat, poise,
  // knock-out and look, and its animation sample, these two on its turn of
  // the passes (npcs::ScaleDue, SampleDue: an event never waits; in the
  // recorder's share, of the rounds). `detectedBefore`: what it detected
  // before this round (the round's call; a slice: as now). `back`: the perf
  // section it returns to (38 in the round, 48 in a slice); its own marks:
  // 49 senses, 50 health, 51 levels, 52 attitudes, 53 look, 54 anims.
  private func ShareSlow(npc: ref<NPCPuppet>, known: ref<TandemNpcKnown>, player: ref<PlayerPuppet>, watched: array<ref<GameObject>>, pools: ref<StatPoolsSystem>, carrier: ref<VehicleObject>, detectedBefore: Int32, back: Int32) -> Void {
    known.slicedAt = this.m_now;
    let sliced = this.m_you != 0u;
    let turn = sliced ? this.m_slicePasses : this.m_rounds;
    let sample = TandemNpcRules.SampleDue(known.npc, turn, !known.sampled, this.m_anims.Settling(known.npc), sliced);
    if sample != 0 {
      this.SampleAnim(npc, known, sample, back);
    }
    this.SharePart(49);
    this.KeepSight(npc, known, watched, player);
    this.SharePart(52);
    TandemAttitudes.Say(this.m_now, npc, known, watched);
    this.SharePart(50);
    this.SayHealth(npc, known, pools);
    // Scaled to the session's level, and its level told (Levels.reds).
    this.SharePart(51);
    this.m_levels.Host(known, npc, this.m_scaling.HealthFactorKept(known.npc, npc.GetEntityID(), known.scaled), this.m_now);
    // Tougher for each extra player near it, said to all (Scaling.reds),
    // after its level: on its turn, and at once when it is new to us or a
    // new body, has just detected a V or gone into combat with one, or was
    // hit since (a session's only: not the recorder's).
    if TandemNpcRules.ScaleDue(sliced, known.npc, turn, known.scaledAt, known.lastHitAt, known.lastOwnHitAt, known.detects, detectedBefore, sliced) {
      known.scaledAt = this.m_now;
      this.m_tickScaled += 1;
      known.scaled = this.m_scaling.Own(npc, known.npc, watched, this.m_you, known.lastHitBy, known.lastHitAt, known.lastOwnHitAt, this.m_now, known.scaled);
    }
    this.SharePart(back);
    this.ShareSeat(known, npc, carrier);
    this.SharePart(50);
    this.SayPoise(npc, known, pools);
    this.KnockedOut(npc, known, player);
    this.SharePart(53);
    this.SayLook(npc, known);
    this.SharePart(back);
  }

  // The slower part of the NPCs the last round listed, a slice a frame
  // (npcs::SliceTakes: kSliceBudgetUs, the whole pass in kSlicePassS, none
  // on the round's frame unless behind). One gone, handed over, unlisted,
  // dead, no longer attached or whose id is another NPC's body (its
  // record) since the pass began is skipped; one done
  // this pass already (urgent, in the round) is not done again. In a
  // session only: the recorder's share does it every round.
  // script logic: the pass's bookkeeping and guards over what the game says
  // (gone, detached, dead); its rules are core's (npcs::SliceNewPass,
  // SliceTakes).
  private func Slice(roundFrame: Bool) -> Void {
    if this.m_you == 0u {
      return;
    }
    let passS = this.m_now - this.m_slicePassAt;
    let total = ArraySize(this.m_slice);
    if TandemNpcRules.SliceNewPass(this.m_sliceDone, total, passS) {
      this.m_slice = this.m_known;
      this.m_sliceDone = 0;
      this.m_slicePassAt = this.m_now;
      this.m_slicePasses += 1;
      passS = 0.0;
      total = ArraySize(this.m_slice);
    }
    let start = TandemNative.PerfTickUs();
    if !TandemNpcRules.SliceTakes(this.m_sliceDone, total, passS, 0.0, roundFrame) {
      return;
    }
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    let pools = GameInstance.GetStatPoolsSystem(this.m_game);
    let watched = this.Watched(player);
    let carrier = this.Carrier(player);
    let done = 0;
    while TandemNpcRules.SliceTakes(this.m_sliceDone, total, passS, TandemNative.PerfTickUs() - start, roundFrame) {
      let known = this.m_slice[this.m_sliceDone];
      this.m_sliceDone += 1;
      if known.listed && known.slicedAt < this.m_slicePassAt && ArrayContains(this.m_known, known) {
        let npc = GameInstance.FindEntityByID(this.m_game, known.id) as NPCPuppet;
        // Its id on another body since the round (DropReborn runs in the
        // round alone): not ours to speak for, nor to scale.
        if IsDefined(npc) && npc.IsAttached() && !npc.IsDead() && npc.GetRecordID() == known.record {
          this.ShareSlow(npc, known, player, watched, pools, carrier, known.detects, 48);
          done += 1;
        }
      }
    }
    TandemNative.PerfNote(8, done);
  }

  // Its look, said again when our game changes it (Adam Smasher's stage
  // from his health and effects): the copies wear it, and a player who
  // joins later spawns its copy in it, not in the look it was announced
  // with (boss-late-join, 2026-12-05: asked for _stage_00, a mod's look).
  private func SayLook(npc: ref<NPCPuppet>, known: ref<TandemNpcKnown>) -> Void {
    let look = npc.GetCurrentAppearanceName();
    if IsNameValid(look) && NotEquals(look, known.appearance) {
      TandemNative.Log(s"npcs: our npc \(known.npc) now wears \(NameToString(look)) (was \(NameToString(known.appearance))): said again");
      known.appearance = look;
      // (Of a look it was not built in, no variant is known.)
      TandemNative.SendNpcSpawn(known.npc, npc.GetRecordID(), look, npc.GetWorldPosition(), npc.GetWorldOrientation(), TandemMods.NpcHint(npc), EntityID.FromHash(0ul));
    }
  }

  // Its health, said again on a change (npcs::HealthSay), whether our game
  // can kill it, and whether it lies defeated, alive (neither unconscious
  // nor dead: a non-lethal blow on one immune to knock-outs, a fist fight's
  // end; npcs.md, "Outcomes").
  private func SayHealth(npc: ref<NPCPuppet>, known: ref<TandemNpcKnown>, pools: ref<StatPoolsSystem>) -> Void {
    let health = pools.GetStatPoolValue(Cast<StatsObjectID>(known.id), gamedataStatPoolType.Health, true) / 100.0;
    let defeated = ScriptedPuppet.IsDefeated(npc) && !ScriptedPuppet.IsUnconscious(npc) && !npc.IsDead();
    let protect = (TandemNpcs.Protected(npc) ? 1 : 0) + (defeated ? 2 : 0);
    if TandemNpcRules.HealthSay(health, known.health, protect, known.protect) {
      if (protect & 1) != (known.protect & 1) {
        TandemNative.Log(s"npcs: \(known.npc) \((protect & 1) == 1 ? "cannot die now (immortal or invulnerable)" : "can die again")");
      }
      if (protect & 2) != (known.protect & 2) {
        if defeated {
          let by = this.DefeatedBy(known);
          TandemNative.Log(s"npcs: \(known.npc) lies defeated (by player \(by))");
          this.CreditDefeat(known, by);
        } else {
          TandemNative.Log(s"npcs: \(known.npc) is no longer defeated");
        }
      }
      known.health = health;
      known.protect = protect;
      TandemNative.SendNpcHealth(known.npc, health, protect);
    }
  }

  // Its guard, as its health (a guest's finisher checks the proxy's).
  private func SayPoise(npc: ref<NPCPuppet>, known: ref<TandemNpcKnown>, pools: ref<StatPoolsSystem>) -> Void {
    let poise = pools.GetStatPoolValue(Cast<StatsObjectID>(known.id), gamedataStatPoolType.Poise, true) / 100.0;
    if TandemNpcRules.PoiseSay(poise, known.poise) {
      known.poise = poise;
      TandemFight.SendPoise(known.npc, poise);
    }
  }

  // Knocked out (a non-lethal hit): the body stays, and may still die.
  private func KnockedOut(npc: ref<NPCPuppet>, known: ref<TandemNpcKnown>, player: ref<PlayerPuppet>) -> Void {
    if !known.down && ScriptedPuppet.IsUnconscious(npc) {
      known.down = true;
      this.m_ledger.NoteFell(npc, known.placed);
      let by = this.KillerOf(npc, known, player);
      TandemNative.SendNpcGone(known.npc, 3, by, 0);
      TandemNative.Log(s"npcs: \(known.npc) knocked out (by player \(by))");
      // Its body's rest, once it settles (Corpses.reds).
      TandemCorpses.Watch(this.m_game, known.npc, known.id);
      if by != this.m_you {
        this.PayAssist(player, known.id);
        TandemAssists.Fell(this.m_game, npc, known.npc, by, false);
      }
    }
  }

  // The ones not listed this round: kept while seen (npcs::Kept); a corpse
  // near us stays known, reported dead once (CorpseNear); the rest are gone.
  private func Sweep(player: ref<PlayerPuppet>, around: array<ref<NPCPuppet>>) -> Void {
    let kept: array<ref<TandemNpcKnown>>;
    for known in this.m_known {
      if TandemNpcRules.Kept(known.seen, known.pendingUntil, this.m_now) {
        ArrayPush(kept, known);
      } else {
        let body = GameInstance.FindEntityByID(this.m_game, known.id) as ScriptedPuppet;
        if IsDefined(body) && TandemNpcRules.CorpseNear(body.IsDead(), Vector4.Distance(body.GetWorldPosition(), player.GetWorldPosition())) {
          if !known.dead {
            this.Died(known, body, player);
          }
          ArrayPush(kept, known);
        } else if this.Unlisted(body as NPCPuppet, player, around) {
          ArrayPush(kept, known);
        } else {
          this.Gone(known);
        }
      }
    }
    this.m_known = kept;
  }

  // One we run, alive in our region, that the targeting system stopped
  // listing since RefreshUnlisted last looked (once a second): kept, as
  // that refresh keeps one of ours (npcs::Unlisted), until it looks again.
  // Dropped, it came back from that refresh under a new number: a new copy
  // on the others' screens, scaled again (boss-220905: Sasquatch killed by
  // the test, alive at its phase's floor and unlisted for 0.5 s, was npc
  // 323 then 331; its copy on the partner's game vanished and another
  // spawned, and its weak spot, scaled on the dying body, did not move:
  // "weak spot scaling" fell back). Not one the round listed and let go
  // (withdrawn, past the budget, on the metro), nor any away from our V's
  // body, where none is shared.
  private func Unlisted(body: ref<NPCPuppet>, player: ref<PlayerPuppet>, around: array<ref<NPCPuppet>>) -> Bool {
    if !IsDefined(body) || body.IsDead() || !body.IsAttached() || ArrayContains(around, body) || this.OnMetro() || TandemElsewhere.AwayFromBody(this.m_game) {
      return false;
    }
    let distance = Vector4.Distance(body.GetWorldPosition(), player.GetWorldPosition());
    return TandemNpcRules.Unlisted(true, false, distance, -1.0, 0) > 0;
  }

  // One we ran died: said once, its body watched, the assist paid, its loot.
  private func Died(known: ref<TandemNpcKnown>, body: ref<ScriptedPuppet>, player: ref<PlayerPuppet>) -> Void {
    known.dead = true;
    this.m_ledger.NoteFell(body, known.placed);
    let killer = this.KillerOf(body, known, player);
    // No pool where ours spreads none (a takedown's, ours or a guest's:
    // TandemTakedowns.Apply; a quest's): its copies follow (kGoneNoPool).
    let flags = body.ShouldSpawnBloodPuddle() ? 0 : 1;
    TandemNative.SendNpcGone(known.npc, 1, killer, flags);
    TandemCorpses.Watch(this.m_game, known.npc, known.id);
    this.m_anims.Forget(known.npc);
    TandemNative.Log(s"npcs: \(known.npc) died (killer: player \(killer))\(flags != 0 ? "; no blood pool" : "")");
    if IsDefined(this.m_bosses) {
      this.m_bosses.DeathTold(known.npc);
    }
    let fallen = new TandemFallen();
    fallen.npc = known.npc;
    fallen.id = known.id;
    fallen.killer = killer;
    fallen.at = this.m_now;
    ArrayPush(this.m_fallen, fallen);
    // Its quest and important items reach the guests' corpses (Loot.reds).
    TandemLoot.HostCorpse(this.m_game, known.id, known.npc);
  }

  // The dead we ran, once the game has named and paid their killer: it does so
  // in a task after the frame of the death (HandleDeath), which our tick may see
  // first (combat-shared-xp, 2026-12-28: our V's own kill was taken for one the
  // game named nobody for, and paid twice). It names nobody at all for some:
  // half a second.
  public func PayFallen() -> Void {
    let kept: array<ref<TandemFallen>>;
    for fallen in this.m_fallen {
      let body = GameInstance.FindEntityByID(this.m_game, fallen.id) as ScriptedPuppet;
      if IsDefined(body) && !IsDefined(body.GetKiller()) && this.m_now - fallen.at < 0.5 {
        ArrayPush(kept, fallen);
      } else {
        this.PayFor(fallen, body);
      }
    }
    this.m_fallen = kept;
  }

  private func PayFor(fallen: ref<TandemFallen>, body: ref<ScriptedPuppet>) -> Void {
    let player = GetPlayer(this.m_game);
    // A guest's kill we helped with, or ours the game named nobody for:
    // our share of the skill XP is paid as a guest's is (Die), and does not
    // stay queued in our save (the game only pays it on a kill it names
    // our V for).
    let named: wref<GameObject> = null;
    if IsDefined(body) {
      named = body.GetKiller() as GameObject;
    }
    if fallen.killer != this.m_you || !IsDefined(named) || named != player {
      this.PayAssist(player, fallen.id);
      TandemAssists.Fell(this.m_game, body as NPCPuppet, fallen.npc, fallen.killer, false);
    }
    // (After the pay: the game's reward grows with its health, which the
    // killer was paid for as we had scaled it.)
    this.m_scaling.Forget(fallen.npc);
  }

  // One we ran is gone (streamed out, out of range): said, forgotten.
  private func Gone(known: ref<TandemNpcKnown>) -> Void {
    TandemNative.SendNpcGone(known.npc, 0, 0u, 0);
    this.NearForget(known.npc);
    this.m_anims.Forget(known.npc);
    // A proxy we took over is one of our spawned entities: the game
    // would never stream it out.
    if known.managed {
      this.DeleteTaken(known);
    }
    // No longer shared: scaled to our V again, for one player.
    this.m_levels.Release(known, known.id);
    this.m_scaling.Release(known.npc);
  }

  // A proxy we took over (one of our spawned entities) deleted, out of its
  // seat first as a proxy is (Unseat): deleted mounted, a rider kept with
  // its street car was freed under its vehicle's seat (only a deletion
  // after the unmount is proven fine: vehicles.md §13.6). Its corpse leaves
  // what it still holds as a loot bag, as a proxy's does (Remove).
  private func DeleteTaken(known: ref<TandemNpcKnown>) -> Void {
    let body = GameInstance.FindEntityByID(this.m_game, known.id) as GameObject;
    if IsDefined(body) && EntityID.IsDefined(known.seatVehicle) && VehicleComponent.IsMountedToProvidedVehicle(this.m_game, known.id, GameInstance.FindEntityByID(this.m_game, known.seatVehicle) as VehicleObject) {
      TandemVehicles.LeaveSeatSpot(this.m_game, body, known.seatVehicle);
      TandemVehicles.Unseat(this.m_game, body, known.seatVehicle, known.seat);
    }
    if !TandemLoot.LeaveCorpse(this.m_game, known.id) {
      TandemEntities.Delete(known.id);
    }
  }

  // The vehicle carrying our V that our game runs (our car, a ride, the
  // quest car a scene drives; not another player's copy): the one the
  // guests have a copy of, under our player id.
  private func Carrier(player: ref<GameObject>) -> ref<VehicleObject> {
    let car: wref<VehicleObject>;
    if !VehicleComponent.GetVehicle(this.m_game, player, car) || !IsDefined(car) || TandemTransit.IsMetro(this.m_game, player, car) {
      return null;
    }
    let system = GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"TandemSystem") as TandemSystem;
    if !IsDefined(system) || system.CarOwnerOf(car.GetEntityID()) != 0u {
      return null;
    }
    return car;
  }

  // An NPC seated in the vehicle carrying our V (Panam at the wheel, Judy
  // beside us): the guests seat its proxy in their copy. It stays seated
  // there while it sits in that vehicle here, our V in it or not (the copy
  // is parked where we left it, and so is the car here).
  private func ShareSeat(known: ref<TandemNpcKnown>, npc: ref<ScriptedPuppet>, carrier: ref<VehicleObject>) -> Void {
    let none = EntityID.FromHash(0ul);
    let slot = n"None";
    if EntityID.IsDefined(known.seatVehicle) {
      if this.StillSeated(known, npc) {
        return;
      }
      known.seatVehicle = none;
      known.seat = n"None";
      TandemNative.SendNpcSeat(known.npc, 0u, n"None");
      TandemNative.Log(s"npcs: \(known.npc) got out");
    }
    if IsDefined(carrier) && VehicleComponent.IsMountedToProvidedVehicle(this.m_game, known.id, carrier) {
      VehicleComponent.GetMountedSlotName(this.m_game, npc, slot);
      known.seatVehicle = carrier.GetEntityID();
      known.seat = slot;
      known.seatOwner = this.m_you;
      TandemNative.SendNpcSeat(known.npc, this.m_you, slot);
      TandemNative.Log(s"npcs: \(known.npc) sits in \(NameToString(slot)) of our vehicle");
      return;
    }
    // In a world vehicle we share (Traffic.reds): a driver, a passenger, an
    // officer in a police car. Seated in its proxy on the other games.
    let traffic = TandemTraffic.Of(this.m_game);
    let ride: wref<VehicleObject>;
    if IsDefined(traffic) && VehicleComponent.GetVehicle(this.m_game, npc, ride) && IsDefined(ride) {
      let car = traffic.IdOfBody(ride.GetEntityID());
      if car != 0u {
        VehicleComponent.GetMountedSlotName(this.m_game, npc, slot);
        known.seatVehicle = ride.GetEntityID();
        known.seat = slot;
        known.seatOwner = TandemStreet.SeatOwner(car);
        TandemNative.SendNpcSeat(known.npc, known.seatOwner, slot);
        TandemNative.LogDebug(s"npcs: \(known.npc) sits in \(NameToString(slot)) of shared vehicle \(car)");
      }
    }
  }

  // Still in the vehicle its seat was said in: said again when its seat
  // changed, or when the street car's shared id did (the crowd gave the
  // car's entity to another car: npcs::SeatSaidAgain).
  private func StillSeated(known: ref<TandemNpcKnown>, npc: ref<ScriptedPuppet>) -> Bool {
    let was = GameInstance.FindEntityByID(this.m_game, known.seatVehicle) as VehicleObject;
    if !IsDefined(was) || !VehicleComponent.IsMountedToProvidedVehicle(this.m_game, known.id, was) {
      return false;
    }
    let slot = n"None";
    VehicleComponent.GetMountedSlotName(this.m_game, npc, slot);
    let current = this.StreetSeatOwner(known.seatOwner, known.seatVehicle);
    if TandemNpcRules.SeatSaidAgain(Equals(slot, known.seat), known.seatOwner, current) {
      if current != 0u && current != known.seatOwner {
        TandemNative.Log(s"npcs: \(known.npc)'s vehicle is shared as \(TandemStreet.CarOfSeat(current)) now (was \(TandemStreet.CarOfSeat(known.seatOwner))): its seat said again");
        known.seatOwner = current;
      }
      known.seat = slot;
      TandemNative.SendNpcSeat(known.npc, known.seatOwner, slot);
      TandemNative.LogDebug(s"npcs: \(known.npc) moved to \(NameToString(slot))");
    }
    return true;
  }

  // The seat owner a street car's body is shared as now (`sent`: a street
  // seat; 0: not a street seat, or the body not shared under any id).
  private func StreetSeatOwner(sent: Uint32, body: EntityID) -> Uint32 {
    let traffic = TandemTraffic.Of(this.m_game);
    if !TandemStreet.IsStreetSeat(sent) || !IsDefined(traffic) {
      return 0u;
    }
    let car = traffic.IdOfBody(body);
    return car != 0u ? TandemStreet.SeatOwner(car) : 0u;
  }

  // How far this NPC is in noticing each guest's V (its detection meter,
  // 0..1; full once it has detected them), for that guest's stealth meter.
  // Our own V's is our game's own business.
  private func Notice(id: Uint32, npc: ref<ScriptedPuppet>, watched: array<ref<GameObject>>, mask: Int32) -> Void {
    let senses = npc.GetSensesComponent();
    if !IsDefined(senses) {
      return;
    }
    let p = 1u;
    let bit = 1;
    for v in watched {
      if IsDefined(v) && p != this.m_you {
        let level = (mask & bit) != 0 ? 1.0 : (Equals(GameObject.GetAttitudeTowards(npc, v), EAIAttitude.AIA_Hostile) ? ClampF(senses.GetDetection(v.GetEntityID()) / 100.0, 0.0, 1.0) : 0.0);
        if level >= 0.01 {
          ArrayPush(this.m_awareNpcs, id);
          ArrayPush(this.m_awarePlayers, p);
          ArrayPush(this.m_awareLevels, level);
        }
      }
      p += 1u;
      bit *= 2;
    }
  }

  // An NPC of ours against every V here: how far it is in detecting each
  // (0..100), its attitude to each (EAIAttitude: 0 friendly, 1 neutral,
  // 2 hostile) and whether that V sits in a vehicle. The first is our own V.
  private func SenseLine(npc: ref<ScriptedPuppet>, watched: array<ref<GameObject>>) -> String {
    let senses = npc.GetSensesComponent();
    let mounting = GameInstance.GetMountingFacility(this.m_game);
    let line = "";
    let p = 1u;
    for v in watched {
      if IsDefined(v) {
        let detection = IsDefined(senses) ? senses.GetDetection(v.GetEntityID()) : -1.0;
        line += s"\(p == this.m_you ? "our V" : s"player \(p)"): detection \(detection), attitude \(EnumInt(GameObject.GetAttitudeTowards(npc, v))), in a vehicle \(mounting.IsMountedToAnything(v.GetEntityID())); ";
      }
      p += 1u;
    }
    return line;
  }

  // (test) "npc parity": every NPC we run that notices any V or is hostile
  // to one, with SenseLine (twelve at most): the same NPC must be as far
  // with a puppet as with our own V in the same spot. "npc sense player" /
  // "npc sense npc": the puppets' visible object typed as a player's (what
  // V's own is, PlayerPuppet.OnGameAttached, final.reds:40150) or as the
  // donor NPC body's (what it is today): the one thing our game tells the
  // senses about a puppet that differs from a V, to compare with parity.
  public func SenseCommand(command: String, system: ref<TandemSystem>) -> Void {
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    if Equals(command, "npc list") {
      this.ListReport(player);
      return;
    }
    if Equals(command, "npc placed") {
      this.PlacedReport(player);
      return;
    }
    if StrBeginsWith(command, "npc rider ") {
      TandemRiderProbe.Command(this.m_game, this, StrAfterFirst(command, "npc rider "));
      return;
    }
    if Equals(command, "npc riders near") {
      let street = TandemTraffic.Of(this.m_game);
      if IsDefined(street) {
        street.RidersNear(this);
      }
      return;
    }
    if Equals(command, "npc riders") {
      this.RidersReport();
      return;
    }
    let watched = this.Watched(player);
    if StrBeginsWith(command, "npc hide ") {
      this.m_noHide = Equals(command, "npc hide off");
      this.m_fadeAll = Equals(command, "npc hide fade");
      TandemNative.Log(s"npc hide: our own NPCs held back are hidden \(!this.m_noHide), all by the fade \(this.m_fadeAll); \(this.m_hidden) so far, \(this.m_faded) of them faded (armed)");
      return;
    }
    if StrBeginsWith(command, "npc seats ") {
      this.m_noStreetSeats = Equals(command, "npc seats off");
      this.m_noSeatHold = Equals(command, "npc seats nohold");
      this.m_seatsHold = Equals(command, "npc seats hold");
      TandemNative.Log(s"npc seats: proxies seated in shared vehicles \(!this.m_noStreetSeats), mounted \(!this.m_seatsHold)");
      return;
    }
    if StrBeginsWith(command, "npc sense ") {
      let asPlayer = Equals(command, "npc sense player");
      let n = 0;
      let p = 1u;
      for v in watched {
        if IsDefined(v) && p != this.m_you {
          let typed = new VisibleObjectTypeEvent();
          typed.type = asPlayer ? gamedataSenseObjectType.Player : gamedataSenseObjectType.Npc;
          v.QueueEvent(typed);
          n += 1;
        }
        p += 1u;
      }
      TandemNative.Log(s"npc sense: \(n) puppet(s) seen as \(asPlayer ? "a player" : "an NPC") by the senses");
      return;
    }
    let said = 0;
    for known in this.m_known {
      let npc = GameInstance.FindEntityByID(this.m_game, known.id) as ScriptedPuppet;
      if IsDefined(npc) && said < 12 && !npc.IsDead() {
        let senses = npc.GetSensesComponent();
        let notices = false;
        for v in watched {
          if IsDefined(v) && ((IsDefined(senses) && senses.GetDetection(v.GetEntityID()) > 0.0) || Equals(GameObject.GetAttitudeTowards(npc, v), EAIAttitude.AIA_Hostile)) {
            notices = true;
          }
        }
        if notices {
          TandemNative.Log(s"npc parity: npc \(known.npc) \(TandemNames.Of(npc.GetRecordID())): \(this.SenseLine(npc, watched))");
          said += 1;
        }
      }
    }
    TandemNative.Log(s"npc parity: \(said) NPC(s) of ours notice a V or are hostile to one");
  }

  // (test: `npc riders`, scenario pair-riders-seated) the living proxies
  // whose owner says they sit in a vehicle: how many are seen here standing,
  // not in a seat, in it without the stance that sits, or upright in it by
  // its bones (in our view: npcs::ReadHips).
  private func RidersReport() -> Void {
    let said = 0;
    let away = 0;
    let sits = 0;
    let fights = 0;
    let standing = "";
    let count = 0;
    let kept = 0;
    for proxy in this.m_proxies {
      let body = this.ProxyBody(proxy.id) as ScriptedPuppet;
      if IsDefined(body) && proxy.seatOwner != 0u && !proxy.dead && !proxy.down {
        said += 1;
        let states = body.GetStatesComponent();
        let stance = IsDefined(states) ? states.GetCurrentStanceState() : gamedataNPCStanceState.Stand;
        let bones = TandemNpcs.Bones(body);
        let upright = TandemNpcRules.ReadHips(bones.W > 0.0, bones.X) == 2;
        if TandemVisibility.IsAway(body) {
          away += 1;
          kept += EntityID.IsDefined(proxy.seatedIn) && upright ? 1 : 0;
        } else if upright && !this.m_anims.Fights(proxy.npc) && TandemSight.Seen(this.m_game, body, 1.0, 0.8) {
          // (By its bones, whatever its stance says.)
          count += 1;
          standing += s" \(proxy.npc)";
        } else if VehicleComponent.IsMountedToVehicle(this.m_game, body) && (Equals(stance, gamedataNPCStanceState.Vehicle) || Equals(stance, gamedataNPCStanceState.VehicleWindow)) {
          sits += 1;
        } else if this.m_anims.Fights(proxy.npc) {
          fights += 1;
        } else {
          count += 1;
          standing += s" \(proxy.npc)";
        }
      }
    }
    TandemNative.Log(s"npc riders: \(said) said to sit: \(sits) seen seated, \(away) out of sight (\(kept) upright in their seat), \(fights) fighting unseated, \(count) seen standing\(standing)");
  }

  // (test: `npc riders near`) Who its owner says sits in this street car, as our
  // V sees it: 2 somebody is there, 1 told and nobody is seen (`why`), 0 nobody told.
  // script logic: a test's reading of one rider's state, in words
  public func SeenIn(car: Uint32, body: ref<GameObject>, out why: String) -> Int32 {
    let best = 0;
    for proxy in this.m_proxies {
      if proxy.seatOwner == TandemStreet.SeatOwner(car) && !proxy.dead {
        let rider = this.ProxyBody(proxy.id) as GameObject;
        let off = IsDefined(rider) ? Vector4.Distance(rider.GetWorldPosition(), body.GetWorldPosition()) : -1.0;
        let state = !IsDefined(rider) ? "no body" : proxy.seatChanged || !EntityID.IsDefined(proxy.seatedIn) ? "no seat yet" : proxy.seatWaits ? "waits for its pose" : rider.tandemMeshesHidden ? "hidden" : off > 4.0 ? s"\(off) m from its car" : "";
        if Equals(state, "") {
          return 2;
        }
        best = 1;
        why += s" \(proxy.npc) \(state)";
      }
    }
    return best;
  }

  // (test: `npc list`, tools/npc-compare.py) every NPC our game has within
  // 200 m of our V: the ones we run and share, the proxies of the others'
  // (with a body or not), what the others share that we show no proxy of,
  // and our own we do not share, with why and whether they are in sight.
  private func ListReport(player: ref<PlayerPuppet>) -> Void {
    let here = player.GetWorldPosition();
    TandemNative.Log(s"npc list: our V at \(here.X) \(here.Y) \(here.Z)");
    let ours = 0;
    for known in this.m_known {
      let body = GameInstance.FindEntityByID(this.m_game, known.id) as ScriptedPuppet;
      if IsDefined(body) {
        let at = body.GetWorldPosition();
        TandemNative.Log(s"npc list: \(known.npc) ours \(TandemNames.Of(known.record)) at \(at.X) \(at.Y) \(at.Z) \(known.dead ? "dead" : known.down ? "down" : "alive") \(this.m_anims.ActivityOf(body))");
      } else {
        TandemNative.Log(s"npc list: \(known.npc) ours \(TandemNames.Of(known.record)) no body");
      }
      ours += 1;
    }
    let proxies = 0;
    for proxy in this.m_proxies {
      let body = this.ProxyBody(proxy.id) as ScriptedPuppet;
      if IsDefined(body) {
        let at = body.GetWorldPosition();
        let state = proxy.dead ? "dead" : proxy.down ? "down" : proxy.seatWaits ? (this.m_seatsHold || this.m_guardOff ? "held" : "waits") : proxy.ready ? "alive" : "loading";
        TandemNative.Log(s"npc list: \(proxy.npc) proxy \(TandemNames.Of(proxy.record)) at \(at.X) \(at.Y) \(at.Z) \(state)\(proxy.native ? " native" : "") \(this.m_anims.ProxyActivity(proxy.npc, body))");
      } else {
        TandemNative.Log(s"npc list: \(proxy.npc) proxy \(TandemNames.Of(proxy.record)) no body (\(proxy.seenAt > 0.0 ? "lost" : "spawning"))");
      }
      proxies += 1;
    }
    let unshown = 0;
    let shared = TandemSync.SharedNpcs();
    for npc in shared {
      if !IsDefined(this.FindProxy(npc.npc)) && !IsDefined(this.FindNpc(npc.npc)) {
        let since = this.MissingSince(npc.npc, this.m_now);
        TandemNative.Log(s"npc list: \(npc.npc) shared \(TandemNames.Of(npc.record)) at \(npc.x) \(npc.y) \(npc.z) no proxy (\(this.m_now - since) s)");
        unshown += 1;
      }
    }
    let own = 0;
    let inSight = 0;
    let around = player.GetNPCsAroundObject(200.0);
    for npc in around {
      let id = npc.GetEntityID();
      if this.ListOwn(npc, here, true) {
        own += 1;
        if !ArrayContains(this.m_hiddenIds, id) {
          inSight += 1;
        }
      }
    }
    // And those that came into our world that the targeting query lacks
    // (RefreshUnlisted's list: the crowd among them is never looked at).
    for id in this.m_attachedIds {
      let npc = GameInstance.FindEntityByID(this.m_game, id) as NPCPuppet;
      if IsDefined(npc) && !ArrayContains(around, npc) && Vector4.Distance(npc.GetWorldPosition(), here) <= 200.0 && this.ListOwn(npc, here, false) {
        own += 1;
        if !ArrayContains(this.m_hiddenIds, id) {
          inSight += 1;
        }
      }
    }
    TandemNative.Log(s"npc list: \(ours) ours, \(proxies) proxies, \(unshown) shared without a proxy, \(own) own unshared (\(inSight) in sight) within 200 m; in sight within 50 m since the start: \(this.m_popIn) came, \(this.m_popOut) went, \(this.m_popWaited) of ours held back later for it; \(this.m_strays) proxies put back where their owner says");
    this.ListTestBodies(around);
  }

  // (test: `npc placed`, tools/scenarios/pair-placed-members.sh) the placed
  // NPCs our game has (regions.md §3, community entries): the ones we run by
  // their entry and the member id we announced, the proxies by the member
  // id their owner gave, our own unshared ones within 150 m of our V by
  // their entry, hidden (a twin's, kept out) or shown. A line each:
  // `npc placed: ours|proxy|own N RECORD entry HEX member HEX at X Y Z STATE`
  // (`-` for what that kind has not; own's N is 0).
  private func PlacedReport(player: ref<PlayerPuppet>) -> Void {
    let ours = 0;
    for known in this.m_known {
      let body = GameInstance.FindEntityByID(this.m_game, known.id) as ScriptedPuppet;
      if EntityID.IsDefined(known.placed) && IsDefined(body) {
        let at = body.GetWorldPosition();
        TandemNative.Log(s"npc placed: ours \(known.npc) \(TandemNames.Of(known.record)) entry \(TandemNative.EntityHex(TandemPlaced.IdOf(body))) member \(TandemNative.EntityHex(known.placed)) at \(at.X) \(at.Y) \(at.Z) \(known.dead ? "dead" : "alive")");
        ours += 1;
      }
    }
    let proxies = 0;
    for proxy in this.m_proxies {
      let member = TandemRegions.PlacedOf(proxy.npc);
      let body = this.ProxyBody(proxy.id);
      if EntityID.IsDefined(member) && IsDefined(body) {
        let at = body.GetWorldPosition();
        TandemNative.Log(s"npc placed: proxy \(proxy.npc) \(TandemNames.Of(proxy.record)) entry - member \(TandemNative.EntityHex(member)) at \(at.X) \(at.Y) \(at.Z) \(proxy.dead ? "dead" : "alive")");
        proxies += 1;
      }
    }
    let own = 0;
    let around = player.GetNPCsAroundObject(150.0);
    for npc in around {
      let id = npc.GetEntityID();
      let entry = TandemPlaced.IdOf(npc);
      if EntityID.IsDefined(entry) && !this.IsPuppet(id) && !this.IsProxyEntity(id) && !IsDefined(this.Find(id)) {
        let at = npc.GetWorldPosition();
        let state = npc.IsDead() ? "dead" : ArrayContains(this.m_hiddenIds, id) ? "hidden" : "shown";
        TandemNative.Log(s"npc placed: own 0 \(TandemNames.Of(npc.GetRecordID())) entry \(TandemNative.EntityHex(entry)) member - at \(at.X) \(at.Y) \(at.Z) \(state)");
        own += 1;
      }
    }
    TandemNative.Log(s"npc placed: \(ours) ours, \(proxies) proxies, \(own) own unshared within 150 m");
  }

  // (test: `npc list`) one of our own we do not share, with why, whether it
  // is drawn and its entity (tools/npc-compare.py follows it from list to
  // list): `listed` whether the targeting query the rounds read has it.
  // False when it is ours, a proxy or a remote V's puppet.
  // script logic: a test report's reasons, read by tools/npc-compare.py.
  private func ListOwn(npc: ref<NPCPuppet>, here: Vector4, listed: Bool) -> Bool {
    let id = npc.GetEntityID();
    if this.IsPuppet(id) || this.IsProxyEntity(id) || IsDefined(this.Find(id)) {
      return false;
    }
    let at = npc.GetWorldPosition();
    let hidden = ArrayContains(this.m_hiddenIds, id);
    let fresh = ArrayFindFirst(this.m_freshIds, id);
    let unplaced = false;
    let by = TandemRegionRules.CoveredBy(at, TandemRegionRules.Share(), unplaced);
    let why = "budget or cap";
    if hidden {
      why = ArrayContains(this.m_fadedIds, id) ? "held back, faded" : "held back";
    } else if fresh >= 0 {
      let seen = TandemSight.Seen(this.m_game, npc, 1.8, 0.5);
      why = s"held back soon, \(seen ? "in sight" : "out of sight") \(this.m_now - this.m_freshAt[fresh]) s";
    } else if npc.IsDead() {
      why = "dead";
    } else if TandemLedger.IsBody(id) {
      why = "a session body";
    } else if this.OnMetro() {
      why = "metro";
    } else if Vector4.Distance(at, here) > TandemNpcs.Range() {
      why = "beyond the share range";
    } else if this.RidesUnshared(npc) {
      why = "rides an unshared vehicle";
    } else if !listed {
      why = npc.IsCrowd() ? "unlisted crowd" : "unlisted";
    } else if unplaced {
      why = "unplaced";
    }
    let cover = by != 0u ? s", covered by \(by)" : "";
    TandemNative.Log(s"npc list: own \(TandemNames.Of(npc.GetRecordID())) at \(at.X) \(at.Y) \(at.Z) unshared (\(why)\(cover)) \(hidden ? "hidden" : "shown") entity \(EntityID.ToDebugStringDecimal(id))\(npc.IsCrowd() ? " crowd" : "")");
    return true;
  }

  // (test) The bodies a test spawned (tag Tandem.Test: `device crowd`) that
  // are none of the above: not ours, and not found by the targeting query
  // the round and this list ask (GetNPCsAroundObject). A crowd of two had
  // one listed and one never seen, nothing saying where the other went
  // (pair-device-distract 2026-12-21).
  private func ListTestBodies(around: array<ref<NPCPuppet>>) -> Void {
    let entities = GameInstance.GetDynamicEntitySystem();
    let ids = entities.GetTaggedIDs(n"Tandem.Test");
    for id in ids {
      let npc = entities.GetEntity(id) as NPCPuppet;
      let listed = IsDefined(npc) && ArrayContains(around, npc);
      if !listed && !IsDefined(this.Find(id)) {
        let at = IsDefined(npc) ? npc.GetWorldPosition() : Vector4(0.0, 0.0, 0.0, 0.0);
        let spot = IsDefined(npc) ? s"at \(at.X) \(at.Y) \(at.Z), dead \(npc.IsDead()), attached \(npc.IsAttached())" : s"no NPC body (spawned \(entities.IsSpawned(id)), managed \(entities.IsManaged(id)))";
        TandemNative.Log(s"npc list: test body \(EntityID.ToDebugStringDecimal(id)) not in the targeting query: \(spot)");
      }
    }
  }

  private func IsPuppet(id: EntityID) -> Bool {
    let system = GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"TandemSystem") as TandemSystem;
    return IsDefined(system) && system.PlayerOfPuppet(id) != 0u;
  }

  // Every V in our world, by player id: ours (m_you) and the remote
  // players' puppets. Index i is player i + 1.
  private func Watched(player: ref<GameObject>) -> array<ref<GameObject>> {
    let out: array<ref<GameObject>>;
    let p = 1u;
    while p <= 8u {
      ArrayPush(out, p == this.m_you ? player : TandemNpcs.PuppetOf(this.m_game, p));
      p += 1u;
    }
    return out;
  }

  // Its senses trace every target, a remote V's puppet too, as far from our
  // V as it fights a puppet or stands near one (combat::PuppetSightTick):
  // farther than their tick distance from the local V the engine traces
  // the local V alone (research §13.232). Vanilla's own lever, a camera's
  // that must see NPCs (SurveillanceCamera, SetTickDistanceOverride).
  private func KeepSight(npc: ref<NPCPuppet>, known: ref<TandemNpcKnown>, watched: array<ref<GameObject>>, player: ref<PlayerPuppet>) -> Void {
    let at = npc.GetWorldPosition();
    let hostile = false;
    let nearest = 100000.0;
    let p = 1u;
    for v in watched {
      if p != this.m_you && IsDefined(v) {
        hostile = hostile || Equals(GameObject.GetAttitudeTowards(npc, v), EAIAttitude.AIA_Hostile);
        nearest = MinF(nearest, Vector4.Distance(at, v.GetWorldPosition()));
      }
      p += 1u;
    }
    let tick = TandemCombatRules.PuppetSightTick(!npc.IsDead(), hostile, nearest, Vector4.Distance(at, player.GetWorldPosition()));
    let senses = npc.GetSensesComponent();
    if tick == known.sightTick || !IsDefined(senses) {
      return;
    }
    // False: the component has no sensor (research §13.232, +0x120).
    let took = senses.SetTickDistanceOverride(tick > 0.0 ? tick : -1.0);
    TandemNative.LogDebug(s"senses: our npc \(known.npc) \(TandemNames.Of(npc.GetRecordID())) traces every target to \(tick) m from our V (was \(known.sightTick); hostile to a puppet \(hostile), nearest puppet \(nearest) m; sensor \(took), senses on \(senses.IsEnabled()), crowd \(npc.IsCrowd()))");
    known.sightTick = tick;
  }

  // Which Vs this NPC has detected (bit player - 1): each player is seen,
  // or not, on their own (docs/architecture/stealth.md, each player is detected on their
  // own). Full detection meter, or in combat with them as a hostile threat
  // (NPCPuppet.IsInCombatWithTarget: what keeps a V in combat once the NPC
  // has lost sight of them and searches). A guest enters and leaves combat
  // on this (Stealth.reds).
  private func Detected(npc: ref<ScriptedPuppet>, watched: array<ref<GameObject>>) -> Int32 {
    let mask = 0;
    let senses = npc.GetSensesComponent();
    let bit = 1;
    for v in watched {
      // Only an NPC hostile to that V: the senses fill their meter for any
      // NPC body they see, a puppet's too, whatever the attitude (a
      // neutral homeless man had a guest's puppet at 100 and the host's V
      // at 0, both on foot beside him, and the guest went into combat:
      // 2026-11-22); for a V the game counts it for the hostile alone.
      if IsDefined(v) && ((IsDefined(senses) && senses.GetDetection(v.GetEntityID()) >= 100.0 && Equals(GameObject.GetAttitudeTowards(npc, v), EAIAttitude.AIA_Hostile)) || NPCPuppet.IsInCombatWithTarget(npc, v)) {
        mask += bit;
      }
      bit *= 2;
    }
    return mask;
  }

  // Host: a player acted on this NPC (Takedowns.reds): its killer if it
  // dies within KillerOf's time and the game names no V.
  public func NoteActor(npc: Uint32, player: Uint32) -> Void {
    let known = this.FindNpc(npc);
    if IsDefined(known) {
      known.lastHitBy = player;
      known.lastHitAt = this.m_now;
    }
  }

  // The player whose hit killed it (npcs::KillerOf): the V the game names
  // (a guest whose hit came after our V's when it names ours), else the
  // latest hit of the last 8 s, a guest's or our V's, else none.
  private func KillerOf(body: ref<ScriptedPuppet>, known: ref<TandemNpcKnown>, player: ref<GameObject>) -> Uint32 {
    let killer = body.GetKiller() as GameObject;
    let ours = IsDefined(killer) && killer == player;
    let named = 0u;
    if IsDefined(killer) && !ours {
      let system = GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"TandemSystem") as TandemSystem;
      named = IsDefined(system) ? system.PlayerOfPuppet(killer.GetEntityID()) : 0u;
    }
    let ownAgo = known.lastOwnHitAt > 0.0 ? this.m_now - known.lastOwnHitAt : -1.0;
    return TandemNpcRules.KillerOf(named, ours, this.m_you, known.lastHitBy, this.m_now - known.lastHitAt, ownAgo);
  }

  // The player whose hit left it defeated (vanilla names a killer only on a
  // death, NPCPuppet.OnDeath): the latest hit of the last 8 s, a guest's
  // or our V's, as KillerOf; 0 when none (a car, a fall).
  private func DefeatedBy(known: ref<TandemNpcKnown>) -> Uint32 {
    let ownAgo = known.lastOwnHitAt > 0.0 ? this.m_now - known.lastOwnHitAt : -1.0;
    return TandemNpcRules.KillerOf(0u, false, this.m_you, known.lastHitBy, this.m_now - known.lastHitAt, ownAgo);
  }

  // The defeat's reward is its player's game's: vanilla pays a defeat's
  // killer only when it is the game's own V (RewardKiller), so another V's
  // is said (NpcDefeat) and paid there; our own hits on it are our assist.
  // Ours is said too: the others' assists are paid on their games.
  private func CreditDefeat(known: ref<TandemNpcKnown>, by: Uint32) -> Void {
    if by == 0u {
      return;
    }
    TandemFight.SendNpcDefeat(known.npc, by);
    if by != this.m_you {
      this.PayAssist(GetPlayer(this.m_game), known.id);
      TandemAssists.Fell(this.m_game, GameInstance.FindEntityByID(this.m_game, known.id) as NPCPuppet, known.npc, by, false);
      TandemNative.Log(s"npcs: \(known.npc)'s defeat is player \(by)'s: said, our assist paid");
    }
  }

  // Status effects other players' hits put on our NPCs (new ones come with
  // the NPC events, in Follow). Their hits themselves are strikes:
  // Outcomes.reds.
  private func TakeHits() -> Void {
    // Effects that waited for their player's puppet.
    let waiting = this.m_pendingEffects;
    let since = this.m_pendingSince;
    ArrayClear(this.m_pendingEffects);
    ArrayClear(this.m_pendingSince);
    let i = 0;
    while i < ArraySize(waiting) {
      if !this.ApplyEffect(waiting[i]) {
        if TandemNpcRules.EffectWaits(since[i], this.m_now) {
          ArrayPush(this.m_pendingEffects, waiting[i]);
          ArrayPush(this.m_pendingSince, since[i]);
        } else {
          TandemNative.Log(s"npcs: player \(waiting[i].player)'s effect on \(waiting[i].npc) dropped (no puppet)");
        }
      }
      i += 1;
    }
  }

  // A status effect a guest's hit put on our NPC: its behaviour here (stun,
  // panic, burning), from the guest's puppet, whose damage ticks we leave
  // to the guest (Combat.reds). False: their puppet is not here yet. The
  // Relic's marks act on the dead (Outcomes.reds IsRelicMark); a second
  // chance's memory wipe is a request (Reactions.reds DodgedOutOfSight).
  // script logic: a chain of guards, each another rule's answer (core's
  // EffectDropped, the scene's and the duel's refusals, the dodge's), around
  // one engine call
  private func ApplyEffect(event: TandemNpcEvent) -> Bool {
    let known = this.FindNpc(event.npc);
    let body = IsDefined(known) ? GameInstance.FindEntityByID(this.m_game, known.id) as ScriptedPuppet : null;
    // Nothing left to apply it to; a guest's own XP marker (an older build
    // sent them): not ours to wear; an effect our game lacks (a mod's; said
    // on screen): none (npcs::EffectDropped).
    if !IsDefined(body) || TandemNpcRules.EffectDropped(body.IsDead(), TandemOutcomes.IsRelicMark(event.record), TandemCombat.IsOwnMarker(event.record), TDBID.IsValid(event.record)) {
      return true;
    }
    let harms = TweakDBInterface.GetStatusEffectRecord(event.record);
    if IsDefined(harms) && TandemNpcRules.EffectIsHit(harms.GameplayTagsContains(n"Debuff"), harms.GameplayTagsContains(n"CovertQuickhacked")) && TandemOutcomes.IsChild(body) {
      TandemNative.LogDebug(s"npcs: player \(event.player)'s effect \(TandemNames.Of(event.record)) on \(event.npc) dropped: a child");
      return true;
    }
    // Put by another game's NPC, device or vehicle (flags 4, 8, 16).
    if (event.flags & 28) != 0 {
      this.ApplyStrikersEffect(event, body);
      return true;
    }
    // A guest's quickhack landing on an actor of our V's scene, during it:
    // refused like its upload (Hacks.reds, Restrictions.reds' backstop).
    let record = TweakDBInterface.GetStatusEffectRecord(event.record);
    if IsDefined(record) && record.GameplayTagsContains(n"Quickhack")
      && TandemHacks.SceneRefuses(this.m_game, body, event.npc, event.player, event.record) {
      return true;
    }
    // A fist fight's opponent takes nothing from a V that is not in the
    // fight: its hits are dropped (Contests.reds), and so is an effect of
    // its quickhack (a watcher's System Collapse ended the duel).
    let contests = TandemContests.Of(this.m_game);
    if IsDefined(contests) && contests.Refuses(body, event.npc, event.player, this.m_you) {
      contests.Dropped(event.npc, event.player, this.m_you);
      return true;
    }
    let instigator = TandemNpcs.PuppetOf(this.m_game, event.player);
    if !IsDefined(instigator) {
      return false;
    }
    if event.record == t"BaseStatusEffect.MemoryWipeOnDodge" && !TandemReactions.DodgedOutOfSight(body, instigator, event.npc, event.player) {
      return true;
    }
    StatusEffectHelper.ApplyStatusEffect(body, event.record, instigator.GetEntityID());
    // A harmful one is that player's hit for the kill (Detonate Grenade's
    // own grenade names the NPC itself its killer: KillerOf's last hit).
    if IsDefined(record) && TandemNpcRules.EffectIsHit(record.GameplayTagsContains(n"Debuff"), record.GameplayTagsContains(n"CovertQuickhacked")) {
      this.NoteHitBy(event.npc, event.player);
    }
    // What the effect met: a crowd NPC in fear took System Collapse four
    // times and never fell (hacks-ultimate, 2026-11-30); whether the effect
    // held says if our game refused it or its behaviour never ran.
    TandemNative.LogDebug(s"npcs: \(event.npc) gets \(TandemNames.Of(event.record)) from player \(event.player) (crowd \(body.IsCrowd()), state \(EnumInt(body.GetHighLevelStateFromBlackboard())), on it \(StatusEffectSystem.ObjectHasStatusEffect(body, event.record)))");
    return true;
  }

  // A status effect another game's NPC, device or vehicle put on our NPC
  // (its proxy there: combat.md, "Hits between NPCs"): put on it from our
  // body of that striker (Outcomes.reds StrikerBody; a vehicle's from our
  // copy of it, its instigator there too, never its driver: a proxy's ticks
  // deal nothing here, and that game reports none), or from nobody when we
  // have none
  // (it does not wait: no puppet comes for it). Its damage ticks are that
  // game's (they come as its strikes; ours from a proxy deal nothing, a
  // device's or a vehicle's copy's are ours and none come). So an NPC's
  // damage over time (tag DoT) with no body of that NPC here is not put on
  // ours: from nobody its ticks would hurt it here as well. A fist fight's
  // opponent takes none, as it takes no NPC's strike.
  private func ApplyStrikersEffect(event: TandemNpcEvent, body: ref<ScriptedPuppet>) -> Void {
    if TandemContests.InFight(body) {
      return;
    }
    let by = (event.flags & 4) != 0 ? 1024 : 0;
    by = by | ((event.flags & 8) != 0 ? 2048 : 0) | ((event.flags & 16) != 0 ? 4096 : 0);
    let from = (by & 4096) != 0 ? TandemOutcomes.SourceBody(this.m_game, by, event.source) : TandemOutcomes.StrikerBody(this.m_game, this, by, event.attacker, event.source);
    let record = TweakDBInterface.GetStatusEffectRecord(event.record);
    if !TandemCombatRules.PutsStrikersEffect(by, IsDefined(from), IsDefined(record) && record.GameplayTagsContains(n"DoT")) {
      TandemNative.Log(s"npcs: \(event.npc)'s \(TandemNames.Of(event.record)) from player \(event.player)'s npc \(event.attacker) not put on it: no body of that npc here, and its ticks come as that game's strikes");
      return;
    }
    let instigator = IsDefined(from) ? from.GetEntityID() : EntityID();
    StatusEffectHelper.ApplyStatusEffect(body, event.record, instigator);
    TandemNative.Log(s"npcs: \(event.npc) gets \(TandemNames.Of(event.record)) from player \(event.player)'s \((by & 2048) != 0 ? "device" : (by & 4096) != 0 ? "vehicle" : "npc") \((by & 1024) != 0 ? Cast<Uint64>(event.attacker) : event.source)\(IsDefined(from) ? "" : " (no body of it here)")");
  }

  // Our game cannot kill this NPC now: god mode (a quest's immortality or
  // invulnerability: GetImmortality, final.reds:87656) or its IsInvulnerable
  // stat (as the weak spots read it, final.reds:306570). Its health floors
  // or stays, so a guest's hit that takes the last of its proxy's is none.
  public static func Protected(npc: ref<ScriptedPuppet>) -> Bool {
    let mode = gameGodModeType.Mortal;
    if GetImmortality(npc, mode) {
      return true;
    }
    return GameInstance.GetStatsSystem(npc.GetGame()).GetStatValue(Cast<StatsObjectID>(npc.GetEntityID()), gamedataStatType.IsInvulnerable) > 0.0;
  }

  // A remote player's puppet (the instigator of their hits).
  public static func PuppetOf(game: GameInstance, player: Uint32) -> ref<GameObject> {
    let system = GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemSystem") as TandemSystem;
    return IsDefined(system) ? system.PuppetOf(player) : null;
  }

  private func FindNpc(npc: Uint32) -> ref<TandemNpcKnown> {
    for known in this.m_known {
      if known.npc == npc {
        return known;
      }
    }
    return null;
  }

  private func Find(id: EntityID) -> ref<TandemNpcKnown> {
    for known in this.m_known {
      if known.id == id {
        return known;
      }
    }
    return null;
  }

  private func Follow(now: Float) -> Void {
    this.FollowEvents(now);
    this.MergeTwins(now);
    this.m_seatBid = null;
    this.m_seatBidMetres = -1.0;
    // Brain off and our controller on, as soon as each proxy exists; its
    // seat from its body's coming, before our controller (npcs::FollowsSeat).
    let mounting = GameInstance.GetMountingFacility(this.m_game);
    let spots = GameInstance.GetWorkspotSystem(this.m_game);
    for proxy in this.m_proxies {
      if IsDefined(proxy.lookToken) {
        this.CheckLook(proxy);
      }
      let ready = proxy.ready;
      if !ready {
        this.Ready(proxy, now);
      }
      // (Nearly all are on foot, no seat said, left or kept: FollowSeat
      // finds nothing to do for them.)
      let seats = proxy.seatChanged || proxy.seatWaits || proxy.reattachAt > 0.0 || EntityID.IsDefined(proxy.seatedIn);
      if seats && TandemNpcRules.FollowsSeat(ready, proxy.dead, proxy.down, proxy.seenAt > 0.0) {
        this.FollowSeat(proxy, now);
      }
      if ready && !proxy.dead {
        this.KeepController(proxy, now);
      }
      this.HoldBody(proxy, mounting, spots);
    }
    if IsDefined(this.m_seatBid) {
      this.SeatNow(this.m_seatBid, now);
      this.m_seatBid = null;
    }
    this.ProcessLeaving(now);
    this.m_anims.Follow(now, this.m_you);
  }

  private func FollowEvents(now: Float) -> Void {
    let events = this.m_waiting;
    ArrayClear(this.m_waiting);
    for event in TandemNative.TakeNpcEvents() {
      ArrayPush(events, event);
    }
    let waiting: array<Uint32>;
    for event in events {
      if ArrayContains(waiting, event.npc) {
        ArrayPush(this.m_waiting, event);
      } else if event.kind == 1 && this.StandInWaits(event.npc, event.record, Vector4(event.x, event.y, event.z, 1.0)) {
        ArrayPush(waiting, event.npc);
        ArrayPush(this.m_waiting, event);
      } else {
        this.FollowEvent(event, now);
      }
    }
  }

  private func StandInWaits(npc: Uint32, record: TweakDBID, at: Vector4) -> Bool {
    return !IsDefined(this.FindProxy(npc)) && TandemNpcRules.StandInWaits(this.m_stands.Standing(record, at));
  }

  // One event of the NPCs another game runs, by its kind.
  private func FollowEvent(event: TandemNpcEvent, now: Float) -> Void {
    if event.kind == 5 {
      // On an NPC we run: another player's hit put a status effect on it.
      if !this.ApplyEffect(event) {
        ArrayPush(this.m_pendingEffects, event);
        ArrayPush(this.m_pendingSince, this.m_now);
      }
    } else if event.kind == 4 {
      this.FollowHealth(event, now);
    } else if event.kind == 6 {
      this.SeatSaid(this.FindProxy(event.npc), event, now);
      // One waiting for its car: in another seat now; out of it (got out,
      // or the car dropped: player 0), on foot, spawned by the check once
      // within our range, no fallback (PutOff).
      let carried = ArrayFindFirst(this.m_carriedIds, event.npc);
      if carried >= 0 && event.player != 0u {
        this.m_carriedOwners[carried] = event.player;
        this.m_carriedSlots[carried] = event.appearance;
      } else if carried >= 0 {
        this.ForgetCarried(carried);
        this.PutOff(event.npc);
      }
    } else if event.kind == 1 {
      this.FollowSpawn(event, now);
    } else if event.kind == 2 {
      this.FollowGone(event);
    }
  }

  // A seat its owner says, or out of one: for FollowSeat. A late one's wait
  // starts anew.
  private func SeatSaid(proxy: ref<TandemNpcProxy>, event: TandemNpcEvent, now: Float) -> Void {
    if !IsDefined(proxy) {
      return;
    }
    proxy.seatOwner = event.player;
    proxy.seatSlot = event.appearance;
    proxy.seatChanged = true;
    proxy.seatRetryAt = 0.0;
    if proxy.seatLate {
      proxy.seatLate = false;
      proxy.seatWaitAt = now;
      proxy.seatNoCarAt = now;
    }
  }

  // Its owner's health on the proxy.
  private func FollowHealth(event: TandemNpcEvent, now: Float) -> Void {
    let proxy = this.FindProxy(event.npc);
    if IsDefined(proxy) {
      proxy.health = event.amount;
      proxy.protect = (event.flags & 1) != 0;
      this.ApplyHealth(proxy);
      this.FollowDefeat(proxy, (event.flags & 2) != 0);
    }
  }

  // A body of before our own save's load, shown again to our new world
  // (flags 128, events::HostNpcGone::retold): it lies there emptied.
  private func NoteRetold(event: TandemNpcEvent) -> Void {
    let proxy = this.FindProxy(event.npc);
    if (event.flags & 128) != 0 && IsDefined(proxy) {
      proxy.retold = true;
      TandemNative.Log(s"npcs: proxy \(event.npc) lay \(event.reason == 1 ? "dead" : "knocked out") before our load: shown again");
    }
  }

  // Gone: died (reason 1), knocked out (3), or no longer shared.
  private func FollowGone(event: TandemNpcEvent) -> Void {
    if event.reason == 1 {
      this.NoteRetold(event);
      // flags bit 0, kGoneNoPool: its owner's spreads no blood pool.
      this.Die(event.npc, event.player, (event.flags & 1) == 0);
    } else if event.reason == 3 {
      this.NoteRetold(event);
      this.KnockOut(event.npc, event.player);
    } else {
      this.Remove(event.npc);
    }
  }

  // A spawn announced. Never two proxies of one NPC (a spawn after the checks
  // put it back already).
  private func FollowSpawn(event: TandemNpcEvent, now: Float) -> Void {
    let at = Vector4(event.x, event.y, event.z, 1.0);
    let player = GetPlayer(this.m_game);
    let distance = 0.0;
    if IsDefined(player) {
      distance = Vector4.Distance(player.GetWorldPosition(), at);
    }
    // One handed to us before this came, which we could not take: gone.
    if this.m_stands.WasRefused(event.npc) {
      return;
    }
    // 1: one we run (handed over to us before its announcement came). 2:
    // too far to show (beyond 250 m of our V: an NPC at the edge of a linked
    // V's area, or we just joined): put off, the checks spawn it once it is
    // within range, as no fallback.
    let spawn = TandemNpcRules.SpawnFor(IsDefined(this.FindProxy(event.npc)), IsDefined(this.FindNpc(event.npc)), IsDefined(player), distance);
    if spawn == 0 {
      this.Relook(event.npc, event.appearance);
    } else if spawn == 2 {
      this.PutOff(event.npc);
    } else if spawn == 3 {
      // Its owner as the session has it; until it says, the game that
      // announced it (the top bits of its id).
      let owner = TandemNpcRules.OwnerOr(TandemRegions.OwnerOf(event.npc), event.npc);
      // Its twin among our own NPCs gives way (MergeTwins, below).
      if TandemNpcRules.WatchTwin(TandemRegionRules.Outranks(owner, this.m_you), ArraySize(this.m_twins)) {
        this.WatchTwin(event.npc, owner, event.record, at);
      }
      this.SpawnProxy(event.npc, event.record, event.appearance, at, Quaternion(event.i, event.j, event.k, event.r), event.source);
    }
  }

  // A spawn of one we show already: its owner's game gave it a new look (a
  // boss's stage; a look its behaviour set, which a proxy's brain, off,
  // never does): our copy changes to it, unless it wears it already (the
  // same component changed it here). Otherwise a resync: nothing to do.
  private func Relook(npc: Uint32, look: CName) -> Void {
    let proxy = this.FindProxy(npc);
    if !IsDefined(proxy) || !IsNameValid(look) || Equals(proxy.appearance, look) {
      TandemNative.Log(s"consistency: spawn of npc \(npc) ignored, its proxy exists");
      return;
    }
    let body = this.ProxyBody(proxy.id);
    TandemNative.Log(s"npcs: proxy \(proxy.npc) now wears \(NameToString(look)) (was \(NameToString(proxy.appearance))), as its owner says");
    proxy.appearance = look;
    proxy.variant = 0ul;
    if IsDefined(body) && NotEquals(body.GetCurrentAppearanceName(), look) {
      body.ScheduleAppearanceChange(look);
    }
  }

  // A proxy not ready yet: once its body exists, its brain off, its level,
  // scale, health and poise; once the body has had two seconds to load, our
  // controller.
  private func Ready(proxy: ref<TandemNpcProxy>, now: Float) -> Void {
    let npc = this.ProxyBody(proxy.id) as ScriptedPuppet;
    if IsDefined(npc) && proxy.seenAt <= 0.0 {
      proxy.seenAt = now;
      // In sight: faded in rather than popped in.
      if TandemSight.Seen(this.m_game, npc, 1.8, 0.5) {
        this.m_popIn += 1;
        TandemVisibility.Fade(this.m_game, npc, false, 0.0);
        TandemVisibility.Fade(this.m_game, npc, true, 0.6);
      }
      // Brain off at once: a proxy never acts on its own.
      TandemProxies.Pacify(npc);
      // The host's NPC's level and scale first: its health is a share
      // of the maximum they give.
      this.m_levels.Proxy(proxy, npc, this.m_scaling.HealthFactor(proxy.npc, npc.GetEntityID()));
      proxy.scaled = this.m_scaling.Proxy(proxy.npc, npc, proxy.scaled);
      this.ApplyHealth(proxy);
      this.ApplyPoise(proxy);
      // Its owner's cuts made before this body was (a late body, a new one).
      TandemOutcomes.ShowWoundsOf(this.m_game, proxy, this, now);
    }
    if this.LiesDown(proxy, npc, now) {
      return;
    }
    // The controller once its body has had two seconds to load.
    if IsDefined(npc) && TandemNpcRules.ControllerDue(proxy.seenAt, now) {
      // It wears another look than the one asked: either our game lacks
      // that one (an NPC look pack), or the game's own scripts changed it
      // since (a boss's stage: AdamSmasherComponent from its health and
      // effects). Its template says which (CheckLook).
      if IsNameValid(proxy.appearance) && NotEquals(npc.GetCurrentAppearanceName(), proxy.appearance) {
        proxy.lookAsked = proxy.appearance;
        proxy.lookToken = GameInstance.GetResourceDepot().LoadResource(npc.GetTemplatePath());
        proxy.appearance = npc.GetCurrentAppearanceName();
      }
      this.Attach(proxy, npc, now);
    }
  }

  // A proxy's body that lies down (true: no controller of ours on it). A
  // new body for one knocked out on its owner's game (Rebody) is laid down
  // as KnockOut lays one. A dead proxy's body is a corpse: one that came
  // after its death (Die) dies now (corpse-rest 2026-12-21: such a body
  // stood under our controller, unkilled, no pool, until its lay ragdolled
  // it). It dies once attached: DynamicEntitySystem.GetEntity hands out a
  // body still short of its attach (research engine/vehicles.md §13.417,
  // "Entity attach"), which FindEntityByID does not find yet: its pool,
  // queued then, was dropped as gone (corpse-rest 2026-12-21).
  private func LiesDown(proxy: ref<TandemNpcProxy>, npc: ref<ScriptedPuppet>, now: Float) -> Bool {
    if !IsDefined(npc) || (!proxy.dead && !proxy.down) {
      return false;
    }
    if !proxy.dead {
      // (Once: what its knock-out rolls. Killed where it lies, DieHere's.)
      if proxy.retold && !proxy.emptied && (proxy.layTries > 0 || ScriptedPuppet.IsUnconscious(npc)) {
        proxy.emptied = true;
        TandemLoot.Emptied(this.m_game, proxy.id);
      }
      this.LayDown(proxy, npc, now);
      return true;
    }
    if proxy.deathOwed && !npc.IsAttached() {
      return true;
    }
    proxy.ready = true;
    if proxy.deathOwed {
      proxy.deathOwed = false;
      this.DieHere(proxy, npc, proxy.deathKiller, proxy.deathPool);
      TandemNative.Log(s"npcs: proxy \(proxy.npc)'s body came after its death: it dies now");
    }
    return true;
  }

  // Our controller on a proxy's body, once it has a puppet slot (SlotFor).
  // One seated already (its seat taken before kRigLoad, FollowSeat) keeps
  // the seat's: ours goes on once it is out of it (FollowSeat's reattach),
  // as after any seat; never onto a mounted body, which the seat places.
  private func Attach(proxy: ref<TandemNpcProxy>, npc: ref<ScriptedPuppet>, now: Float) -> Void {
    if !this.SlotFor(proxy, npc, now) {
      return;
    }
    let puppet = TandemNative.NpcPuppetId(proxy.npc);
    TandemNative.RegisterPuppet(puppet, proxy.id);
    proxy.keepsController = false;
    if EntityID.IsDefined(proxy.seatedIn) {
      proxy.ready = true;
      proxy.reattachAt = now;
      TandemSquads.LeaveCombat(npc);
      return;
    }
    // A street seat to take: none of ours before it (put on once it is out of it,
    // or gets none: FollowSeat), as for one seated before it is ready. (Not what
    // leaves a mounted body kilometres off its car, as first thought: 34 of 38 such
    // had none of ours, pair-near-cars 2026-12-27. OutOfSeat finds those.)
    if TandemNpcs.StillToSit(proxy) && TandemStreet.IsStreetSeat(proxy.seatOwner) && !this.MustBeSeen(proxy) {
      proxy.ready = true;
      proxy.reattachAt = 0.0;
      TandemSquads.LeaveCombat(npc);
      return;
    }
    // (a reattach asked while it was not ready is this one)
    proxy.reattachAt = 0.0;
    proxy.ready = TandemNative.AttachController(puppet, npc);
    // Out of a squad the engine put it in since Pacify (TandemSquads).
    TandemSquads.LeaveCombat(npc);
  }

  // A puppet slot for a proxy's body: one free, or an idle one's (FreeSlot);
  // one waiting asks again after npcs::kSlotRetry.
  private func SlotFor(proxy: ref<TandemNpcProxy>, body: ref<ScriptedPuppet>, now: Float) -> Bool {
    if TandemNative.PuppetRoom() > 0 {
      if proxy.slotWaits {
        TandemNative.Log(s"npcs: proxy \(proxy.npc) has a puppet slot again");
      }
      proxy.slotWaits = false;
      return true;
    }
    if !TandemNpcRules.SlotDue(proxy.slotWaits, proxy.slotAt, now) {
      return false;
    }
    proxy.slotAt = now;
    return this.FreeSlot(proxy, body, now);
  }

  // None free (the owners of a session of more than two past
  // npcs::kMaxShared together): the farthest idle proxy farther than this
  // one gives its slot up and waits for one in turn, its body placed by its
  // workspot or standing (npcs::SlotFrom); else this one waits. None idle:
  // RegisterPuppet says "no room", a true failure.
  private func FreeSlot(proxy: ref<TandemNpcProxy>, body: ref<ScriptedPuppet>, now: Float) -> Bool {
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return false;
    }
    let here = player.GetWorldPosition();
    let holders: array<ref<TandemNpcProxy>>;
    let distances: array<Float>;
    let idle: array<Bool>;
    for other in this.m_proxies {
      let held: ref<ScriptedPuppet>;
      if TandemNpcRules.HoldsSlot(other.ready, other.dead, other.down) {
        held = this.ProxyBody(other.id) as ScriptedPuppet;
      }
      if IsDefined(held) {
        ArrayPush(holders, other);
        ArrayPush(distances, Vector4.Distance(held.GetWorldPosition(), here));
        ArrayPush(idle, TandemNpcRules.SlotIdle(EntityID.IsDefined(other.seatedIn), other.keepsController, TandemNative.RemoteSpeed(TandemNative.NpcPuppetId(other.npc))));
      }
    }
    let metres = Vector4.Distance(body.GetWorldPosition(), here);
    let pick = TandemNpcRules.SlotFrom(distances, idle, metres);
    if pick >= 0 {
      let victim = holders[pick];
      TandemNative.UnregisterPuppet(TandemNative.NpcPuppetId(victim.npc));
      victim.ready = false;
      victim.keepsController = false;
      victim.slotWaits = true;
      victim.slotAt = now;
      TandemNative.Log(s"npcs: no puppet slot free: proxy \(victim.npc), idle \(FloatToStringPrec(distances[pick], 1)) m away, gives its own to proxy \(proxy.npc) (\(FloatToStringPrec(metres, 1)) m)");
      return true;
    }
    if pick == -1 && !proxy.slotWaits {
      TandemNative.Log(s"npcs: no puppet slot free: proxy \(proxy.npc) (\(FloatToStringPrec(metres, 1)) m) waits, every idle one is nearer");
    }
    proxy.slotWaits = (pick == -1);
    return (pick != -1);
  }

  // A look asked and not worn (Ready), once its body's template is loaded:
  // one the template lists was changed since by the game's own scripts; one
  // it lacks (or no template to read) is a look from a mod we lack, said
  // once. Its owner: the announcer, in the id's top 8 bits
  // (regions::Announcer).
  private func CheckLook(proxy: ref<TandemNpcProxy>) -> Void {
    let token = proxy.lookToken;
    if !token.IsLoaded() && !token.IsFailed() {
      return;
    }
    proxy.lookToken = null;
    let template = token.GetResource() as entEntityTemplate;
    if IsDefined(template) && TandemNpcs.TemplateHasLook(template, proxy.lookAsked) {
      TandemNative.Log(s"npcs: proxy \(proxy.npc) asked for look \(NameToString(proxy.lookAsked)), wears \(NameToString(proxy.appearance)): changed here by the game");
      return;
    }
    TandemModsNative.ModNote(TandemMods.CharacterLook(), proxy.lookAsked, 0, proxy.npc / 16777216u + 1u);
    TandemNative.Log(s"npcs: proxy \(proxy.npc) asked for look \(NameToString(proxy.lookAsked)), wears \(NameToString(proxy.appearance))");
  }

  public static func TemplateHasLook(template: ref<entEntityTemplate>, look: CName) -> Bool {
    let looks = template.appearances;
    for entry in looks {
      if Equals(entry.name, look) {
        return true;
      }
    }
    return false;
  }

  // Our controller back on a proxy the engine's idle controller moves again
  // (it ran for the body: the plugin's hook asks for ours, as for a
  // player's puppet). The move component holds one controller: a game's
  // action (a slide, a strafe of a behaviour still running) takes it from
  // ours and the idle one has the body once it ends, so the copy stood or
  // walked where its own brain took it (arms-guest 2026-12-05: 8.35 m from
  // its owner; research §13.211). (npcs::ControllerBack.)
  private func KeepController(proxy: ref<TandemNpcProxy>, now: Float) -> Void {
    let puppet = TandemNative.NpcPuppetId(proxy.npc);
    // (taken every tick: a request from while it was not ours goes stale)
    if !TandemNative.WantsController(puppet) {
      return;
    }
    let body = this.ProxyBody(proxy.id) as ScriptedPuppet;
    if !IsDefined(body) {
      return;
    }
    let movable = TandemNpcRules.Movable(proxy.ready, proxy.dead, proxy.down, proxy.seatWaits, EntityID.IsDefined(proxy.seatedIn));
    let mounted = GameInstance.GetMountingFacility(this.m_game).IsMountedToAnything(proxy.id);
    let inSpot = GameInstance.GetWorkspotSystem(this.m_game).IsActorInWorkspot(body);
    if TandemNpcRules.ControllerBack(true, movable, mounted, inSpot, proxy.controllerAt, now) {
      proxy.controllerAt = now;
      TandemNative.AttachController(puppet, body);
      TandemNative.LogDebug(s"npcs: proxy \(proxy.npc) had the engine's idle controller: ours back");
    }
  }

  // Our controller keeps the body against the game's own controllers (the
  // plugin's AttachController hook refuses them): the proxy's behaviour tree
  // runs with its brain off, and its combat moves walked a knife fighter's
  // copy 6.5 to 7 m off its owner's NPC, put back and taken again within
  // 70 ms, so our V's block met a swing from a body elsewhere, facing
  // elsewhere (pair-blade-deflect 2026-12-05, research §13.219). A hold, a
  // seat or a ride lets the game's in at once (the plugin reads them).
  // (npcs::KeepsController.)
  private func HoldBody(proxy: ref<TandemNpcProxy>, mounting: ref<IMountingFacility>, spots: ref<WorkspotGameSystem>) -> Void {
    let keep = false;
    let body: ref<ScriptedPuppet>;
    if proxy.ready && !proxy.dead && TandemNpcRules.Movable(proxy.ready, proxy.dead, proxy.down, proxy.seatWaits, EntityID.IsDefined(proxy.seatedIn)) {
      body = this.ProxyBody(proxy.id) as ScriptedPuppet;
    }
    if IsDefined(body) {
      keep = TandemNpcRules.KeepsController(true, mounting.IsMountedToAnything(proxy.id), spots.IsActorInWorkspot(body));
    }
    if NotEquals(keep, proxy.keepsController) {
      proxy.keepsController = keep;
      TandemNative.KeepPuppetController(TandemNative.NpcPuppetId(proxy.npc), keep);
      TandemNative.LogDebug(s"npcs: proxy \(proxy.npc)'s body \(keep ? "kept by our controller" : "free for the game's controllers")");
    }
  }

  // A proxy into the seat the host says (in the copy of the vehicle
  // carrying that player), or out of it, once its body is here: ready (our
  // controller on: mounting takes it off, getting out puts it back) or not
  // yet (Attach leaves ours off a seated body; out of its seat, ours goes on
  // once it is ready).
  // A quest mounts its people where no seat is (Jackie by his bike,
  // "q003_jackie_outside_maelstrom"): no copy of the vehicle has such a place,
  // and it waited for it out of sight, the host talking to nobody (2027-01-01).
  // On foot, then: where its owner's stands, its pose the scene's.
  private func OnlySeats(proxy: ref<TandemNpcProxy>) -> Void {
    if proxy.seatOwner != 0u && !StrBeginsWith(NameToString(proxy.seatSlot), "seat_") {
      TandemNative.Log(s"npcs: proxy \(proxy.npc) is mounted at \(NameToString(proxy.seatSlot)), no seat: shown where its owner's is");
      proxy.seatOwner = 0u;
    }
  }

  private func FollowSeat(proxy: ref<TandemNpcProxy>, now: Float) -> Void {
    let game = this.m_game;
    if proxy.ready && TandemNpcRules.ReattachDue(proxy.reattachAt, now) && !GameInstance.GetMountingFacility(game).IsMountedToAnything(proxy.id) {
      let body = this.ProxyBody(proxy.id);
      if IsDefined(body) {
        TandemNative.AttachController(TandemNative.NpcPuppetId(proxy.npc), body);
      }
      proxy.reattachAt = 0.0;
    }
    this.OnlySeats(proxy);
    this.KeepAwake(proxy);
    this.CheckSeated(proxy, now);
    this.ShowSitting(proxy, now);
    this.WatchSitting(proxy, now);
    if TandemNpcRules.SeatIdle(proxy.seatChanged, proxy.seatRetryAt, now) {
      return;
    }
    let npc = this.ProxyBody(proxy.id) as GameObject;
    if !IsDefined(npc) {
      return;
    }
    let none = EntityID.FromHash(0ul);
    if EntityID.IsDefined(proxy.seatedIn) {
      TandemVehicles.LeaveSeatSpot(game, npc, proxy.seatedIn);
      TandemVehicles.Unseat(game, npc, proxy.seatedIn, proxy.seatedSlot);
      TandemNative.HoldPuppet(TandemNative.NpcPuppetId(proxy.npc), false);
      proxy.seatedIn = none;
      this.KeepAwake(proxy);
      proxy.reattachAt = now + 0.5;
      TandemNative.Log(s"npcs: proxy \(proxy.npc) out of its seat");
    }
    if proxy.seatOwner == 0u {
      proxy.seatChanged = false;
      if proxy.seatWaits {
        // Out of its vehicle before it ever sat here: on foot, in sight.
        this.ShowSeatless(proxy, npc);
        TandemNative.HoldPuppet(TandemNative.NpcPuppetId(proxy.npc), false);
        // (It may have none of ours yet: Attach.)
        proxy.reattachAt = MaxF(now, 0.001);
      }
      return;
    }
    // Knocked out before it sat (its seat stays said): it lies where it fell,
    // never lifted into the car, and takes no other's turn.
    if proxy.down {
      this.ShowOnFoot(proxy, npc);
      proxy.seatRetryAt = now + 0.5;
      return;
    }
    if this.SeatHeld(proxy, npc, now) {
      return;
    }
    this.WaitUnseen(proxy, npc, now);
    // Not in the frames its body comes: a guest crashed twice within 0.3 s of
    // seating two proxies 33 ms after their bodies came (0xc0000005 at
    // +0x2AE4A10, a gameAction state handed a null owner on a job thread:
    // 2026-11-22, engine/npcs.md §13.154). Timed from its body's coming
    // (seenAt), not from our controller's: those two seconds had added one
    // more (pair-partner-riders, 2026-12-06).
    let settle = TandemNpcRules.BodySettle(proxy.seenAt, now);
    if settle >= 0.0 {
      proxy.seatRetryAt = settle;
      return;
    }
    this.SeatIn(proxy, now);
  }

  // A proxy seated here still sits in its seat of the body its vehicle has
  // here now. The seat is a mount request we never hear back from: two
  // riders seated in a street car's copy were out of its seats 4 s on with
  // nothing said, and the copy stayed empty while its owner's car had both
  // (proof-seated, 2026-12-05). Out of it a second (the mount undone or never
  // taken, the copy's body replaced): seated again as a seat its owner just
  // said, through the same gates (npcs::SeatLost, five times in a row at most).
  private func CheckSeated(proxy: ref<TandemNpcProxy>, now: Float) -> Void {
    if !EntityID.IsDefined(proxy.seatedIn) || proxy.seatChanged || now < proxy.seatCheckAt {
      return;
    }
    proxy.seatCheckAt = now + TandemNpcRules.SeatCheck();
    let car = TandemTraffic.Body(this.m_game, proxy.seatedIn);
    let gone = this.OutOfSeat(proxy, car);
    let inSeat = Equals(gone, "");
    if inSeat {
      proxy.seatTries = 0;
      if this.SaidSeatFree(proxy, car) {
        proxy.seatChanged = true;
        proxy.seatRetryAt = 0.0;
        TandemNative.Log(s"npcs: proxy \(proxy.npc) sits in \(NameToString(proxy.seatedSlot)), its own seat \(NameToString(proxy.seatSlot)) free now: moved there");
        return;
      }
    }
    let lost = TandemNpcRules.SeatLost(!proxy.dead && !proxy.down, inSeat, proxy.seatTries, proxy.seatLostAt, now);
    proxy.seatLostAt = lost.since;
    this.HideSlipped(proxy, now);
    if lost.due && now >= proxy.seatAgainAt {
      this.SitAgain(proxy, now, gone);
    }
  }

  // Its seat asked for again, as one its owner just said. Its wait starts now:
  // counted from its first, it was said never seated ("35 s") as its second began.
  // One that slips out every time was mounted and unmounted every 2 s for as long
  // as its car was here (2027-01-01, 25 a minute in all, the game down in the last):
  // 6, 18, then 30 s between two, out of sight meanwhile.
  private func SitAgain(proxy: ref<TandemNpcProxy>, now: Float, why: String) -> Void {
    proxy.seatAgainWait = now > proxy.seatAgainAt + 30.0 ? 2.0 : MinF(proxy.seatAgainWait * 3.0, 30.0);
    proxy.seatAgainAt = now + proxy.seatAgainWait;
    proxy.seatLostAt = 0.0;
    proxy.seatTries += 1;
    proxy.seatChanged = true;
    proxy.seatRetryAt = 0.0;
    proxy.seatWaitAt = now;
    proxy.seatNoCarAt = now;
    TandemNative.Log(s"consistency: proxy \(proxy.npc) was out of its seat \(NameToString(proxy.seatedSlot)) of player \(proxy.seatOwner)'s vehicle (\(why)): seated again (\(proxy.seatTries))");
  }

  // How a proxy seated here is not in its seat ("": it is). Mounted, its body is
  // kilometres off its car when it is not animated (KeepAwake sees to it); a seat is
  // some 5 m from its vehicle's root at most.
  private func OutOfSeat(proxy: ref<TandemNpcProxy>, car: ref<VehicleObject>) -> String {
    if !IsDefined(car) || !VehicleComponent.IsMountedToProvidedVehicle(this.m_game, proxy.id, car) {
      return "not mounted";
    }
    if this.SeatBody(proxy.seatOwner) != proxy.seatedIn {
      return "its body there replaced";
    }
    let body = this.ProxyBody(proxy.id) as GameObject;
    let off = IsDefined(body) ? Vector4.Distance(body.GetWorldPosition(), car.GetWorldPosition()) : 0.0;
    return off > 12.0 ? s"mounted, its body not there: \(RoundF(off)) m off; \(this.CarNow(car))" : "";
  }

  // (For the log.)
  private func CarNow(car: ref<VehicleObject>) -> String {
    let local = GetPlayer(this.m_game);
    let far = IsDefined(local) ? Vector4.Distance(local.GetWorldPosition(), car.GetWorldPosition()) : 0.0;
    return s"its car \(RoundF(far)) m from our V";
  }

  // Out of its seat here with no word of its owner's: out of sight at once, not
  // once it is seated again (a frightened driver stood in the road by its car
  // for up to 3 s, pair-riders-seated 2026-12-26). Drawn again as it sits.
  private func HideSlipped(proxy: ref<TandemNpcProxy>, now: Float) -> Void {
    let body = proxy.seatLostAt <= 0.0 || proxy.seatWaits || !TandemStreet.IsStreetSeat(proxy.seatOwner) || this.MustBeSeen(proxy) ? null : this.ProxyBody(proxy.id) as ScriptedPuppet;
    if IsDefined(body) && !TandemLedger.QuestNpc(body) {
      proxy.seatWaits = true;
      proxy.seatSatAt = now;
      TandemVisibility.Absent(this.m_game, body, true, false, true);
    }
  }

  // It sits in another seat than its owner says (FreeSlot: that one was
  // taken), which is free now.
  private func SaidSeatFree(proxy: ref<TandemNpcProxy>, car: ref<VehicleObject>) -> Bool {
    if proxy.dead || proxy.down || Equals(proxy.seatedSlot, proxy.seatSlot) || !IsNameValid(proxy.seatSlot) {
      return false;
    }
    return Equals(TandemVehicles.FreeSlot(this.m_game, car, proxy.seatSlot, proxy.id), proxy.seatSlot);
  }

  // The body of the vehicle a seat's owner names here: a player's car copy,
  // or a shared street car's body (Traffic.reds).
  private func SeatBody(owner: Uint32) -> EntityID {
    let traffic = TandemTraffic.Of(this.m_game);
    if TandemStreet.IsStreetSeat(owner) && IsDefined(traffic) {
      return traffic.BodyOf(TandemStreet.CarOfSeat(owner));
    }
    let system = GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"TandemSystem") as TandemSystem;
    return IsDefined(system) ? system.CarOf(owner) : EntityID.FromHash(0ul);
  }

  // Whether a proxy waits out of sight for its seat (true: not seated now).
  private func SeatHeld(proxy: ref<TandemNpcProxy>, npc: ref<GameObject>, now: Float) -> Bool {
    let game = this.m_game;
    // Not while our own V sits in a vehicle: a proxy mounted then took the
    // game down within 0.3 s, five rides in five (0xc0000005 at +0x2AE4A10,
    // a job thread: an action handed a null object and asked whether it is
    // the local player; on foot, never: engine/npcs.md §13.154). It waits
    // out of sight, its controller held, and takes its seat when our V is on
    // its feet again: from our seat the others' cars have nobody at the
    // wheel meanwhile.
    // Nor in the seconds after our V got out: a proxy seated 1.5 s after
    // our V left a seat took the game down the same way (2026-11-22, a
    // riding guest getting out).
    let own = GetPlayer(game);
    let mounted = IsDefined(own) && GameInstance.GetMountingFacility(game).IsMountedToAnything(own.GetEntityID());
    if mounted {
      this.m_rodeAt = this.m_now;
    }
    let riding = TandemNpcRules.Riding(mounted, this.m_rodeAt, this.m_now);
    // Nor with our V on foot: two games went down the same way with our V
    // on foot, 3 to 13 s after drivers were seated in street cars (2026-11-23,
    // the 100 m share seating ten a minute). No proxy is mounted until the
    // cause is found: the others' cars have nobody at the wheel here.
    this.UpdateGuard(now);
    let hold = this.m_seatsHold || this.m_guardOff;
    if hold && !this.m_seatsOffSaid {
      this.m_seatsOffSaid = true;
      TandemNative.Log(s"npcs: proxies are not seated in vehicles (\(this.m_guardOff ? "the slide guard is off" : "npc seats hold"), engine/npcs.md §13.154): drivers and passengers of the others' cars wait out of sight");
    }
    // With the slide guard on (the crash's cause, §13.154) they are seated
    // whether our V rides or not: 20 seated on foot in 12 min, 3 slides
    // answered by the guard, no crash (2026-11-23).
    if TandemNpcRules.SeatWaits(hold, riding, this.m_guardOff, this.m_noStreetSeats, TandemStreet.IsStreetSeat(proxy.seatOwner)) {
      if !proxy.seatWaits {
        proxy.seatWaits = true;
        this.m_seatWaits += 1;
        TandemVisibility.Absent(game, npc, true, false, true);
        TandemNative.HoldPuppet(TandemNative.NpcPuppetId(proxy.npc), true);
        TandemNative.LogDebug(s"npcs: proxy \(proxy.npc) waits for its seat out of sight (our V rides: \(riding), held: \(hold))");
      }
      // (Held on purpose: its wait for its turn starts once it is not.)
      proxy.seatWaitAt = now;
      proxy.seatNoCarAt = now;
      proxy.seatRetryAt = now + 0.5;
      return true;
    }
    return false;
  }

  // The longest a rider waits for its seat out of sight: the queue took 17 s
  // at worst in six games of traffic (405 seated, 2026-12-24).
  public static func SeatLate() -> Float {
    return 20.0;
  }

  // The same with no body of its car here: nobody sees one without a driver.
  // The bodies of an area's cars come eight a second (traffic.md, Proxy
  // bodies; 96 at most; two a second before 2026-12-27: 48 s): a car later than
  // that never comes.
  public static func CarLate() -> Float {
    return 60.0;
  }

  // Whether it waited too long for its seat: counted from when its car's body
  // is here, or, with none, for that (said late 0.8 s after its car came,
  // pair-crowd-crossings 2026-12-24).
  private func SeatOverdue(proxy: ref<TandemNpcProxy>, street: Bool, now: Float) -> Bool {
    if street && !IsDefined(TandemTraffic.Body(this.m_game, this.SeatBody(proxy.seatOwner))) {
      proxy.seatWaitAt = now;
      return now - proxy.seatNoCarAt >= TandemNpcs.CarLate();
    }
    proxy.seatNoCarAt = now;
    return now - proxy.seatWaitAt >= TandemNpcs.SeatLate();
  }

  // Its seat is said and not taken yet: out of sight meanwhile, where it is.
  // Its body stood through its car's roof (our controller on it) or in the
  // road behind it (not yet) until its turn (rideseat, 2026-12-24). Hidden
  // again if another rule showed it. Not one that must be seen. After
  // SeatLate, said: a player's passenger is seen where its owner says,
  // standing, still to be seated; a street car's rider stays out of sight (a
  // person standing in the road, or gliding along it as its owner's car
  // drives, is worse than one nobody sees missing).
  private func WaitUnseen(proxy: ref<TandemNpcProxy>, npc: ref<GameObject>, now: Float) -> Void {
    let street = TandemStreet.IsStreetSeat(proxy.seatOwner);
    if proxy.seatLate && !street || this.MustBeSeen(proxy) {
      this.ShowOnFoot(proxy, npc);
      return;
    }
    if !proxy.seatWaits {
      proxy.seatWaits = true;
      proxy.seatWaitAt = now;
      proxy.seatNoCarAt = now;
      TandemNative.HoldPuppet(TandemNative.NpcPuppetId(proxy.npc), true);
    }
    let overdue = this.SeatOverdue(proxy, street, now);
    if overdue && !proxy.seatLate {
      proxy.seatLate = true;
      let late = proxy.seatWaitAt < now ? FloatToStringPrec(now - proxy.seatWaitAt, 0) + " s" : FloatToStringPrec(now - proxy.seatNoCarAt, 0) + " s, no body of it here";
      TandemDegraded.Fallback("workspot not entered", s"proxy \(proxy.npc) was not seated in \(NameToString(proxy.seatSlot)) of player \(proxy.seatOwner)'s vehicle in \(late): \(street ? "out of sight until it is" : "seen standing where its owner's sits")");
      if !street {
        this.ShowOnFoot(proxy, npc);
        return;
      }
    }
    if !TandemVisibility.IsAway(npc) {
      TandemVisibility.Absent(this.m_game, npc, true, false, true);
    }
  }

  // One in a fight (it may shoot from its car), knocked out, or acting in a scene
  // here or in a conversation we listen in on is seen, seated or not.
  private func MustBeSeen(proxy: ref<TandemNpcProxy>) -> Bool {
    return proxy.down || this.m_anims.Fights(proxy.npc) || this.OwnerTalks(proxy.npc) || this.InAScene(proxy);
  }

  // Not a crowd driver of the street: the scene that holds one is its own
  // voice set's, for as long as it says a line (a bumped driver stood in the
  // road for its 1.5 s of swearing, pair-riders-seated 2026-12-24).
  private func InAScene(proxy: ref<TandemNpcProxy>) -> Bool {
    let scenes = GameInstance.GetSceneSystem(this.m_game).GetScriptInterface();
    if !IsDefined(scenes) || !scenes.IsEntityInScene(proxy.id) {
      return false;
    }
    let record = TweakDBInterface.GetCharacterRecord(proxy.record);
    return !TandemStreet.IsStreetSeat(proxy.seatOwner) || !IsDefined(record) || !record.IsCrowd();
  }

  private func ShowOnFoot(proxy: ref<TandemNpcProxy>, npc: ref<GameObject>) -> Void {
    if proxy.seatWaits {
      this.ShowSeatless(proxy, npc);
      TandemNative.HoldPuppet(TandemNative.NpcPuppetId(proxy.npc), false);
      if !proxy.down {
        proxy.reattachAt = MaxF(this.m_now, 0.001);
      }
    }
  }

  // Seated: seen once it sits. The stance is told at its seat, and again
  // once its rig has loaded (npcs::kRigLoad: seated 1 s after its body came,
  // it stood in its seat until then); the pose has 0.3 s to take.
  // (Its bones say when: npcs::DrawsRider. Told to sit as another that sat, it
  // may stand in its seat through the roof all the same, 2026-12-26: such a one
  // is never drawn.)
  private func ShowSitting(proxy: ref<TandemNpcProxy>, now: Float) -> Void {
    if !TandemNpcs.SitsUndrawn(proxy) || !TandemNpcRules.ControllerDue(proxy.seenAt, now) {
      return;
    }
    let body = this.ProxyBody(proxy.id) as ScriptedPuppet;
    if !IsDefined(body) {
      return;
    }
    if proxy.seatSatAt <= 0.0 {
      proxy.seatSatAt = now;
      this.m_anims.Sit(proxy.npc, body, now);
    }
    this.TakeSpot(proxy, body, now);
    // (In its seat: no wait for one goes on.)
    proxy.seatWaitAt = now;
    proxy.seatNoCarAt = now;
    let judged = this.HipsJudged(proxy, body);
    if judged {
      this.ReadHips(proxy, body, now);
    }
    let draws = TandemNpcRules.DrawsRider(proxy.hips, judged, this.MustBeSeen(proxy), now - proxy.seatSatAt);
    if draws == 2 {
      draws = this.NeverSits(proxy);
    }
    if draws == 1 && proxy.seatSpot {
      proxy.seatAgain = 0;
      this.ShowSeatless(proxy, body);
      TandemNative.LogDebug(s"npcs: proxy \(proxy.npc) seen in its seat");
    }
  }

  // Its hips did not say that it sits in 5 s: put in its seat again (0), then out
  // of sight still (2), but on a
  // bike drawn as it is (1): one that rides with nobody on it is worse.
  private func NeverSits(proxy: ref<TandemNpcProxy>) -> Int32 {
    if proxy.seatSpot && IsDefined(TandemTraffic.Body(this.m_game, proxy.seatedIn) as BikeObject) {
      this.SayUpright(proxy, "on a bike: drawn as it is");
      proxy.seatAsIs = true;
      return 1;
    }
    if proxy.seatSpot && proxy.seatAgain < 2 {
      // Out of the seat's workspot and into it again (TakeSpot), twice.
      proxy.seatAgain += 1;
      TandemVehicles.LeaveSeatSpot(this.m_game, this.ProxyBody(proxy.id) as GameObject, proxy.seatedIn);
      proxy.seatSpot = false;
      proxy.seatSatAt = this.m_now;
      TandemNative.LogDebug(s"npcs: proxy \(proxy.npc) does not sit in \(NameToString(proxy.seatedSlot)): into it again (\(proxy.seatAgain))");
      return 0;
    }
    this.SayUpright(proxy, "out of sight, as any other like it");
    return 2;
  }

  // The first upright in its seat this session, and what is done with it.
  private func SayUpright(proxy: ref<TandemNpcProxy>, how: String) -> Void {
    if !this.m_uprightSaid {
      this.m_uprightSaid = true;
      TandemDegraded.Fallback("rider upright", s"proxy \(proxy.npc) (\(TandemNames.Of(proxy.record))) does not sit in \(NameToString(proxy.seatedSlot)) of player \(proxy.seatOwner)'s vehicle: \(how)");
    }
  }

  // In its seat, not slipped out of it, and not drawn yet.
  private static func SitsUndrawn(proxy: ref<TandemNpcProxy>) -> Bool {
    return proxy.seatWaits && !proxy.seatChanged && proxy.seatLostAt <= 0.0 && EntityID.IsDefined(proxy.seatedIn);
  }

  // Its mount has landed: its seat's workspot, which gives the pose.
  private func TakeSpot(proxy: ref<TandemNpcProxy>, body: ref<ScriptedPuppet>, now: Float) -> Void {
    if proxy.seatSpot || now - proxy.seatSatAt < 0.3 {
      return;
    }
    proxy.seatSpot = true;
    proxy.seatSatAt = now;
    // (Read once the pose has had its moment, not as it was before.)
    proxy.hips = 0;
    proxy.hipsAt = now + 0.3;
    if !TandemVehicles.SeatSpot(this.m_game, body, TandemTraffic.Body(this.m_game, proxy.seatedIn), proxy.seatedSlot) {
      TandemNative.Log(s"npcs: proxy \(proxy.npc) not taken by the workspot of \(NameToString(proxy.seatedSlot))");
    }
  }

  // Drawn in its seat: its bones looked at twice a second, said for the run's
  // judge once it has sat a second and when the reading turns
  // (tools/run-judge.py reads the line); upright twice, out of sight again.
  private func WatchSitting(proxy: ref<TandemNpcProxy>, now: Float) -> Void {
    if proxy.seatWaits || proxy.seatChanged || !EntityID.IsDefined(proxy.seatedIn) || now < proxy.hipsAt || now - proxy.seatSatAt < 1.0 {
      return;
    }
    let body = proxy.dead || proxy.down ? null : this.ProxyBody(proxy.id) as ScriptedPuppet;
    if !IsDefined(body) {
      return;
    }
    let before = proxy.hips;
    let bones = this.ReadHips(proxy, body, now);
    // (Out of our view a body is not animated: nothing to say of it.)
    if !TandemSight.Seen(this.m_game, body, 1.0, 0.8) {
      proxy.hips = 0;
      return;
    }
    this.SayDrawn(proxy, bones);
    if TandemNpcRules.HidesRider(before, proxy.hips, this.HipsJudged(proxy, body), this.MustBeSeen(proxy)) {
      proxy.seatWaits = true;
      proxy.seatSatAt = now;
      TandemVisibility.Absent(this.m_game, body, true, false, true);
      TandemNative.LogDebug(s"npcs: proxy \(proxy.npc) upright in its seat: out of sight");
    }
  }

  // For the run's judge: how a street rider is drawn, when its reading turns.
  private func SayDrawn(proxy: ref<TandemNpcProxy>, bones: Vector4) -> Void {
    if proxy.hips == 0 || proxy.hips == proxy.hipsSaid || !TandemStreet.IsStreetSeat(proxy.seatOwner) {
      return;
    }
    proxy.hipsSaid = proxy.hips;
    let car = TandemTraffic.Body(this.m_game, proxy.seatedIn);
    let record = IsDefined(car) ? TandemNames.Of(car.GetRecordID()) : "none";
    TandemNative.LogDebug(s"npcs: proxy \(proxy.npc) drawn in \(NameToString(proxy.seatedSlot)) of vehicle \(TandemStreet.CarOfSeat(proxy.seatOwner)) \(record): hips \(bones.X) m over its root, head \(bones.Y) m over its root, in view true");
  }

  // Whether its bones decide: a rider of the street's traffic, a bike's too (hips
  // 0.07 and 0.15 m over its root in the saddle, 2026-12-27). Not a player's own
  // passenger, nor a quest's or the story's; nor one drawn as it is (seatAsIs).
  private func HipsJudged(proxy: ref<TandemNpcProxy>, body: ref<ScriptedPuppet>) -> Bool {
    let car = TandemTraffic.Body(this.m_game, proxy.seatedIn);
    return TandemStreet.IsStreetSeat(proxy.seatOwner) && IsDefined(car) && !proxy.seatAsIs && !TandemLedger.QuestNpc(body);
  }

  // Its hips and its head over its root (X, Y; W 0: none), read twice a second,
  // seven times while it waits to be drawn: each rider of a drive took its pose,
  // and was drawn half a second after the reading before, 1.45 s after its
  // mount in the median (185 riders, 2026-12-26).
  private func ReadHips(proxy: ref<TandemNpcProxy>, body: ref<ScriptedPuppet>, now: Float) -> Vector4 {
    if now < proxy.hipsAt && proxy.hipsAt - now <= 0.5 {
      return Vector4(0.0, 0.0, 0.0, 0.0);
    }
    proxy.hipsAt = now + (proxy.seatWaits ? 0.15 : 0.5);
    let bones = TandemNpcs.Bones(body);
    proxy.hips = TandemNpcRules.ReadHips(bones.W > 0.0, bones.X);
    return bones;
  }

  public static func Bones(body: ref<ScriptedPuppet>) -> Vector4 {
    let slots = body.GetSlotComponent();
    let hips: WorldTransform; // assigned on every path: read only when GetSlotTransform filled it
    let head: WorldTransform; // assigned on every path: read only when GetSlotTransform filled it
    if !IsDefined(slots) || !slots.GetSlotTransform(n"Hips", hips) || !slots.GetSlotTransform(n"Head", head) {
      return Vector4(0.0, 0.0, 0.0, 0.0);
    }
    let root = body.GetWorldPosition();
    let low = WorldPosition.ToVector4(WorldTransform.GetWorldPosition(hips));
    let high = WorldPosition.ToVector4(WorldTransform.GetWorldPosition(head));
    return Vector4(low.Z - root.Z, high.Z - root.Z, 0.0, 1.0);
  }

  // Animated whether our camera sees it or not (AnimFocus.reds), for as long as
  // it sits here: its seat's workspot places a seated body by its animation, and
  // the engine animates only what the camera sees. Let go of once drawn, a rider
  // out of view was 16 to 29 km off within a second (348 of 348 losses began
  // after it, none before; research npcs.md §13.154), and there no camera could see it
  // again: its car drove past with nobody in it.
  private func KeepAwake(proxy: ref<TandemNpcProxy>) -> Void {
    let on = EntityID.IsDefined(proxy.seatedIn);
    if Equals(on, proxy.seatAwake) {
      return;
    }
    let body = this.ProxyBody(proxy.id) as ScriptedPuppet;
    if IsDefined(body) {
      proxy.seatAwake = on;
      GameObject.ToggleForcedVisibilityInAnimSystemEvent(body, n"tandem_rider", on);
    }
  }

  // It waits for its seat no more (seated now, on foot, dead, knocked out,
  // or ours): seen again, unless ours is lent to our V in its place.
  private func ShowSeatless(proxy: ref<TandemNpcProxy>, body: ref<GameObject>) -> Void {
    if proxy.seatWaits && IsDefined(body) {
      proxy.seatWaits = false;
      if !ArrayContains(this.m_lentProxies, proxy.npc) {
        TandemVisibility.Absent(this.m_game, body, false);
      }
    }
  }

  // The slide guard's state, asked again every 5 s (npcs::GuardDue, GuardOff).
  private func UpdateGuard(now: Float) -> Void {
    if TandemNpcRules.GuardDue(this.m_guardAt, now) {
      this.m_guardAt = now;
      this.m_guardOff = false;
      let states = TandemDegraded.Entries();
      for entry in states {
        if TandemNpcRules.GuardOff(entry.id, entry.over, entry.player, this.m_you) {
          this.m_guardOff = true;
        }
      }
    }
  }

  // Into its owner's vehicle's copy here (or a shared street car's proxy),
  // a free seat, one at a time (npcs::kSeatEvery), the vehicle nearest our V first.
  private func SeatIn(proxy: ref<TandemNpcProxy>, now: Float) -> Void {
    let game = this.m_game;
    // Its owner's car copy, or a shared world vehicle's proxy here.
    let carId = this.SeatBody(proxy.seatOwner);
    let traffic = TandemTraffic.Of(game);
    let street = TandemStreet.IsStreetSeat(proxy.seatOwner) && IsDefined(traffic);
    let car = TandemTraffic.Body(game, carId);
    let slot = TandemVehicles.FreeSlot(game, car, proxy.seatSlot, proxy.id);
    if !IsDefined(car) || !IsNameValid(slot) {
      // No copy yet (it spawns with the player's seat), or every seat taken.
      proxy.seatRetryAt = now + 0.5;
      return;
    }
    // One at a time: three proxies seated in one tick, our V on foot, took
    // the game down 13 s later the same way as above (2026-11-23, 0xc0000005
    // at +0x2AE4A10, eleven seats in 13 s with the 100 m share).
    // Nor into a street car's body that came less than 2 s ago (bodies
    // spawned round it in the seconds before that crash).
    let shown = street ? traffic.ShownFor(TandemStreet.CarOfSeat(proxy.seatOwner)) : 0.0;
    let gate = TandemNpcRules.SeatGate(street, shown, this.m_seatGateAt, now);
    if gate >= 0.0 {
      proxy.seatRetryAt = gate;
      return;
    }
    // Several past the gates this tick: the one whose vehicle is nearest our
    // V takes the seat (npcs::SeatsFirst), after the tick's proxies
    // (Follow); the others ask again next tick, the gate closed by then.
    let metres = this.SeatTurn(proxy, car, street, now);
    if TandemNpcRules.SeatsFirst(metres, this.m_seatBidMetres) {
      this.m_seatBid = proxy;
      this.m_seatBidMetres = metres;
    }
  }

  // Its turn for a seat, the least first: metres from our V, those in its
  // view before the others; before all, a player's own passenger, one that
  // fights or acts, and one that has waited half of SeatLate (or
  // all of it).
  private func SeatTurn(proxy: ref<TandemNpcProxy>, car: ref<VehicleObject>, street: Bool, now: Float) -> Float {
    let own = GetPlayer(this.m_game);
    let metres = IsDefined(own) ? Vector4.Distance(car.GetWorldPosition(), own.GetWorldPosition()) : 0.0;
    let waited = proxy.seatWaits ? now - proxy.seatWaitAt : 0.0;
    if !street || proxy.seatLate || waited >= TandemNpcs.SeatLate() * 0.5 || this.MustBeSeen(proxy) {
      return metres * 0.001;
    }
    return TandemSight.Seen(this.m_game, car, 1.5, 2.5) ? metres : metres + 1000.0;
  }

  // Mounted, and told to sit (ShowSitting tells it again, its rig loaded).
  private func PutInSeat(proxy: ref<TandemNpcProxy>, body: ref<GameObject>, car: ref<VehicleObject>, slot: CName, now: Float) -> Void {
    let npc = body as NPCPuppet;
    if proxy.seatWaits && IsDefined(npc) {
      // Mounted as any other, its collider back first (Absent took it).
      npc.EnableCollision();
    }
    TandemVehicles.Seat(this.m_game, body, car, slot);
    if IsDefined(npc) {
      this.m_anims.Sit(proxy.npc, npc, now);
    }
    proxy.seatSatAt = TandemNpcRules.ControllerDue(proxy.seenAt, now) ? now : 0.0;
    // (Another seat, car or body: looked at anew.)
    proxy.seatSpot = false;
    proxy.seatAsIs = false;
    proxy.hips = 0;
    proxy.hipsAt = 0.0;
    proxy.hipsSaid = 0;
  }

  // Its seat is said and not taken, and it can sit: neither dead nor knocked out.
  private static func StillToSit(proxy: ref<TandemNpcProxy>) -> Bool {
    return proxy.seatChanged && !proxy.dead && !proxy.down;
  }

  // The tick's seat (SeatIn chose it): into its vehicle's free seat, as
  // SeatIn found them.
  private func SeatNow(proxy: ref<TandemNpcProxy>, now: Float) -> Void {
    let game = this.m_game;
    let npc = this.ProxyBody(proxy.id) as GameObject;
    let carId = this.SeatBody(proxy.seatOwner);
    let traffic = TandemTraffic.Of(game);
    let street = TandemStreet.IsStreetSeat(proxy.seatOwner) && IsDefined(traffic);
    let car = TandemTraffic.Body(game, carId);
    let slot = IsDefined(car) ? TandemVehicles.FreeSlot(game, car, proxy.seatSlot, proxy.id) : n"None";
    if !IsDefined(npc) || !IsDefined(car) || !IsNameValid(slot) || !TandemNpcs.StillToSit(proxy) {
      return;
    }
    this.m_seatGateAt = now + TandemNpcRules.SeatEvery();
    this.PutInSeat(proxy, npc, car, slot, now);
    // The seat's own animations for this car and seat, as the NPC's AI sets
    // them when it mounts (SetAnimsetOverrideForPassengerNPC); the vehicle's
    // unmount sets them back. Without them the proxy sat in the generic pose.
    VehicleComponent.SetAnimsetOverrideForPassenger(npc, carId, slot, 1.0);
    if street {
      traffic.MarkSeated(TandemStreet.CarOfSeat(proxy.seatOwner));
    }
    proxy.seatedIn = carId;
    proxy.seatedSlot = slot;
    this.KeepAwake(proxy);
    proxy.seatChanged = false;
    proxy.seatLate = false;
    proxy.reattachAt = 0.0;
    proxy.seatCheckAt = now + TandemNpcRules.SeatCheck();
    proxy.seatLostAt = 0.0;
    // The seat places its body: its controller keeps still (a mounted
    // body's own transform reads as nonsense, (-16351, -14557, -16348), and
    // the controller walked it towards its target from there, 27 km away
    // in its own belief, for as long as it sat: 2026-11-21).
    if !this.m_noSeatHold {
      TandemNative.HoldPuppet(TandemNative.NpcPuppetId(proxy.npc), true);
    }
    TandemNative.Log(s"npcs: proxy \(proxy.npc) seated in \(NameToString(slot)) of player \(proxy.seatOwner)'s vehicle");
  }

  // Proxies taken out of a seat: deleted once off it.
  private func ProcessLeaving(now: Float) -> Void {
    if ArraySize(this.m_leaving) == 0 {
      return;
    }
    let kept: array<ref<TandemNpcLeaving>>;
    for leaving in this.m_leaving {
      if now - leaving.at >= 0.5 || (now - leaving.at >= 0.1 && !GameInstance.GetMountingFacility(this.m_game).IsMountedToAnything(leaving.id)) {
        TandemEntities.Delete(leaving.id);
      } else {
        ArrayPush(kept, leaving);
      }
    }
    this.m_leaving = kept;
  }

  // Guest: a proxy that is alive and moved by our controller (null: none).
  public func ReadyProxy(npc: Uint32) -> ref<ScriptedPuppet> {
    return this.ReadyProxyAt(this.ProxyPlace(npc, -1));
  }

  // Where that proxy is in the list (-1: none): `was`, its place when last
  // asked, while it is still there, else looked up. For who asks about every
  // proxy in turn: a look-up each walks the whole list for each.
  public func ProxyPlace(npc: Uint32, was: Int32) -> Int32 {
    if was >= 0 && was < ArraySize(this.m_proxies) && this.m_proxies[was].npc == npc {
      return was;
    }
    let i = 0;
    for proxy in this.m_proxies {
      if proxy.npc == npc {
        return i;
      }
      i += 1;
    }
    return -1;
  }

  // ReadyProxy of the proxy at that place (ProxyPlace, this tick).
  public func ReadyProxyAt(place: Int32) -> ref<ScriptedPuppet> {
    if place < 0 || !this.m_proxies[place].ready || this.m_proxies[place].dead {
      return null;
    }
    return this.ProxyBody(this.m_proxies[place].id) as ScriptedPuppet;
  }

  // The proxy entity of a host NPC, alive or dead (Loot.reds).
  public func ProxyEntity(npc: Uint32) -> EntityID {
    let proxy = this.FindProxy(npc);
    let none = EntityID.FromHash(0ul);
    return IsDefined(proxy) ? proxy.id : none;
  }

  // A player puppet's record, before its body is spawned: its workspot
  // component goes in at Extract too (by tag at Assemble it never came: a
  // puppet grabbed by a boss "has no workspot component", boss-animals and
  // boss-sasquatch 2026-11-29).
  public func WatchSpotRecord(record: TweakDBID) -> Void {
    this.m_anims.WatchRecord(record);
  }

  private func SpawnProxy(npc: Uint32, record: TweakDBID, appearance: CName, position: Vector4, orientation: Quaternion, variant: Uint64) -> Void {
    this.m_anims.WatchRecord(record);
    let spec = new DynamicEntitySpec();
    spec.recordID = record;
    spec.appearanceName = appearance;
    spec.position = position;
    spec.orientation = orientation;
    spec.alwaysSpawned = true;
    spec.persistState = false;
    spec.persistSpawn = false;
    spec.spawnInView = true;
    spec.active = true;
    ArrayPush(spec.tags, n"Tandem.Proxy");
    let proxy = new TandemNpcProxy();
    proxy.npc = npc;
    proxy.health = -1.0;
    proxy.poise = -1.0;
    proxy.record = record;
    proxy.appearance = appearance;
    proxy.post = position;
    proxy.variant = variant;
    proxy.id = TandemEntities.Create(spec);
    TandemNative.WantVariant(proxy.id, variant);
    ArrayPush(this.m_proxies, proxy);
  }

  // ---- guest: consistency (docs/architecture/consistency.md, Consistency) ----

  // One that went with its seat's vehicle (Lost): no fallback; spawned once
  // that vehicle's body is here, to be seated in it (SeatIn); forgotten
  // once nobody shares it.
  private func Carried(npc: TandemSyncNpc) -> Bool {
    let i = ArrayFindFirst(this.m_carriedIds, npc.npc);
    if i < 0 {
      return false;
    }
    let owner = this.m_carriedOwners[i];
    let slot = this.m_carriedSlots[i];
    if !IsDefined(TandemTraffic.Body(this.m_game, this.SeatBody(owner))) {
      return true;
    }
    this.ForgetCarried(i);
    let half = npc.yaw * 0.5;
    this.SpawnProxy(npc.npc, npc.record, npc.appearance, Vector4(npc.x, npc.y, npc.z, 1.0), Quaternion(0.0, 0.0, SinF(half), CosF(half)), npc.variant);
    let proxy = this.FindProxy(npc.npc);
    if IsDefined(proxy) {
      proxy.seatOwner = owner;
      proxy.seatSlot = slot;
      proxy.seatChanged = true;
      proxy.seatRetryAt = 0.0;
    }
    TandemNative.Log(s"npcs: proxy \(npc.npc) spawned with its seat's vehicle, for \(NameToString(slot))");
    return true;
  }

  // Shared, neither a proxy (`found`: the one its check has) nor ours here,
  // nor waiting for its vehicle.
  private func MissingHere(npc: TandemSyncNpc, found: ref<TandemNpcProxy>) -> Bool {
    return !IsDefined(found) && !IsDefined(this.FindProxy(npc.npc)) && !IsDefined(this.FindNpc(npc.npc)) && !this.Carried(npc);
  }

  private func ForgetCarried(i: Int32) -> Void {
    ArrayErase(this.m_carriedIds, i);
    ArrayErase(this.m_carriedOwners, i);
    ArrayErase(this.m_carriedSlots, i);
    ArrayErase(this.m_carriedAt, i);
  }

  // Those nobody shares any more (gone on their owner's game), 2 s after
  // they were noted: the net thread tells of the hand-over before the
  // session's record has the NPC as the new owner's.
  private func PruneCarried(now: Float) -> Void {
    let i = ArraySize(this.m_carriedIds) - 1;
    while i >= 0 {
      if !TandemSync.IsNpcShared(this.m_carriedIds[i]) && now - this.m_carriedAt[i] > 2.0 {
        this.ForgetCarried(i);
      }
      i -= 1;
    }
  }

  // The proxy of `npc` by the list of their ids made as this check began
  // (null: none then).
  private func ProxyIn(ids: array<Uint32>, npc: Uint32) -> ref<TandemNpcProxy> {
    let at = ArrayFindFirst(ids, npc);
    if at < 0 {
      return null;
    }
    return this.m_proxies[at];
  }

  // Our proxies against the session's record of what the host shares (the
  // events that build them can be lost to a full queue, a loading screen,
  // a body streamed out): a proxy whose NPC the host no longer has goes, one
  // the host has and we lack is spawned, one whose body is gone comes back.
  // Each waits 2 s first, in case the event that fixes it is on its way.
  private func Check(now: Float) -> Void {
    this.ForgetGoneIds();
    let streamed = this.CheckJumped(now);
    let lost = this.CheckProxies(now, streamed);
    // What the players linked with us share and we do not show.
    let missing: array<Uint32>;
    let since: array<Float>;
    let sharedNow = TandemSync.SharedNpcs();
    this.PruneCarried(now);
    // Each one's place in m_proxies (which only grows below: SpawnProxy).
    let ids: array<Uint32>;
    for proxy in this.m_proxies {
      ArrayPush(ids, proxy.npc);
    }
    for npc in sharedNow {
      // A proxy far from where its owner says (carried off by a car, fallen
      // through, held by a seat it left: 130 to 440 m off on a rider's game,
      // 2026-11-23) is put back there, out of the player's sight when it can
      // be: at most 20 s in sight.
      let far = this.ProxyIn(ids, npc.npc);
      let farBody = IsDefined(far) && TandemNpcRules.Movable(far.ready, far.dead, far.down, far.seatWaits, EntityID.IsDefined(far.seatedIn)) ? this.ProxyBody(far.id) as GameObject : null;
      if IsDefined(farBody) {
        this.CheckStray(npc, far, farBody, now);
      }
      // One beyond 250 m of our V waits there, unshown; within again, it
      // is spawned as its put-off spawn would have been (npcs::MissingFor).
      if this.MissingHere(npc, far) {
        let first = this.MissingSince(npc.npc, now);
        let v = GetPlayer(this.m_game);
        let away = IsDefined(v) ? Vector4.Distance(v.GetWorldPosition(), Vector4(npc.x, npc.y, npc.z, 1.0)) : -1.0;
        let action = this.MissingAction(npc, TandemNpcRules.MissingFor(ArrayContains(lost, npc.npc), streamed, IsDefined(v), away, first, now));
        if action >= 2 {
          this.WatchMissing(npc);
          let half = npc.yaw * 0.5;
          this.SpawnProxy(npc.npc, npc.record, npc.appearance, Vector4(npc.x, npc.y, npc.z, 1.0), Quaternion(0.0, 0.0, SinF(half), CosF(half)), npc.variant);
          if action == 3 {
            let note = s"\(this.GoneNote(npc.npc, now)); our V \(FloatToStringPrec(away, 1)) m from it, our last jump \(FloatToStringPrec(now - this.m_vJumpedAt, 1)) s ago";
            TandemNative.Log(s"consistency: proxy \(npc.npc) was missing, spawned from the session's record (\(note))");
            TandemDegraded.Fallback("proxy respawned", s"proxy \(npc.npc) was missing: spawned from the session's record (\(note))");
          } else if first < 0.0 {
            this.SaySpawned(npc.npc, away);
          } else if !ArrayContains(lost, npc.npc) {
            TandemNative.Log(s"npcs: proxy \(npc.npc) was missing \(FloatToStringPrec(now - first, 1)) s after our world was rebuilt or our V jumped (\(FloatToStringPrec(now - this.m_vJumpedAt, 1)) s ago): spawned from the session's record, no fallback");
          }
        } else {
          ArrayPush(missing, npc.npc);
          ArrayPush(since, action == 1 ? -1.0 : first);
        }
      }
    }
    this.m_missingIds = missing;
    this.m_missingSince = since;
    this.PruneOwed(now);
  }

  // One of ours that goes to `owner` with no body here: expected, no
  // fallback. In a street car's seat it comes with that car's body
  // (NoteCarried); any other with the next check that finds it in the
  // session's record, within our range (npcs::MissingFor, as one put off).
  private func Owe(npc: Uint32, known: ref<TandemNpcKnown>, owner: Uint32) -> Void {
    if IsDefined(known) {
      this.NoteCarried(npc, known, null, owner);
    }
    if owner != 0u && !ArrayContains(this.m_carriedIds, npc) && !ArrayContains(this.m_owedIds, npc) {
      ArrayPush(this.m_owedIds, npc);
      ArrayPush(this.m_owedAt, this.m_now);
    }
  }

  // Those the record had by now are spawned, or wait as put off
  // (m_missingSince -1). It has one only once the host has said the new
  // owner: 5 s for that, then nobody shares it.
  private func PruneOwed(now: Float) -> Void {
    let i = ArraySize(this.m_owedIds) - 1;
    while i >= 0 {
      if TandemSync.IsNpcShared(this.m_owedIds[i]) || now - this.m_owedAt[i] > 5.0 {
        ArrayErase(this.m_owedIds, i);
        ArrayErase(this.m_owedAt, i);
      }
      i -= 1;
    }
  }

  // One whose spawn waited, spawned from the session's record: no fallback.
  private func SaySpawned(npc: Uint32, away: Float) -> Void {
    if ArrayContains(this.m_owedIds, npc) {
      TandemNative.Log(s"npcs: proxy \(npc) spawned, \(FloatToStringPrec(away, 1)) m from our V (handed over with no body here)");
    } else {
      TandemNative.LogDebug(s"npcs: proxy \(npc) spawned, \(FloatToStringPrec(away, 1)) m from our V (put off while farther)");
    }
  }

  // One spawned from the session's record may have a twin of ours, as one just
  // told has.
  private func WatchMissing(npc: TandemSyncNpc) -> Void {
    let owner = TandemNpcRules.OwnerOr(TandemRegions.OwnerOf(npc.npc), npc.npc);
    if TandemNpcRules.WatchTwin(TandemRegionRules.Outranks(owner, this.m_you), ArraySize(this.m_twins)) {
      this.WatchTwin(npc.npc, owner, npc.record, Vector4(npc.x, npc.y, npc.z, 1.0));
    }
  }

  // A long move of our V (fast travel, a respawn, a regroup) streams the
  // place it left out, the proxies' bodies there with it: those are spawned
  // again as always, but are no fallback (respawn-point and phone-regroup,
  // 2026-11-22: 4 bodies each; 60 s: a respawn's loading screen and the
  // downed time before it count, respawn-point 8 bodies). A loading screen
  // (the checks stop for it) streams the world again, wherever V ends up:
  // respawn-point at a point near where V fell, 2026-11-22. So does every
  // rebuild of our world (a fast travel, a respawn, a time skip): a
  // respawn's 10 s loading screen stalled the game thread in one frame,
  // EngineTime moved by less than the gap above, and three bodies of the
  // game's own, handed over in place to the guest as our V left, streamed
  // out as fallbacks (respawn-point, 2026-11-22). So does a skip of the
  // clock (the time wheel, a sleep): the game repopulates the street
  // (skip-wheel, 2026-11-22: 2 bodies). The rule: npcs::Jumped. Whether a
  // body lost now was streamed out so (npcs::Streamed).
  private func CheckJumped(now: Float) -> Bool {
    let rebuilds = TandemSync.Rebuilds();
    let placed = false;
    let moved = 0.0;
    let v = GetPlayer(this.m_game);
    if IsDefined(v) {
      let here = v.GetWorldPosition();
      placed = this.m_vAt.W > 0.0;
      moved = Vector4.Distance(here, this.m_vAt);
      this.m_vAt = here;
      this.m_vAt.W = 1.0;
    }
    let clock = Cast<Float>(TandemWorld.GameSeconds(this.m_game));
    if TandemNpcRules.Jumped(this.m_checkedAt, now, rebuilds != this.m_rebuilds, placed, moved, this.m_clockAt, clock) {
      this.m_vJumpedAt = now;
    }
    this.m_rebuilds = rebuilds;
    this.m_checkedAt = now;
    this.m_clockAt = clock;
    return TandemNpcRules.Streamed(this.m_vJumpedAt, now);
  }

  // Dead here, or for its owner, and here once our takedown of it is over
  // (TandemTakedowns.DefersDeath).
  private static func Fell(proxy: ref<TandemNpcProxy>, takedowns: ref<TandemTakedowns>) -> Bool {
    return proxy.dead || (IsDefined(takedowns) && takedowns.DeathWaits(proxy.npc));
  }

  // Our proxies against the session's record: an orphan goes, one whose body
  // is gone goes and is spawned again (the NPCs it was: the ones lost).
  private func CheckProxies(now: Float, streamed: Bool) -> array<Uint32> {
    let kept: array<ref<TandemNpcProxy>>;
    let lost: array<Uint32>;
    let takedowns = TandemTakedowns.Get(this.m_game);
    for proxy in this.m_proxies {
      let keep = true;
      // (A corpse or an unconscious body stays where it fell: the host's
      // record lets go of a knocked-out NPC too, its body is ours to keep.)
      // (npcs::Orphan, BodyGone.)
      let orphan = TandemNpcRules.Orphan(TandemNpcs.Fell(proxy, takedowns), proxy.down, TandemSync.IsNpcShared(proxy.npc), proxy.orphanSince, now);
      proxy.orphanSince = orphan.since;
      if orphan.due {
        TandemNative.Log(s"consistency: proxy \(proxy.npc) has no NPC on the host, removed");
        keep = false;
      }
      let gone = TandemNpcRules.BodyGone(keep, proxy.seenAt, IsDefined(this.ProxyBody(proxy.id)), proxy.goneSince, now);
      proxy.goneSince = gone.since;
      if gone.due {
        let whose = proxy.native ? "the game's own" : "ours";
        TandemNative.Log(s"consistency: proxy \(proxy.npc) lost its body (\(whose))\(proxy.dead ? ", corpse dropped" : ", spawned again")");
        // (A living one of the game's own, handed over in place, is the
        // game's to take back: KeepBody. Expected: one of ours follows.)
        if !streamed && (proxy.dead || !proxy.native) {
          TandemDegraded.Fallback("proxy respawned", s"proxy \(proxy.npc) lost its body (\(whose))\(proxy.dead ? ": its corpse is dropped" : "")");
        }
        keep = false;
        // (A body of the game's own that streamed out comes back as one
        // of ours.)
        if !proxy.dead {
          ArrayPush(lost, proxy.npc);
        }
      }
      if keep {
        ArrayPush(kept, proxy);
        this.CheckDownHere(proxy, takedowns, now);
        this.KeepBody(proxy);
      } else {
        this.NoteGone(proxy.npc, proxy.orphanSince > 0.0 ? "orphaned" : "lost its body");
        TandemNative.UnregisterPuppet(TandemNative.NpcPuppetId(proxy.npc));
        this.Dispose(proxy);
      }
    }
    this.m_proxies = kept;
    return lost;
  }

  // A body of the game's own kept as a proxy (an NPC of ours handed over in
  // place) is the game's to take back once our V is gone, and our V going is
  // why it was handed over: a crowd manager despawns its agents out of its
  // area (vehicles.md §13.192; a passer-by 10 s after it was handed over,
  // soak-host 2026-12-05), a spawner streams its own out. Out of sight, it
  // gets a body of ours, which nothing streams out (npcs::OwnBody); the old
  // one goes the crowd's way (Dispose).
  private func KeepBody(proxy: ref<TandemNpcProxy>) -> Void {
    if !proxy.native {
      return;
    }
    let body = this.ProxyBody(proxy.id) as GameObject;
    if !IsDefined(body) {
      return;
    }
    let movable = TandemNpcRules.Movable(proxy.ready, proxy.dead, proxy.down, proxy.seatWaits, EntityID.IsDefined(proxy.seatedIn));
    if TandemNpcRules.OwnBody(proxy.native, EntityID.IsStatic(proxy.id), movable, TandemSight.Seen(this.m_game, body, 1.8, 0.5)) {
      this.Rebody(proxy, false, "had the game's own body, which it takes back once our V is gone");
    }
  }

  // A proxy that rides a lift of our world (Lifts.reds, each tick): its
  // controller stands it in our cabin (Runtime::ViewOf). Its workspot kept it on
  // the floor it left (Jackie, All Foods, 2027-01-01): out of it until the ride
  // is over. A scene's actor keeps its owner's pose meanwhile.
  public func RidesLift(id: Uint32, now: Float) -> ref<GameObject> {
    let body = this.ReadyProxy(id);
    if !IsDefined(body) {
      return null;
    }
    this.m_anims.Rides(id, now);
    let spots = GameInstance.GetWorkspotSystem(this.m_game);
    if spots.IsActorInWorkspot(body) && !VehicleComponent.IsMountedToVehicle(this.m_game, body) {
      spots.StopNpcInWorkspot(body);
      TandemNative.HoldPuppet(TandemNative.NpcPuppetId(id), false);
      // (a workspot takes its movement controller off)
      TandemNative.AttachController(TandemNative.NpcPuppetId(id), body);
      this.m_anims.Released(id);
      TandemNative.Log(s"npcs: proxy \(id) rides a lift with its owner: out of its workspot until it stands");
    }
    return body;
  }

  // (test) The proxy nearest our V, within 3 m, put in this workspot where it
  // stands. The proxy's number, 0: none.
  public func TestSpot(path: Uint64) -> Uint32 {
    let v = GetPlayer(this.m_game);
    for proxy in this.m_proxies {
      let body = this.ReadyProxy(proxy.npc);
      if IsDefined(body) && Vector4.Distance(body.GetWorldPosition(), v.GetWorldPosition()) < 3.0 {
        let spot = TandemSpot.ComponentOf(body);
        if IsDefined(spot) && TandemNative.SetResourcePath(spot, n"workspotResource", path) {
          TandemNative.HoldPuppet(TandemNative.NpcPuppetId(proxy.npc), true);
          GameInstance.GetWorkspotSystem(this.m_game).PlayNpcInWorkspot(body, body, body, TandemNpcAnims.SpotName(), n"None", 0.3);
          return proxy.npc;
        }
      }
    }
    return 0u;
  }

  // A proxy far from where its owner says: over 20 m at once; over 3 m when
  // it stays so for 2 s and its owner sits in no workspot: a copy left
  // standing where its owner got up (17 m off, kabuki-market 2026-11-28).
  // (Drawn 0.1 s behind, a walking copy is 0.2 m behind its owner, a running
  // one 0.5.) Out of sight, or 10 s in sight (20 s when far): npcs::Stray,
  // PutBack.
  private func CheckStray(npc: TandemSyncNpc, far: ref<TandemNpcProxy>, farBody: ref<GameObject>, now: Float) -> Void {
    let told = Vector4(npc.x, npc.y, npc.z, 1.0);
    let off = Vector4.Distance(farBody.GetWorldPosition(), told);
    // (Near its place it strays for nobody, whatever holds it: nothing more
    // is asked of the engine, nor its owner's workspot looked up.)
    let maybe = TandemNpcRules.Stray(off, false, false, far.strayAt, now);
    // (In a lift it stands in our cabin, its owner's in its own game's.)
    if maybe.since <= 0.0 || TandemLiftNative.Rides(TandemNative.NpcPuppetId(npc.npc)) {
      far.strayAt = 0.0;
      return;
    }
    // A copy playing a pair with our V (a boss's finisher grab on our V:
    // research §13.209) stays in it, wherever its owner is.
    let v = GetPlayer(this.m_game);
    let spots = GameInstance.GetWorkspotSystem(this.m_game);
    let paired = IsDefined(v) && TandemNpcRules.PairedWithOurV(spots.IsActorInWorkspot(v), spots.IsActorInWorkspot(farBody), StatusEffectSystem.ObjectHasStatusEffect(farBody, t"WorkspotStatus.SyncAnimation"));
    let stray = TandemNpcRules.Stray(off, this.m_anims.OwnerInWorkspot(npc.npc), paired, far.strayAt, now);
    far.strayAt = stray.since;
    if stray.due && TandemNpcRules.PutBack(TandemSight.Seen(this.m_game, farBody, 1.8, 0.5), off, far.strayAt, now) {
      // A copy still in a workspot its owner left (or held for one)
      // does not move, put back or not: 56 to 71 m behind its owner, put
      // back every second in vain (kabuki-market, 2026-11-28). Out of
      // it and given back to the controller first.
      let puppet = farBody as ScriptedPuppet;
      let workspots = GameInstance.GetWorkspotSystem(this.m_game);
      let inSpot = IsDefined(puppet) && workspots.IsActorInWorkspot(puppet);
      if inSpot {
        workspots.StopNpcInWorkspot(puppet);
      }
      TandemNative.HoldPuppet(TandemNative.NpcPuppetId(npc.npc), false);
      // (and its movement controller back: a workspot takes it off)
      TandemNative.AttachController(TandemNative.NpcPuppetId(npc.npc), farBody);
      this.m_anims.Released(npc.npc);
      TandemNative.Log(s"consistency: proxy \(npc.npc) was \(Vector4.Distance(farBody.GetWorldPosition(), told)) m from its owner's NPC: put back\(inSpot ? " (out of a workspot its owner left)" : "")");
      GameInstance.GetTeleportationFacility(this.m_game).Teleport(farBody, told, TandemYawAngles(Rad2Deg(npc.yaw)));
      far.strayAt = 0.0;
      this.m_strays += 1;
    }
  }

  // (Check) not spawned yet, where one of ours just streamed in there.
  private func MissingAction(npc: TandemSyncNpc, action: Int32) -> Int32 {
    return action >= 2 && this.StandInWaits(npc.npc, npc.record, Vector4(npc.x, npc.y, npc.z, 1.0)) ? 0 : action;
  }

  // A spawn put off while far (npcs::SpawnFor Far): the checks spawn it
  // once it is within range, no fallback (npcs::MissingFor).
  private func PutOff(npc: Uint32) -> Void {
    let i = ArrayFindFirst(this.m_missingIds, npc);
    if i >= 0 {
      this.m_missingSince[i] = -1.0;
    } else {
      ArrayPush(this.m_missingIds, npc);
      ArrayPush(this.m_missingSince, -1.0);
    }
  }

  // Since when the host's NPC has had no proxy here (now: from now; -1:
  // it waited farther than we show, or is owed since its hand-over).
  private func MissingSince(npc: Uint32, now: Float) -> Float {
    if ArrayContains(this.m_owedIds, npc) {
      return -1.0;
    }
    let i = 0;
    while i < ArraySize(this.m_missingIds) {
      if this.m_missingIds[i] == npc {
        return this.m_missingSince[i];
      }
      i += 1;
    }
    return now;
  }

  // (tools/game.sh cmd npc count) the host's NPCs the session's record has,
  // as the plugin counts them and as the list the checks walk has them (a
  // local: an intrinsic on a call's result is not to be trusted).
  public func SharedCount() -> Int32 {
    return TandemSync.SharedNpcCount();
  }

  public func SharedListed() -> Int32 {
    let npcs = TandemSync.SharedNpcs();
    return ArraySize(npcs);
  }

  public func ProxyOf(npc: Uint32) -> ref<TandemNpcProxy> {
    return this.FindProxy(npc);
  }

  // A proxy of ours sits in `slot` of `owner`'s vehicle by its owner's word
  // (NpcSeat), seated here or not yet (Transit.reds: a partner's scene
  // ride's seats).
  public func SeatClaimed(owner: Uint32, slot: CName) -> Bool {
    for proxy in this.m_proxies {
      if !proxy.dead && proxy.seatOwner == owner && Equals(proxy.seatSlot, slot) {
        return true;
      }
    }
    return false;
  }

  private func FindProxy(npc: Uint32) -> ref<TandemNpcProxy> {
    for proxy in this.m_proxies {
      if proxy.npc == npc {
        return proxy;
      }
    }
    return null;
  }

  // The host's health on the proxy (its bar, its look when hurt). Local
  // damage never reaches proxies (Combat.reds), so this is all they take.
  private func ApplyHealth(proxy: ref<TandemNpcProxy>) -> Void {
    if proxy.health < 0.0 || proxy.dead {
      return;
    }
    let npc = this.ProxyBody(proxy.id) as ScriptedPuppet;
    if IsDefined(npc) {
      GameInstance.GetStatPoolsSystem(this.m_game).RequestSettingStatPoolValue(Cast<StatsObjectID>(proxy.id), gamedataStatPoolType.Health, MaxF(proxy.health * 100.0, 0.1), null, true);
    }
  }

  // The host's poise on the proxy (Outcomes.reds): its own finisher and
  // guard checks for our V then see the host's guard.
  public func SetPoise(npc: Uint32, poise: Float) -> Void {
    let proxy = this.FindProxy(npc);
    if IsDefined(proxy) {
      proxy.poise = poise;
      this.ApplyPoise(proxy);
    }
  }

  private func ApplyPoise(proxy: ref<TandemNpcProxy>) -> Void {
    if proxy.poise < 0.0 || proxy.dead {
      return;
    }
    let npc = this.ProxyBody(proxy.id) as ScriptedPuppet;
    if IsDefined(npc) {
      GameInstance.GetStatPoolsSystem(this.m_game).RequestSettingStatPoolValue(Cast<StatsObjectID>(proxy.id), gamedataStatPoolType.Poise, proxy.poise * 100.0, null, true);
    }
  }

  // One of ours handed over falls: our own world's body of it (Ledger.reds).
  private func NoteFell(proxy: ref<TandemNpcProxy>, body: ref<ScriptedPuppet>) -> Void {
    if proxy.native && IsDefined(body) {
      this.m_ledger.NoteFell(body, TandemRegions.PlacedOf(proxy.npc));
    }
  }

  // The host's NPC was knocked out (a non-lethal hit): the proxy goes down
  // unconscious, its body there to be hit (a lethal hit then kills it on
  // the host, NpcGone 1). Whoever knocked it out is paid the skill XP
  // queued, as for a kill; everyone else their assist.
  private func KnockOut(npc: Uint32, by: Uint32) -> Void {
    let proxy = this.FindProxy(npc);
    if !IsDefined(proxy) || proxy.dead || proxy.down {
      return;
    }
    proxy.down = true;
    this.m_ledger.Witness(TandemRegions.PlacedOf(npc));
    TandemNative.UnregisterPuppet(TandemNative.NpcPuppetId(npc));
    let body = this.ProxyBody(proxy.id) as ScriptedPuppet;
    this.NoteFell(proxy, body);
    if IsDefined(body) {
      this.ShowSeatless(proxy, body);
      StatusEffectHelper.ApplyStatusEffect(body, t"BaseStatusEffect.Unconscious");
      // A takedown still playing on it (Takedowns.reds) lays it down itself.
      let takedowns = TandemTakedowns.Get(this.m_game);
      if !IsDefined(takedowns) || !takedowns.Holds(npc) {
        this.LiesLimp(npc, body, n"tandem_knocked_out");
      }
    }
    let player = GetPlayer(this.m_game);
    if IsDefined(player) {
      if by != 0u && by == this.m_you {
        let neutralized = new TargetNeutraliziedEvent();
        neutralized.type = ENeutralizeType.Unconscious;
        neutralized.targetID = proxy.id;
        player.QueueEvent(neutralized);
        // The defeat's own reward (level XP, street cred, its bounty), as
        // the game pays a knock-out (RewardKiller, final.reds:21851): the
        // queue above is only the skill XP. Once per body (m_awarded).
        let downed = body as NPCPuppet;
        if IsDefined(downed) && !proxy.rewarded {
          proxy.rewarded = true;
          BountyManager.CompleteBounty(downed);
        }
      } else {
        let pay = new ProcessQueuedCombatExperience();
        pay.Set(player, proxy.id);
        GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"PlayerDevelopmentSystem").QueueRequest(pay);
        this.TookPart(proxy, by);
      }
    }
    TandemNative.Log(s"npcs: proxy \(npc) knocked out\(by == this.m_you ? ", by us" : "")");
  }

  // Its owner says whose hit left its NPC defeated, alive (NpcDefeat): ours
  // is paid as the game pays a defeat of its own (RewardKiller, final.reds
  // (2.50):22169: the neutralize event pays the skill XP our hits queued and
  // marks the crosshair, CompleteBounty the level XP, street cred and
  // bounty; each once per body, so a defeat our own game also saw is not
  // paid twice); another player's pays our assist.
  public func DefeatCredit(npc: Uint32, by: Uint32) -> Void {
    let proxy = this.FindProxy(npc);
    let player = GetPlayer(this.m_game);
    if !IsDefined(proxy) || proxy.dead || !IsDefined(player) {
      return;
    }
    if by != this.m_you {
      this.PayAssist(player, proxy.id);
      this.TookPart(proxy, by);
      TandemNative.Log(s"npcs: proxy \(npc) defeated by player \(by): our assist paid");
      return;
    }
    let neutralized = new TargetNeutraliziedEvent();
    neutralized.type = ENeutralizeType.Defeated;
    neutralized.targetID = proxy.id;
    player.QueueEvent(neutralized);
    let downed = this.ProxyBody(proxy.id) as NPCPuppet;
    if IsDefined(downed) && !proxy.rewarded {
      proxy.rewarded = true;
      BountyManager.CompleteBounty(downed);
    }
    TandemNative.Log(s"npcs: proxy \(npc) defeated by us: paid as the game pays its own");
  }

  // A proxy another player brought down: our V paid too if it took part
  // (Assists.reds), its next end none (`rewarded`). Not a body that fell
  // before our load.
  private func TookPart(proxy: ref<TandemNpcProxy>, by: Uint32) -> Void {
    if !proxy.retold && TandemAssists.Fell(this.m_game, this.ProxyBody(proxy.id) as NPCPuppet, proxy.npc, by, proxy.rewarded) {
      proxy.rewarded = true;
    }
  }

  // The skill XP our own hits on a body queued, paid when another player
  // finished it (an assist: a co-op choice, coop-perks.md §2.4).
  private func PayAssist(player: ref<GameObject>, body: EntityID) -> Void {
    if !IsDefined(player) {
      return;
    }
    let pay = new ProcessQueuedCombatExperience();
    pay.Set(player, body);
    GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"PlayerDevelopmentSystem").QueueRequest(pay);
  }

  // Host: a guest's strike landed on one of our NPCs (its killer, if no
  // other is named).
  public func NoteHitBy(npc: Uint32, player: Uint32) -> Void {
    let known = this.FindNpc(npc);
    if IsDefined(known) {
      known.lastHitBy = player;
      known.lastHitAt = this.m_now;
    }
  }

  // Host: our own V hit one of our shared NPCs (Combat.reds).
  // job thread safe: from the hit queue's job, it writes two times, scalars (the NPC's record's and its body's own), the latest hit's wins
  public func NoteOwnHit(id: EntityID) -> Void {
    let known = this.Find(id);
    if IsDefined(known) {
      known.lastOwnHitAt = this.m_now;
    }
    // On the engine clock, for the police (Police.reds OwnHitAt): vanilla's
    // own stamp is lost to any later frame's damage.
    let body = GameInstance.FindEntityByID(this.m_game, id) as NPCPuppet;
    if IsDefined(body) {
      body.m_tandemOwnHitAt = EngineTime.ToFloat(GameInstance.GetEngineTime(this.m_game));
    }
  }

  // Guest: any proxy, alive, down or dead (Outcomes.reds: their wounds and
  // hits are the host's). A body of ours on its way out too (TandemEntities
  // .Delete, waiting for its scene): off our lists already, it is no NPC of
  // our world to share.
  public func IsProxyEntity(id: EntityID) -> Bool {
    for proxy in this.m_proxies {
      if proxy.id == id {
        return true;
      }
    }
    return TandemWheels.BodyLeaving(id);
  }

  // Its owner says it cannot die now (NpcHealth: immortal or invulnerable).
  public func SaidProtected(npc: Uint32) -> Bool {
    let proxy = this.FindProxy(npc);
    return IsDefined(proxy) && proxy.protect;
  }

  public func AnyProxy(npc: Uint32) -> EntityID {
    let proxy = this.FindProxy(npc);
    return IsDefined(proxy) ? proxy.id : EntityID();
  }

  // The host's NPC died: so does the proxy, with the game's own death (its
  // animation, ragdoll, sounds), and it stays as a corpse until the host's
  // goes.
  // `pool`: its owner's NPC spreads one (NpcGone without kGoneNoPool).
  public func Die(npc: Uint32, killer: Uint32, pool: Bool) -> Void {
    // Our own takedown of it still plays: it dies after (Takedowns.reds).
    if TandemTakedowns.Get(this.m_game).DefersDeath(npc, killer, pool) {
      return;
    }
    let proxy = this.FindProxy(npc);
    if !IsDefined(proxy) || proxy.dead {
      return;
    }
    proxy.dead = true;
    // Its corpse is here: the ledger shows no other body for it.
    this.m_ledger.Witness(TandemRegions.PlacedOf(npc));
    this.m_anims.Drop(npc);
    TandemNative.UnregisterPuppet(TandemNative.NpcPuppetId(npc));
    let body = this.ProxyBody(proxy.id) as ScriptedPuppet;
    this.NoteFell(proxy, body);
    this.ShowSeatless(proxy, body);
    // Our kill: the game credits our V (on-kill perks, its own feedback) and
    // pays the skill XP our hits on it queued (Combat.reds): RewardKiller
    // sends our V TargetNeutraliziedEvent, which processes the queue for this
    // entity (final.reds 21851-21871, 45336-45346).
    let ours = killer != 0u && killer == this.m_you;
    if IsDefined(body) {
      this.DieHere(proxy, body, killer, pool);
    } else {
      // Its body not here yet (still spawning): it dies when it comes
      // (Ready), its pool, cuts and loot with it.
      proxy.deathOwed = true;
      proxy.deathKiller = killer;
      proxy.deathPool = pool;
      TandemNative.Log(s"npcs: proxy \(npc) died before its body came: it dies when it does");
    }
    // Someone else's kill we helped with: our share is paid too (a co-op
    // choice, coop-perks.md §2.4), and the queue does not keep it forever.
    let player = GetPlayer(this.m_game);
    if !ours && IsDefined(player) {
      let pay = new ProcessQueuedCombatExperience();
      pay.Set(player, proxy.id);
      GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"PlayerDevelopmentSystem").QueueRequest(pay);
      this.TookPart(proxy, killer);
    }
    TandemNative.Log(s"npcs: proxy \(npc) died\(ours ? ", our kill" : "")");
    if IsDefined(this.m_bosses) {
      this.m_bosses.DeathTold(npc);
    }
  }

  // A proxy's death on its body (Die; Ready for a body that came after
  // it): the game's own death, its owner's death reaction, pool and cuts,
  // its loot.
  private func DieHere(proxy: ref<TandemNpcProxy>, body: ref<ScriptedPuppet>, killer: Uint32, pool: Bool) -> Void {
    let npc = proxy.npc;
    let ours = killer != 0u && killer == this.m_you;
    // Its blood pool waits for its lay (Corpses.reds): under the body
    // where its owner's lies, when its owner's has one.
    TandemCorpses.Bleeds(this.m_game, npc, body, pool);
    // Paid already for its defeat (maybe on another body): the kill's
    // RewardKiller finds its bounty awarded, as on its owner's game.
    let paid = body as NPCPuppet;
    if proxy.rewarded && IsDefined(paid) {
      paid.SetBountyAwarded(true);
    }
    if proxy.retold {
      // (Nothing in its hands to drop beside it, and no death played below: it
      // fell before our load.)
      GameInstance.GetTransactionSystem(this.m_game).RemoveAllItems(body);
    }
    body.Kill(ours ? GetPlayer(this.m_game) : null, proxy.retold, false);
    // Its owner's cut waiting for this death, in the frame of its Kill as
    // on its owner's game (TandemOutcomes.ShowWounds).
    let outcomes = TandemOutcomes.Of(this.m_game);
    if IsDefined(outcomes) {
      outcomes.ShowWounds(proxy, this, this.m_now);
    }
    // Its death animation or ragdoll is the host's NPC's (a brain-off
    // body plays none of its own: HitReactions.reds).
    let reactions = TandemReactionsSync.Of(this.m_game);
    if IsDefined(reactions) {
      reactions.Died(npc);
    }
    // Its loot is ours to roll, as any corpse's (Loot.reds).
    if proxy.retold {
      TandemLoot.Emptied(this.m_game, proxy.id);
    } else {
      TandemLoot.Corpse(this.m_game, proxy.id);
    }
  }

  // (test) The nearest live proxy to a point that V may hit (the game
  // ignores hits on friendly NPCs: FriendlyFireIgnored). One another game
  // announced comes before one of ours it runs now: an NPC of ours its V's
  // region took over (regions.md, kKeep and kTake) stood nearer than the
  // partner's own, and the strike meant for those went to it
  // (regions-meet, regions-npc-fight 2026-12-21).
  public func NearestProxy(at: Vector4) -> ref<ScriptedPuppet> {
    return this.NearestOf(at, false);
  }

  // (pilot, "npc punch ganger") The nearest proxy standing: not dead, not
  // knocked out; a civilian only when no other stands (pair-arms
  // 2026-12-05: a homeless man 4 m off, not the ganger the host spawned,
  // its kill a police matter).
  public func NearestStandingProxy(at: Vector4) -> ref<ScriptedPuppet> {
    return this.NearestOf(at, true);
  }

  private func NearestOf(at: Vector4, standing: Bool) -> ref<ScriptedPuppet> {
    let best: ref<ScriptedPuppet>;
    let bestDistance = 1000000.0;
    let player = GetPlayer(this.m_game);
    for proxy in this.m_proxies {
      let npc = this.ProxyBody(proxy.id) as ScriptedPuppet;
      if !proxy.dead && !(standing && proxy.down) && IsDefined(npc) && NotEquals(GameObject.GetAttitudeBetween(npc, player), EAIAttitude.AIA_Friendly) {
        let civilian = standing && (npc.IsCharacterCivilian() || npc.IsCrowd());
        let ours = TandemRegions.Announcer(proxy.npc) == TandemNative.You();
        let distance = Vector4.Distance(npc.GetWorldPosition(), at) + (civilian ? 10000.0 : 0.0) + (ours ? 5000.0 : 0.0);
        if distance < bestDistance {
          bestDistance = distance;
          best = npc;
        }
      }
    }
    return best;
  }

  // (test, WorldCommands.reds "npc down here") the nearest proxy put down
  // here alone, as an effect of ours would: Unconscious with no instigator
  // (never sent to its owner: TandemCombat.ForwardEffect) and its ragdoll.
  // CheckDownHere gives it a new body standing 5 s on (npcs.md, "Outcomes").
  public func DownHereTest(at: Vector4) -> Void {
    let body = this.NearestProxy(at);
    if !IsDefined(body) {
      TandemNative.Log("npc down here: no proxy");
      return;
    }
    StatusEffectHelper.ApplyStatusEffect(body, t"BaseStatusEffect.Unconscious");
    body.QueueEvent(CreateForceRagdollEvent(n"tandem_test"));
    TandemNative.Log(s"npc down here: proxy \(this.NpcOf(body.GetEntityID()))");
  }

  // (test, WorldCommands.reds "npc defeat [off]") the nearest NPC we run
  // lies defeated, alive, as a fist fight leaves one (DefeatedWithRecover),
  // or the nearest one lying so gets up: SayHealth says it to the others
  // (NpcHealth kNpcDefeated; npcs.md, "Outcomes").
  // (test, "npc punch N by npc") The nearest NPC we run that stands, no
  // civilian (null: none): the attacker of an NPC's hit on a proxy.
  public func NearestOwn(at: Vector4) -> ref<ScriptedPuppet> {
    let best: ref<ScriptedPuppet>;
    let bestDistance = 1000000.0;
    for known in this.m_known {
      let body = GameInstance.FindEntityByID(this.m_game, known.id) as ScriptedPuppet;
      if !known.dead && IsDefined(body) && !body.IsDead() && !body.IsCharacterCivilian() {
        let distance = Vector4.Distance(body.GetWorldPosition(), at);
        if distance < bestDistance {
          best = body;
          bestDistance = distance;
        }
      }
    }
    return best;
  }

  public func DefeatTest(at: Vector4, off: Bool, by: Uint32) -> Void {
    let best: ref<NPCPuppet>;
    let bestNpc = 0u;
    let bestDistance = 1000000.0;
    for known in this.m_known {
      let body = GameInstance.FindEntityByID(this.m_game, known.id) as NPCPuppet;
      if !known.dead && IsDefined(body) && !body.IsDead() && Equals(ScriptedPuppet.IsDefeated(body), off) {
        let distance = Vector4.Distance(body.GetWorldPosition(), at);
        if distance < bestDistance {
          best = body;
          bestNpc = known.npc;
          bestDistance = distance;
        }
      }
    }
    if !IsDefined(best) {
      TandemNative.Log(s"npc defeat: no NPC of ours \(off ? "lying defeated" : "standing")");
      return;
    }
    if off {
      StatusEffectHelper.RemoveStatusEffect(best, t"BaseStatusEffect.DefeatedWithRecover");
    } else {
      // "npc defeat by N": as if that player's hit did it (DefeatedBy).
      if by != 0u {
        this.NoteActor(bestNpc, by);
      }
      StatusEffectHelper.ApplyStatusEffect(best, t"BaseStatusEffect.DefeatedWithRecover");
    }
    TandemNative.Log(s"npc defeat: npc \(bestNpc) \(off ? "gets up" : "lies defeated")");
  }

  // (test, TestQuery.reds "npc N outcome") its body here as npcs::Outcome
  // reads it (OutcomeHere): up, down (unconscious, defeated or laid limp) or
  // dead; none without a body.
  public func OutcomeOf(npc: Uint32) -> String {
    let proxy = this.FindProxy(npc);
    let known = this.FindNpc(npc);
    let body: ref<ScriptedPuppet>;
    if IsDefined(proxy) {
      body = this.ProxyBody(proxy.id) as ScriptedPuppet;
    } else if IsDefined(known) {
      body = GameInstance.FindEntityByID(this.m_game, known.id) as ScriptedPuppet;
    }
    if !IsDefined(body) {
      return "none";
    }
    let here = IsDefined(proxy) ? this.OutcomeHere(proxy, body) : body.IsDead() ? 2 : ScriptedPuppet.IsUnconscious(body) || ScriptedPuppet.IsDefeated(body) ? 1 : 0;
    return here == 2 ? "dead" : here == 1 ? "down" : "up";
  }

  // (test, street list) One of ours on our screen only for now, the shared
  // ones as many as a game can show (SayBudget).
  public func WaitsForBudget(id: EntityID) -> Bool {
    return this.m_budgetCut + this.m_budgetWait > 0 && this.NpcOf(id) == 0u;
  }

  // A shared NPC's session id by its entity, dead or alive (one we run, or
  // a proxy), 0: none; and back (Takedowns.reds).
  public func NpcOf(id: EntityID) -> Uint32 {
    let known = this.Find(id);
    if IsDefined(known) {
      return known.npc;
    }
    for proxy in this.m_proxies {
      if proxy.id == id {
        return proxy.npc;
      }
    }
    return 0u;
  }

  // The placed NPC a body the death ledger laid stands for (none: no such body).
  public func LaidFor(id: EntityID) -> EntityID {
    return this.m_ledger.LaidFor(id);
  }

  public func EntityOf(npc: Uint32) -> EntityID {
    let known = this.FindNpc(npc);
    if IsDefined(known) {
      return known.id;
    }
    let proxy = this.FindProxy(npc);
    if IsDefined(proxy) {
      return proxy.id;
    }
    let none = EntityID.FromHash(0ul);
    return none;
  }

  // Regions: we run this shared NPC (false: a proxy, or none), by its
  // session id or its entity. What "TandemNative.IsHost()" used to stand for
  // wherever an NPC is concerned.
  public func Owns(npc: Uint32) -> Bool {
    return npc != 0u && IsDefined(this.FindNpc(npc));
  }

  public func OwnsEntity(id: EntityID) -> Bool {
    return IsDefined(this.Find(id));
  }

  // The NPC a proxy stands for (0: not a live proxy). Combat.reds sends hits
  // on it to the host instead of applying them.
  public func NpcOfProxy(id: EntityID) -> Uint32 {
    for proxy in this.m_proxies {
      if proxy.id == id && !proxy.dead {
        return proxy.npc;
      }
    }
    return 0u;
  }

  // Quickhacks (Hacks.reds): the entity of a live session NPC (the real
  // one when we run it, else its proxy), and the other way round.
  public func EntityOfNpc(npc: Uint32) -> EntityID {
    let known = this.FindNpc(npc);
    if IsDefined(known) {
      return known.id;
    }
    let proxy = this.FindProxy(npc);
    return IsDefined(proxy) && !proxy.dead ? proxy.id : EntityID();
  }

  // Our own NPC held back behind the proxy of the same placed NPC (a twin:
  // MergeTwins, AdmitNew's HoldTwin): the NPC that proxy stands for (0:
  // none). A scene of ours plays our own copy of its actor, hidden there
  // (Listen.reds: a guest talking to a vendor the host runs).
  public func NpcOfTwin(id: EntityID) -> Uint32 {
    if !ArrayContains(this.m_hiddenIds, id) {
      return 0u;
    }
    // Lent to our V: under the NPC of the proxy that stood in for it.
    let lent = ArrayFindFirst(this.m_lentIds, id);
    if lent >= 0 {
      return this.m_lentProxies[lent];
    }
    let own = GameInstance.FindEntityByID(this.m_game, id) as ScriptedPuppet;
    let placed = TandemPlaced.IdOf(own);
    if !EntityID.IsDefined(placed) {
      return 0u;
    }
    // Of a community entry's several: the nearest proxy of it.
    let at = own.GetWorldPosition();
    let best = 0u;
    let bestAt = -1.0;
    for proxy in this.m_proxies {
      if !proxy.native && !proxy.dead && TandemRegions.OfEntry(TandemRegions.PlacedOf(proxy.npc), placed) {
        let body = GameInstance.FindEntityByID(this.m_game, proxy.id);
        let metres = IsDefined(body) ? Vector4.Distance(body.GetWorldPosition(), at) : 10000.0;
        if bestAt < 0.0 || metres < bestAt {
          best = proxy.npc;
          bestAt = metres;
        }
      }
    }
    return best;
  }

  public func NpcOfEntity(id: EntityID) -> Uint32 {
    let known = this.Find(id);
    if IsDefined(known) {
      return known.dead ? 0u : known.npc;
    }
    return this.NpcOfProxy(id);
  }

  // (consistency) A proxy went: how, and when.
  private func NoteGone(npc: Uint32, why: String) -> Void {
    let i = ArrayFindFirst(this.m_goneIds, npc);
    if i < 0 {
      if ArraySize(this.m_goneIds) >= 64 {
        ArrayErase(this.m_goneIds, 0);
        ArrayErase(this.m_goneAt, 0);
        ArrayErase(this.m_goneWhy, 0);
      }
      ArrayPush(this.m_goneIds, npc);
      ArrayPush(this.m_goneAt, this.m_now);
      ArrayPush(this.m_goneWhy, why);
    } else {
      this.m_goneAt[i] = this.m_now;
      this.m_goneWhy[i] = why;
    }
  }

  private func GoneNote(npc: Uint32, now: Float) -> String {
    let i = ArrayFindFirst(this.m_goneIds, npc);
    if i < 0 {
      return "no proxy of it went before";
    }
    return s"its last proxy \(this.m_goneWhy[i]) \(FloatToStringPrec(now - this.m_goneAt[i], 1)) s before";
  }

  private func Remove(npc: Uint32) -> Void {
    this.NoteGone(npc, "removed");
    let kept: array<ref<TandemNpcProxy>>;
    this.m_levels.Forget(npc);
    this.m_scaling.Forget(npc);
    for proxy in this.m_proxies {
      if proxy.npc == npc {
        this.m_anims.Drop(npc);
        TandemNative.UnregisterPuppet(TandemNative.NpcPuppetId(npc));
        let body = this.ProxyBody(proxy.id) as GameObject;
        if IsDefined(body) && !proxy.dead && TandemSight.Seen(this.m_game, body, 1.8, 0.5) {
          this.m_popOut += 1;
        }
        if proxy.seatWaits {
          // (read by tools/run-judge.py)
          TandemNative.LogDebug(s"npcs: proxy \(npc) gone, not seen in a seat");
        }
        if proxy.native {
          this.Dispose(proxy);
        } else if EntityID.IsDefined(proxy.seatedIn) && IsDefined(body) {
          // Out of its seat first, deleted once off it (ProcessLeaving).
          // (Said: its car's copy has one rider fewer from now on.)
          TandemNative.LogDebug(s"npcs: proxy \(npc) leaves its seat \(NameToString(proxy.seatedSlot)) of player \(proxy.seatOwner)'s vehicle: no longer shared");
          TandemVehicles.LeaveSeatSpot(this.m_game, body, proxy.seatedIn);
          TandemVehicles.Unseat(this.m_game, body, proxy.seatedIn, proxy.seatedSlot);
          TandemNative.HoldPuppet(TandemNative.NpcPuppetId(npc), false);
          let leaving = new TandemNpcLeaving();
          leaving.id = proxy.id;
          leaving.at = this.m_now;
          ArrayPush(this.m_leaving, leaving);
        } else if !proxy.dead || !TandemLoot.LeaveCorpse(this.m_game, proxy.id) {
          // A corpse leaves what it still holds as a loot bag (Loot.reds).
          TandemEntities.Delete(proxy.id);
        }
      } else {
        ArrayPush(kept, proxy);
      }
    }
    this.m_proxies = kept;
  }

  // Guest: our own hit takes the last of a proxy's health here
  // (Combat.reds DealOnProxy). The proxy never dies or goes down on its own:
  // its owner's game alone decides (npcs.md, "Outcomes"), applying the hit's
  // damage as our game measured it to its own health. Its word follows: a
  // death (Die: our kill, the on-kill perks, the skill XP), a knock-out
  // (KnockOut), or its health, alive (a proxy with less health here than its
  // owner's NPC, pair-arms 2026-12-05). Until then it stands, as an immortal
  // NPC at its floor would.
  public func LastOfHealth(npc: Uint32, damage: Float, health: Float, knockOut: Bool) -> Void {
    let proxy = this.FindProxy(npc);
    if !IsDefined(proxy) || proxy.dead || proxy.down {
      return;
    }
    let max = GameInstance.GetStatPoolsSystem(this.m_game).GetStatPoolMaxPointValue(Cast<StatsObjectID>(proxy.id), gamedataStatPoolType.Health);
    let what = proxy.protect ? "it cannot die on its owner's game" : knockOut ? "a knock-out if its owner agrees" : "a kill if its owner agrees";
    TandemNative.LogDebug(s"npcs: proxy \(npc) takes our \(knockOut ? "non-lethal" : "lethal") hit of \(damage) at \(health) of \(max) health here (its owner's at \(proxy.health * 100.0) %): \(what); it stands until its owner's word");
  }

  // Down here (an effect or a takedown that ran on our proxy) with no word
  // of it from its owner, whose NPC stands: a new body (npcs::DownHere).
  private func CheckDownHere(proxy: ref<TandemNpcProxy>, takedowns: ref<TandemTakedowns>, now: Float) -> Void {
    let here = this.OutcomeHere(proxy, this.ProxyBody(proxy.id) as ScriptedPuppet);
    let held = IsDefined(takedowns) && takedowns.Holds(proxy.npc);
    let down = TandemNpcRules.DownHere(proxy.ready, proxy.dead, proxy.down, proxy.limp, here, held, proxy.downHereAt, now);
    proxy.downHereAt = down.since;
    if down.due {
      this.Rebody(proxy, false, s"down here (\(here == 2 ? "dead" : "down")) with no word of it in 5 s, standing on its owner's game");
    }
  }

  // What our proxy's body is here (npcs::Outcome: 0 up, 1 down alive, 2
  // dead): the game's own state, or limp for its owner's defeat.
  private func OutcomeHere(proxy: ref<TandemNpcProxy>, body: ref<ScriptedPuppet>) -> Int32 {
    if !IsDefined(body) {
      return 0;
    }
    if body.IsDead() {
      return 2;
    }
    return ScriptedPuppet.IsUnconscious(body) || ScriptedPuppet.IsDefeated(body) || proxy.limp ? 1 : 0;
  }

  // Its owner's NPC lies defeated, alive (NpcHealth's kNpcDefeated), or got
  // up (a fist fight's DefeatedWithRecover): our body lies limp with it (no
  // status of the game's own: a Defeated status would reward its killer
  // here, HandleDefeated), or a new body stands where it lay (one laid limp
  // cannot get up: npcs::ShowOutcome).
  // script logic: the rule is core's ShowOutcome; the rest guards the body's
  // calls and says which outcome was shown
  private func FollowDefeat(proxy: ref<TandemNpcProxy>, defeated: Bool) -> Void {
    let was = proxy.defeated;
    proxy.defeated = defeated;
    if Equals(was, defeated) || proxy.dead || proxy.down {
      return;
    }
    let body = this.ProxyBody(proxy.id) as ScriptedPuppet;
    let shown = TandemNpcRules.ShowOutcome(this.OutcomeHere(proxy, body), defeated ? 1 : 0);
    // (Down with it already, its own defeat limit reached by its owner's
    // 0.1 %: limp all the same, never brought back while its owner's lasts.)
    proxy.limp = defeated;
    if shown == 1 {
      let takedowns = TandemTakedowns.Get(this.m_game);
      if IsDefined(body) && (!IsDefined(takedowns) || !takedowns.Holds(proxy.npc)) {
        this.LiesLimp(proxy.npc, body, n"tandem_defeated");
      }
      TandemNative.Log(s"npcs: proxy \(proxy.npc) lies defeated, as on its owner's game");
    } else if shown == 0 && defeated {
      // Down here already (defeated, unconscious or limp before its
      // owner's word): the same outcome, said all the same
      // (pair-car-gunfight-guest 15:19 read no line for it, 2026-12-06).
      TandemNative.Log(s"npcs: proxy \(proxy.npc) lies defeated, as on its owner's game (down here already)");
    } else if shown == 3 {
      this.Rebody(proxy, false, "got up on its owner's game");
    }
  }

  // A new body knocked out on its owner's game, unconscious once it has had
  // half a second (as the ledger's bodies, Ledger.reds Lay): the status put
  // on it the tick it existed did not take, and it stood (outcomes-kill-
  // knockout, 2026-12-05). Again each second while it does not, 5 times.
  private func LayDown(proxy: ref<TandemNpcProxy>, npc: ref<ScriptedPuppet>, now: Float) -> Void {
    if ScriptedPuppet.IsUnconscious(npc) {
      proxy.ready = true;
      TandemNative.Log(s"npcs: proxy \(proxy.npc)'s new body lies unconscious (\(proxy.layTries) tries)");
      return;
    }
    if now - proxy.seenAt < 0.5 || now - proxy.laidAt < 1.0 {
      return;
    }
    if proxy.layTries >= 5 {
      proxy.ready = true;
      TandemNative.Log(s"npcs: proxy \(proxy.npc)'s new body is not unconscious after 5 tries: left as it lies");
      return;
    }
    proxy.layTries += 1;
    proxy.laidAt = now;
    StatusEffectHelper.ApplyStatusEffect(npc, t"BaseStatusEffect.Unconscious");
    this.LiesLimp(proxy.npc, npc, n"tandem_knocked_out");
  }

  // Down on its owner's game, alive: slumped in its seat, else a ragdoll.
  private func LiesLimp(npc: Uint32, body: ref<ScriptedPuppet>, why: CName) -> Void {
    let reactions = TandemReactionsSync.Of(this.m_game);
    if !IsDefined(reactions) || !reactions.KnockedOut(npc, body as NPCPuppet) {
      body.QueueEvent(CreateForceRagdollEvent(why));
    }
  }

  // The body a new one replaces: out of its seat first, as Remove's. Its
  // deletion waits, and one of the game's own is only hidden: still in the
  // seat, it sent a driver's new body to another one, for good.
  private func LeaveOldBody(proxy: ref<TandemNpcProxy>, old: ref<GameObject>) -> Void {
    let seated = EntityID.IsDefined(proxy.seatedIn) && IsDefined(old);
    if seated {
      TandemVehicles.LeaveSeatSpot(this.m_game, old, proxy.seatedIn);
      TandemVehicles.Unseat(this.m_game, old, proxy.seatedIn, proxy.seatedSlot);
    }
    if seated && !proxy.native {
      let leaving = new TandemNpcLeaving();
      leaving.id = proxy.id;
      leaving.at = this.m_now;
      ArrayPush(this.m_leaving, leaving);
    } else {
      this.Dispose(proxy);
    }
  }

  // A new body for a proxy whose own cannot show its owner's outcome (a kill
  // we showed first that its owner did not make, or made a knock-out; a
  // body down here that stands there): spawned where the old one lay,
  // standing, or laid down unconscious once it exists (Ready). (What a kill
  // gave our V stays given.)
  private func Rebody(proxy: ref<TandemNpcProxy>, down: Bool, why: String) -> Void {
    let old = this.ProxyBody(proxy.id) as GameObject;
    let player = GetPlayer(this.m_game);
    if !IsDefined(old) && !IsDefined(player) {
      return; // no body nor V to place it by (a loading screen): asked again later
    }
    let spec = new DynamicEntitySpec();
    spec.recordID = proxy.record;
    spec.appearanceName = proxy.appearance;
    if IsDefined(old) {
      spec.position = old.GetWorldPosition();
      spec.orientation = old.GetWorldOrientation();
    } else {
      spec.position = player.GetWorldPosition();
    }
    spec.alwaysSpawned = true;
    spec.persistState = false;
    spec.persistSpawn = false;
    spec.spawnInView = true;
    spec.active = true;
    ArrayPush(spec.tags, n"Tandem.Proxy");
    // Its workspot component, as SpawnProxy's: a body of the game's own
    // handed over in place was never spawned by us, its record never
    // watched, and its new body stood while its owner sat (pair-world
    // 2026-12-05). The old body's workspot and hold go with it.
    this.m_anims.WatchRecord(proxy.record);
    this.m_anims.NewBody(proxy.npc);
    this.LeaveOldBody(proxy, old);
    proxy.native = false;
    proxy.id = TandemEntities.Create(spec);
    TandemNative.WantVariant(proxy.id, proxy.variant);
    proxy.ready = false;
    proxy.seenAt = 0.0;
    // (seen: a seat it still waits for hides it again, WaitUnseen; and its
    // controller let go, which the wait or the seat held: one that left its car
    // or fought next stood frozen)
    if proxy.seatWaits || EntityID.IsDefined(proxy.seatedIn) {
      TandemNative.HoldPuppet(TandemNative.NpcPuppetId(proxy.npc), false);
    }
    proxy.seatWaits = false;
    proxy.seatAwake = false;
    // The old body had the seat: this one is to be seated from its coming, not
    // once the seat is found lost (it stood by its car meanwhile).
    if EntityID.IsDefined(proxy.seatedIn) {
      proxy.seatedIn = EntityID.FromHash(0ul);
      proxy.seatChanged = true;
      proxy.seatRetryAt = 0.0;
      proxy.seatSatAt = 0.0;
      proxy.seatLostAt = 0.0;
    }
    proxy.dead = false;
    proxy.deathOwed = false;
    proxy.down = down;
    proxy.limp = false;
    proxy.downHereAt = 0.0;
    proxy.laidAt = 0.0;
    proxy.layTries = 0;
    // Its owner's cuts again on the new body, once it is there (Ready).
    proxy.woundsShown = 0;
    proxy.recut = false;
    // A new body: our level, health and defence modifiers went with the old
    // one.
    proxy.levelMod = null;
    proxy.levelShift = 0.0;
    proxy.healthMod = null;
    proxy.healthFit = 1.0;
    proxy.armorMod = null;
    proxy.armorFit = 0.0;
    proxy.blastMod = null;
    proxy.blastFit = 0.0;
    TandemNative.Log(s"npcs: proxy \(proxy.npc) \(why): a new body, \(down ? "lying unconscious" : "standing")");
  }

  // Guest: the host's NPCs as shown here (Stealth.reds: their detection of us).
  public func Proxies() -> array<ref<TandemNpcProxy>> {
    return this.m_proxies;
  }

  // (Time.reds) The live NPCs this game runs, and their entities in the
  // same order: their owner slows them inside a time bubble.
  public func TimeIds() -> array<Uint32> {
    let out: array<Uint32>;
    for known in this.m_known {
      if !known.dead {
        ArrayPush(out, known.npc);
      }
    }
    return out;
  }

  public func TimeEntities() -> array<EntityID> {
    let out: array<EntityID>;
    for known in this.m_known {
      if !known.dead {
        ArrayPush(out, known.id);
      }
    }
    return out;
  }

  // The live proxies this game shows, and their entities in the same order:
  // animated at the speed their owner's bubble gives them (Police.reds: which
  // of them are officers that see our V).
  public func ProxyIds() -> array<Uint32> {
    let out: array<Uint32>;
    for proxy in this.m_proxies {
      if !proxy.dead {
        ArrayPush(out, proxy.npc);
      }
    }
    return out;
  }

  public func ProxyEntities() -> array<EntityID> {
    let out: array<EntityID>;
    for proxy in this.m_proxies {
      if !proxy.dead {
        ArrayPush(out, proxy.id);
      }
    }
    return out;
  }

  // The shared NPCs here: the ones we run and the proxies we show.
  public func Count() -> Int32 {
    return ArraySize(this.m_known) + ArraySize(this.m_proxies);
  }

  public func OwnedCount() -> Int32 {
    return ArraySize(this.m_known);
  }

  public func ProxyCount() -> Int32 {
    return ArraySize(this.m_proxies);
  }

  public func Clear() -> Void {
    this.RoundDrop();
    for proxy in this.m_proxies {
      TandemNative.UnregisterPuppet(TandemNative.NpcPuppetId(proxy.npc));
      this.Unseat(proxy);
      this.Dispose(proxy);
    }
    ArrayClear(this.m_proxies);
    ArrayClear(this.m_known);
    ArrayClear(this.m_fallen);
    this.m_anims.Clear();
  }

  // ---- regions: hand-overs (docs/architecture/regions.md §4) ----

  // Those whose body was not here as they were handed to us, once it is.
  private func TakeLate() -> Void {
    let takes = this.m_takes;
    let since = this.m_takesAt;
    ArrayClear(this.m_takes);
    ArrayClear(this.m_takesAt);
    let i = 0;
    while i < ArraySize(takes) {
      this.TakeOrWait(takes[i], since[i]);
      i += 1;
    }
  }

  // Taken, unless its body is still to come: its spawn waits for a copy of
  // ours to go (m_waiting: done now), or loads.
  private func TakeOrWait(event: TandemRegionEvent, since: Float) -> Void {
    this.DropTake(event.npc);
    if TandemRegions.OwnerOf(event.npc) != this.m_you {
      return; // handed on, or inherited, while it waited
    }
    this.SpawnWaiting(event.npc);
    let proxy = this.FindProxy(event.npc);
    let body = IsDefined(proxy) ? this.ProxyBody(proxy.id) : null;
    if TandemNpcRules.TakeWaits(IsDefined(body) && body.IsAttached(), IsDefined(proxy) && !proxy.dead, this.m_now - since) {
      ArrayPush(this.m_takes, event);
      ArrayPush(this.m_takesAt, since);
    } else {
      this.Take(event);
    }
  }

  // A hand-over to us that waits is not to be taken any more.
  private func DropTake(npc: Uint32) -> Void {
    let i = ArraySize(this.m_takes) - 1;
    while i >= 0 {
      if this.m_takes[i].npc == npc {
        ArrayErase(this.m_takes, i);
        ArrayErase(this.m_takesAt, i);
      }
      i -= 1;
    }
  }

  // What waits about this one (FollowEvents), done now.
  private func SpawnWaiting(npc: Uint32) -> Void {
    let events = this.m_waiting;
    ArrayClear(this.m_waiting);
    for event in events {
      if event.npc == npc {
        this.FollowEvent(event, this.m_now);
      } else {
        ArrayPush(this.m_waiting, event);
      }
    }
  }

  private func TakeRegionEvents(now: Float) -> Void {
    this.TakeLate();
    for event in TandemRegions.TakeEvents() {
      if event.kind == 1 {
        this.Give(event.npc, event.player);
      } else if event.kind == 2 {
        this.TakeOrWait(event, this.m_now);
      } else if event.kind == 3 && event.was == this.m_you {
        this.Lost(event.npc, event.player);
      }
    }
  }

  // The host asks us to hand one of our NPCs over to `to` (our V is leaving
  // it, theirs is near). Its state is read, its brain switched off, and its
  // body stays here as the proxy of what is now their NPC: nothing pops.
  private func Give(npc: Uint32, to: Uint32) -> Void {
    this.DropTake(npc);
    let none: array<TweakDBID>;
    let noTimes: array<Float>;
    let noStacks: array<Int32>;
    let known = this.FindNpc(npc);
    let body = IsDefined(known) ? GameInstance.FindEntityByID(this.m_game, known.id) as ScriptedPuppet : null;
    if !IsDefined(known) || !IsDefined(body) {
      // Nothing of it here to read (it streamed out with us): they take it
      // as their proxy shows it (flag 8: blind). We are owed one of it.
      this.Owe(npc, known, to);
      this.ForgetKnown(npc);
      this.m_anims.Forget(npc);
      TandemRegions.Give(npc, to, 0.0, 0.0, 0.0, 0.0, -1.0, -1.0, 8, 0u, 0, 0, 0, none, noTimes, noStacks);
      TandemNative.Log(s"regions: handover out: npc \(npc) to player \(to), no body here (blind)");
      return;
    }
    // Ours for now: a corpse or a body knocked out stays where it fell; a
    // quest NPC, one held, in a takedown or seated is not to be moved; nor
    // while our V is in another world.
    let takedowns = TandemTakedowns.Get(this.m_game);
    let pinned = TandemRegionRules.Pinned(body);
    let takedown = false;
    if IsDefined(takedowns) {
      takedown = takedowns.Holds(npc);
    }
    // Knocked out without a hit (a takedown): its slice may not have noted
    // it yet (KnockedOut).
    let down = known.down || ScriptedPuppet.IsUnconscious(body);
    if TandemNpcRules.GiveRefused(TandemRegions.Holds(this.m_you), known.dead, down, body.IsDead(), pinned, EntityID.IsDefined(known.seatVehicle), takedown, TandemElsewhere.AwayFromBody(this.m_game)) {
      if pinned {
        TandemRegions.Pin(npc);
      }
      TandemRegions.Refuse(npc);
      TandemNative.Log(s"regions: handover of npc \(npc) to player \(to) refused\(pinned ? " (pinned)" : "")");
      return;
    }
    let id = known.id;
    let pools = GameInstance.GetStatPoolsSystem(this.m_game);
    let health = pools.GetStatPoolValue(Cast<StatsObjectID>(id), gamedataStatPoolType.Health, true) / 100.0;
    let poise = pools.GetStatPoolValue(Cast<StatsObjectID>(id), gamedataStatPoolType.Poise, true) / 100.0;
    let flags = TandemNpcRules.HandFlags(NPCPuppet.IsInCombat(body), ScriptedPuppet.IsDefeated(body));
    // Whom it fights (the new owner first) and whom it is hostile to, per V
    // (index i: player i + 1).
    let player = GetPlayer(this.m_game);
    let watched = this.Watched(player);
    let fights: array<Bool>;
    let hostile: array<Bool>;
    for v in watched {
      let fighting = false;
      let against = false;
      if IsDefined(v) {
        fighting = NPCPuppet.IsInCombatWithTarget(body, v);
        against = Equals(GameObject.GetAttitudeBetween(body, v), EAIAttitude.AIA_Hostile);
      }
      ArrayPush(fights, fighting);
      ArrayPush(hostile, against);
    }
    let target = TandemNpcRules.FightTarget(fights, to);
    let hostileTo = TandemNpcRules.HostileMask(hostile);
    let anger = TandemAnger.Of(this.m_game);
    let drawnIn = IsDefined(anger) ? anger.HandedOut(id, hostile, this.m_you) : 0;
    // Its status effects that run out (burning, poison, a stun): the ones
    // with time left, as many as a message carries.
    let effects: array<TweakDBID>;
    let remaining: array<Float>;
    let stacks: array<Int32>;
    for effect in StatusEffectHelper.GetAppliedEffects(body) {
      let left = effect.GetRemainingDuration();
      let record = effect.GetRecord();
      if IsDefined(record) && TandemNpcRules.CarriesEffect(left, ArraySize(effects)) {
        ArrayPush(effects, record.GetID());
        ArrayPush(remaining, left);
        ArrayPush(stacks, Cast<Int32>(effect.GetStackCount()));
      }
    }
    let at = body.GetWorldPosition();
    let highLevel = EnumInt(body.GetHighLevelStateFromBlackboard());
    // Brain off; our controller moves it from the new owner's states.
    TandemProxies.Pacify(body);
    let proxy = new TandemNpcProxy();
    proxy.npc = npc;
    proxy.id = id;
    proxy.native = !known.managed;
    proxy.post = known.post;
    proxy.health = health;
    proxy.poise = poise;
    proxy.record = body.GetRecordID();
    proxy.appearance = body.GetCurrentAppearanceName();
    // Its rig is loaded: the controller goes on at the next pass.
    proxy.seenAt = this.m_now - 2.0;
    // Our level modifier stays on the body, the proxy's now (the new
    // owner's word moves it).
    this.m_levels.ToProxy(known, proxy);
    ArrayPush(this.m_proxies, proxy);
    this.ForgetKnown(npc);
    this.m_anims.Forget(npc);
    // Its modifiers stay on the body: the count we said is the new owner's
    // until it says its own.
    this.m_scaling.Handed(npc);
    TandemRegions.Give(npc, to, at.X, at.Y, at.Z, Deg2Rad(body.GetWorldYaw()), health, poise, flags, target, hostileTo, drawnIn, highLevel, effects, remaining, stacks);
    TandemNative.Log(s"regions: handover out: npc \(npc) to player \(to), health \(health), effects \(ArraySize(effects)), target player \(target)");
  }

  // test reset: the NPCs we run that another player announced (handed over
  // or inherited from a mock player, a chaser among them) are deleted: they
  // outlive the scenario and, nobody else up, kill our V at the test field.
  // One we announced too, handed out and back: it wears a body we spawned,
  // without the test's tag (a provoked test ganger stabbed our V dead before
  // the next pair's join, pair-vendors-apart 2026-12-26).
  // The scan reports them gone.
  public func DeleteInheritedForTests() -> Int32 {
    let entities = GameInstance.GetDynamicEntitySystem();
    let deleted = 0;
    for known in this.m_known {
      let announcer = known.npc / 16777216u + 1u;
      if this.m_you != 0u && (announcer != this.m_you || known.managed) && EntityID.IsDefined(known.id) {
        TandemEntities.Delete(known.id);
        deleted += 1;
      }
    }
    return deleted;
  }

  // An NPC we showed as a proxy is ours to run from now (handed over, or
  // inherited from an owner that is gone): its brain is switched back on and
  // it gets the state that came with it. Same body: nothing pops.
  private func Take(event: TandemRegionEvent) -> Void {
    let npc = event.npc;
    let proxy = this.FindProxy(npc);
    let body = IsDefined(proxy) ? this.ProxyBody(proxy.id) as ScriptedPuppet : null;
    if !IsDefined(proxy) || !IsDefined(body) || TandemNpcRules.AdoptRefused(proxy.dead, body.IsDead(), TandemElsewhere.AwayFromBody(this.m_game)) {
      // Nothing here to wake up: it goes for everyone rather than stay with
      // an owner that does not run it.
      if IsDefined(proxy) {
        this.Remove(npc);
      }
      TandemRegions.Adopt(npc, false);
      this.m_stands.Refused(npc);
      TandemNative.Log(s"regions: handover in: npc \(npc) from player \(event.player) refused, no live proxy here");
      return;
    }
    this.LendBackTaken(npc);
    TandemNative.UnregisterPuppet(TandemNative.NpcPuppetId(npc));
    // A rider of a shared vehicle handed to us with it (traffic.md, "Who
    // owns an area") stays in its seat: it drives our car now. Any other
    // seat is the giver's vehicle's: out of it.
    let traffic = TandemTraffic.Of(this.m_game);
    let rides = IsDefined(traffic) && TandemNpcRules.KeepsSeat(EntityID.IsDefined(proxy.seatedIn), TandemStreet.IsStreetSeat(proxy.seatOwner), traffic.Mine(TandemStreet.CarOfSeat(proxy.seatOwner)));
    if !rides {
      this.Unseat(proxy);
    }
    this.ShowSeatless(proxy, body);
    this.m_anims.Drop(npc);
    let known = new TandemNpcKnown();
    if rides {
      known.seatVehicle = proxy.seatedIn;
      known.seat = proxy.seatedSlot;
      known.seatOwner = proxy.seatOwner;
    }
    known.id = proxy.id;
    known.npc = npc;
    known.health = -1.0;
    known.poise = -1.0;
    known.seen = true;
    known.down = proxy.down;
    known.managed = !proxy.native;
    // (One that lies knocked out is never spawned again in place for a
    // brain that stays off: its new body would stand, npcs::WakeDue.)
    known.wokeAt = proxy.down ? 0.0 : this.m_now;
    known.record = proxy.record;
    known.appearance = proxy.appearance;
    // Its placed id, as an NPC we announced has (PlacedFree: no other of
    // ours is announced under it, two live NPCs under one id).
    known.placed = TandemRegions.PlacedOf(npc);
    known.post = proxy.post;
    // Its body's own record (DropReborn compares it each round).
    let taken = this.ProxyBody(proxy.id) as NPCPuppet;
    if IsDefined(taken) {
      known.record = taken.GetRecordID();
      known.at = taken.GetWorldPosition();
      known.atSet = true;
    }
    // The modifier its last owner's level put on the body is ours to move
    // now: never a second shift on top of it.
    this.m_levels.FromProxy(proxy, known);
    ArrayPush(this.m_known, known);
    let kept: array<ref<TandemNpcProxy>>;
    for other in this.m_proxies {
      if other.npc != npc {
        ArrayPush(kept, other);
      }
    }
    this.m_proxies = kept;
    this.NoteGone(npc, "taken over by us");
    TandemProxies.Wake(body);
    // Ours to count from now: the modifiers on the body stay until our own
    // count differs, and the share of health that came with it is kept.
    this.m_scaling.Handed(npc);
    this.Restore(body, event);
    let anger = TandemAnger.Of(this.m_game);
    if IsDefined(anger) && IsDefined(taken) {
      anger.HandedIn(this.m_now, taken, this.Watched(GetPlayer(this.m_game)), event);
    }
    this.JoinCrowd(npc, body, known, event);
    this.WatchTaken(known, body);
    TandemRegions.Adopt(npc, true);
    TandemNative.Log(s"regions: handover in: npc \(npc) from player \(event.player) health \(event.health) effects \(event.effects) target player \(event.target)\((event.flags & 16) != 0 ? " (inherited)" : "")");
  }

  // Another game's crowd NPC taken over (no community here posts it), not
  // fighting: it walks with our crowd as a quest's "Join Crowd" sends one,
  // instead of standing where it was handed over (regions.md §13).
  private func JoinCrowd(npc: Uint32, body: ref<ScriptedPuppet>, known: ref<TandemNpcKnown>, event: TandemRegionEvent) -> Void {
    let fighting = event.target != 0u || event.hostileTo != 0 || NPCPuppet.IsInCombat(body);
    if TandemNpcRules.JoinsCrowd(EntityID.IsDefined(known.placed), TandemLedger.QuestNpc(body), fighting, EntityID.IsDefined(known.seatVehicle), known.down) {
      AIComponent.SendCommand(body, new AIJoinCrowdCommand());
      TandemNative.LogDebug(s"regions: handover in: npc \(npc) joins our crowd");
    }
  }

  // A proxy faded out for our own copy lent to our V (a talk), taken over:
  // ours is held back again and the proxy shown with its collision before it
  // runs here (else two copies awake, and ours faded for good once our V
  // walked off: TakeBack found no proxy).
  private func LendBackTaken(npc: Uint32) -> Void {
    let lent = ArrayFindFirst(this.m_lentProxies, npc);
    if lent >= 0 {
      let own = this.m_lentIds[lent];
      this.TakeBack(own, GameInstance.FindEntityByID(this.m_game, own) as ScriptedPuppet);
    }
  }

  // One effect that came with an NPC taken over, from whom
  // npcs::RestoreFromWhom says; its giver's loud hack is no new one to notice
  // (TandemHacks.Victim, once in 2 s).
  private func RestoreOne(body: ref<ScriptedPuppet>, effect: TweakDBID, giver: ref<GameObject>) -> Void {
    let record = TweakDBInterface.GetStatusEffectRecord(effect);
    let from = TandemNpcRules.RestoreFromWhom(IsDefined(record) && record.GameplayTagsContains(n"DoT"), IsDefined(giver));
    if from == 1 {
      StatusEffectHelper.ApplyStatusEffect(body, effect);
    } else if from == 2 {
      let npc = body as NPCPuppet;
      if IsDefined(npc) {
        npc.m_tandemHackAlertAt = this.m_now;
      }
      StatusEffectHelper.ApplyStatusEffect(body, effect, giver.GetEntityID());
    }
  }

  // What came with an NPC taken over, put on its body here: health, guard,
  // the status effects with the time they had left, whom it is hostile to
  // and whom it fights (as tandem's test ganger is set on a puppet,
  // System.reds). What its behaviour tree was doing is not carried: it
  // decides again from its target.
  private func Restore(body: ref<ScriptedPuppet>, event: TandemRegionEvent) -> Void {
    let id = body.GetEntityID();
    let pools = GameInstance.GetStatPoolsSystem(this.m_game);
    if event.health >= 0.0 {
      pools.RequestSettingStatPoolValue(Cast<StatsObjectID>(id), gamedataStatPoolType.Health, MaxF(event.health * 100.0, 0.1), null, true);
    }
    if event.poise >= 0.0 {
      pools.RequestSettingStatPoolValue(Cast<StatsObjectID>(id), gamedataStatPoolType.Poise, event.poise * 100.0, null, true);
    }
    let effects = GameInstance.GetStatusEffectSystem(this.m_game);
    for effect in TandemRegions.EffectsOf(event.npc) {
      // One our game lacks (a mod's) comes as none: skipped.
      if TandemNpcRules.RestoreEffect(TDBID.IsValid(effect.record), StatusEffectSystem.ObjectHasStatusEffect(body, effect.record)) {
        this.RestoreOne(body, effect.record, TandemNpcs.PuppetOf(this.m_game, event.player));
      }
      if TandemNpcRules.RestoreTime(TDBID.IsValid(effect.record), effect.remaining) {
        effects.SetStatusEffectRemainingDuration(id, effect.record, effect.remaining);
      }
    }
    let player = GetPlayer(this.m_game);
    let watched = this.Watched(player);
    let p = 1u;
    for v in watched {
      if IsDefined(v) && TandemNpcRules.HostileTo(event.hostileTo, p) {
        GameObject.ChangeAttitudeToHostile(body, v);
      }
      if IsDefined(v) && p == event.target {
        GameObject.ChangeAttitudeToHostile(body, v);
        TargetTrackingExtension.InjectThreat(body, v);
      }
      p += 1u;
    }
  }

  // A proxy we took over whose brain did not come back (its AI component
  // stays off): spawned again in place from its record, the old body deleted
  // in the same frame. One frame of swap instead of a frozen NPC.
  private func Respawn(known: ref<TandemNpcKnown>, old: ref<ScriptedPuppet>) -> Void {
    if !known.managed || !TDBID.IsValid(known.record) {
      TandemNative.Log(s"regions: npc \(known.npc) did not wake up (its own body: left as it is)");
      TandemDegraded.Fallback("proxy respawned", s"npc \(known.npc) did not wake up (its own body: left as it is)");
      return;
    }
    let entities = GameInstance.GetDynamicEntitySystem();
    let pools = GameInstance.GetStatPoolsSystem(this.m_game);
    let health = pools.GetStatPoolValue(Cast<StatsObjectID>(known.id), gamedataStatPoolType.Health, true);
    let spec = new DynamicEntitySpec();
    spec.recordID = known.record;
    spec.appearanceName = known.appearance;
    spec.position = old.GetWorldPosition();
    spec.orientation = old.GetWorldOrientation();
    spec.alwaysSpawned = true;
    spec.persistState = false;
    spec.persistSpawn = false;
    spec.spawnInView = true;
    spec.active = true;
    ArrayPush(spec.tags, n"Tandem.Adopted");
    // (a workspot component too: handed over in place, it is a proxy)
    this.m_anims.WatchRecord(known.record);
    let variant = TandemNative.LookVariant(known.id);
    TandemEntities.Delete(known.id);
    known.id = TandemEntities.Create(spec);
    TandemNative.WantVariant(known.id, variant);
    known.pendingUntil = this.m_now + 3.0;
    // Scaled again at once: our modifiers went with the old body.
    known.scaledAt = 0.0;
    known.health = health / 100.0;
    // A new body: our level modifier and our senses' reach went with the old
    // one (as a proxy's Rebody): worked out again at the next round.
    known.levelGen = -1;
    known.levelSeen = false;
    known.levelMod = null;
    known.levelShift = 0.0;
    known.sightTick = 0.0;
    TandemNative.Log(s"regions: npc \(known.npc) did not wake up: spawned again in place");
    TandemDegraded.Fallback("proxy respawned", s"npc \(known.npc) did not wake up: spawned again in place");
  }

  // An NPC we ran is no longer ours without our giving it (our world was
  // rebuilt, or the session let go of it). Someone runs it now: its body, if
  // it is still here, becomes their proxy. Nobody does: it is ours alone
  // again, and is announced afresh if it is still around.
  private func Lost(npc: Uint32, owner: Uint32) -> Void {
    this.DropTake(npc);
    let known = this.FindNpc(npc);
    if !IsDefined(known) {
      return;
    }
    let body = GameInstance.FindEntityByID(this.m_game, known.id) as ScriptedPuppet;
    this.ForgetKnown(npc);
    this.m_anims.Forget(npc);
    if owner != 0u {
      this.m_scaling.Handed(npc);
    } else {
      this.m_scaling.Release(npc);
    }
    if owner != 0u && IsDefined(body) && !body.IsDead() {
      TandemProxies.Pacify(body);
      let proxy = new TandemNpcProxy();
      proxy.npc = npc;
      proxy.id = known.id;
      proxy.native = !known.managed;
      proxy.post = known.post;
      proxy.health = -1.0;
      proxy.poise = -1.0;
      proxy.record = body.GetRecordID();
      proxy.appearance = body.GetCurrentAppearanceName();
      proxy.seenAt = this.m_now - 2.0;
      // Still seated (a driver handed over with its vehicle): it stays in
      // its seat, which is the proxy's seat now.
      if EntityID.IsDefined(known.seatVehicle) && VehicleComponent.IsMountedToProvidedVehicle(this.m_game, known.id, GameInstance.FindEntityByID(this.m_game, known.seatVehicle) as VehicleObject) {
        proxy.seatedIn = known.seatVehicle;
        proxy.seatedSlot = known.seat;
        proxy.seatOwner = known.seatOwner;
        // Its seat places it: the controller it gets keeps still.
        TandemNative.HoldPuppet(TandemNative.NpcPuppetId(npc), true);
        proxy.seatSlot = known.seat;
      }
      this.m_levels.ToProxy(known, proxy);
      ArrayPush(this.m_proxies, proxy);
    } else {
      // Ours alone again (announced afresh if still around), or a corpse:
      // our modifier off it first.
      this.m_levels.Release(known, known.id);
      this.LetTakenGo(known, body);
      if !IsDefined(body) {
        this.Owe(npc, known, owner);
      }
    }
    TandemNative.Log(s"regions: npc \(npc) is no longer ours (now player \(owner)'s)");
  }

  // Gone with its seat's vehicle: expected, its proxy comes with that
  // vehicle's body (crossings 2026-12-24: a driver handed over with a
  // street car the traffic had just taken was respawned beside it, a
  // fallback, 3 s later). A street car's seat only: a seat in our V's car
  // is in no copy here (CarOf(m_you)).
  private func NoteCarried(npc: Uint32, known: ref<TandemNpcKnown>, body: ref<ScriptedPuppet>, owner: Uint32) -> Void {
    if owner == 0u || IsDefined(body) || !EntityID.IsDefined(known.seatVehicle) || !TandemStreet.IsStreetSeat(known.seatOwner) {
      return;
    }
    let old = ArrayFindFirst(this.m_carriedIds, npc);
    if old >= 0 {
      this.ForgetCarried(old);
    }
    ArrayPush(this.m_carriedIds, npc);
    ArrayPush(this.m_carriedOwners, known.seatOwner);
    ArrayPush(this.m_carriedSlots, known.seat);
    ArrayPush(this.m_carriedAt, this.m_now);
    TandemNative.Log(s"regions: npc \(npc) went with its seat's vehicle: its proxy comes with that vehicle's body");
  }

  // Nobody runs it now: a living body we spawned (a proxy taken over) is no
  // NPC of our own world. Announced afresh, it was nobody's to delete (not
  // managed then) and stood on after the session: it goes with the
  // session's word, out of its seat first.
  private func LetTakenGo(known: ref<TandemNpcKnown>, body: ref<ScriptedPuppet>) -> Void {
    if known.managed && IsDefined(body) && !body.IsDead() {
      this.DeleteTaken(known);
    }
  }

  public func LedgerReport() -> String {
    return this.m_ledger.Report();
  }

  public func AnimsReport() -> String {
    return this.m_anims.Report();
  }

  // (test) Host: an NPC in a workspot near V to share (NpcAnims.Seek).
  public func SeekWorkspot(range: Float) -> Bool {
    return this.m_anims.Seek(range);
  }
}
