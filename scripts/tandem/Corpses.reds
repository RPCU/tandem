// Bodies at rest (docs/architecture/regions.md, "Corpses"; proto::CorpsePose).
//
// A death is its owner's word, and every game ragdolls its own copy: the
// same body came to rest another way on each screen, metres apart after a
// blast, a fall or a car. The owner's body is the truth: once it has
// settled (3 s after it fell and still for 1 s, or 11 s after), its owner
// reads its ragdoll's bodies, as the game's cut multiplayer replicated a
// ragdoll (research engine/presence.md §13.162), and sends them with the
// body's place; a body that slides on more than 10 cm within 20 s of its
// fall is sent again (3 times at most). Every game that shows it sets its
// copy's ragdoll's bodies there, at rest and asleep in the physics (a blast, a
// car or a V wakes them, as any): the copy lies as the owner's. Once it lies
// there it is moved again only where our V does not see it, unless it is far
// off its place (presence::MayMoveBody).
// A body that cannot be read or laid keeps its own fall's, registered
// (`corpse pose`).
// Its blood pool is the game's own (ScriptedPuppet.OnBloodPuddleEvent, the
// death task's, 3 s after a death, under the Chest slot): a copy's waits
// for its lay, so it spreads under the body where the owner's lies, not
// where the copy's own fall left it (parity.md row 6).

public class TandemCorpseWatch {
  public let npc: Uint32;
  public let id: EntityID;
  public let since: Float;
  public let stillSince: Float;
  public let last: Vector4;
  // Sent (how many times), and when its drift was last measured.
  public let sends: Int32;
  public let checkedAt: Float;
  // Its body had no physics body yet (a death animation): made to ragdoll
  // then, and read again each second, 10 s at most.
  public let forcedAt: Float;
  // Held since (carried on a shoulder, grappled, seated): watched anew once
  // let go, where it then lies.
  public let carried: Bool;
}

public class TandemCorpseShown {
  public let npc: Uint32;
  public let toldAt: Float;
  // The copy laid (0: none yet), when, and how many times.
  public let id: EntityID;
  public let laidAt: Float;
  public let lays: Int32;
  public let measured: Bool;
  // Its first try and the last: a copy's ragdoll gets its physics body
  // some time after its death (none 3 s after it, instance c 2026-11-28),
  // so a lay that fails is tried again each second, 10 s at most.
  public let firstTry: Float;
  public let triedAt: Float;
  // Why its last lay failed ("" none yet): a copy given up on unlaid (gone,
  // the session over, more bodies told than kept) says it (GiveUp).
  public let lastWhy: String;
  // Its fall was a death animation, no ragdoll: the game's own ragdoll
  // asked for once (CreateForceRagdollEvent), then laid.
  public let forced: Bool;
  // Laid once already: told again, it is moved as MayMove lets.
  public let lain: Bool;
  // Its laid ragdoll read back (each tick from 0.2 s after a lay): the
  // last distance read (-1: none) and when; a ragdoll the engine ended
  // (gone or no longer one) is read no more.
  public let lastApart: Float;
  public let lastReadAt: Float;
  public let ended: Bool;
  // Watched on once measured (KeepLaid): last read, laid again so often.
  public let keepUntil: Float;
  public let keptAt: Float;
  public let keeps: Int32;
}

// A body that lies here as nobody else's: ours, which we cannot read (the
// engine ends a far body's ragdoll), or a copy whose ragdoll would not take its
// owner's word, or one its owner asks us about. Seen to when our V comes near
// (presence::SettleBody).
public class TandemCorpseApart {
  public let npc: Uint32;
  public let id: EntityID;
  public let ours: Bool;
  // How it is to lie is known (LayCorpse); else it is read here and told, once.
  public let told: Bool;
  public let answered: Bool;
  // Tried near it, and from farther (not counted).
  public let tries: Int32;
  public let far: Int32;
  public let triedAt: Float;
  public let lays: Int32;
  public let forced: Bool;
  // Read for its owner's ask, each second.
  public let lookedAt: Float;
  public let goneAt: Float;
  public let why: String;
}

// When this body fell (engine time), and that its ragdoll is being started
// anew (TandemCorpses.Restart), until it has.
@addField(NPCPuppet)
public let tandemFellAt: Float;

@addField(NPCPuppet)
public let tandemRagdollAgain: Bool;

// A copy that died here by its owner's word: its blood pool waits for its
// lay (or for no word of its rest coming).
public class TandemCorpseBleed {
  public let npc: Uint32;
  public let diedAt: Float;
}

public class TandemCorpses {
  private let m_game: GameInstance;
  private let m_watched: array<ref<TandemCorpseWatch>>;
  private let m_shown: array<ref<TandemCorpseShown>>;
  private let m_bleeding: array<ref<TandemCorpseBleed>>;
  private let m_apart: array<ref<TandemCorpseApart>>;
  private let m_pools: Int32;
  private let m_sent: Int32;
  private let m_laid: Int32;
  private let m_worst: Float;

  // What keeps its ragdoll off, for a fallback's line: its component on or
  // off, whether the game would turn it on (CanEnableRagdollComponent: god
  // mode, an effect tagged DisableRagdoll, a boss), those effects, its record.
  public static func RagdollState(body: ref<ScriptedPuppet>) -> String {
    let npc = body as NPCPuppet;
    if !IsDefined(npc) {
      return "not an NPC";
    }
    let tagged = "";
    let applied = StatusEffectHelper.GetAppliedEffects(npc);
    for effect in applied {
      let record = effect.GetRecord();
      if IsDefined(record) && record.GameplayTagsContains(n"DisableRagdoll") {
        tagged += (StrLen(tagged) > 0 ? " " : "") + TandemNames.Of(record.GetID());
      }
    }
    // How far from our V (a ragdoll's physics may be made only near it:
    // corpse-rest's copies never had one, b29 and b30).
    let player = GetPlayer(npc.GetGame());
    let away = IsDefined(player) ? Vector4.Distance(npc.GetWorldPosition(), player.GetWorldPosition()) : -1.0;
    let spot = GameInstance.GetWorkspotSystem(npc.GetGame()).IsActorInWorkspot(npc) ? ", in a workspot" : "";
    return s"ragdoll component \(npc.TandemRagdollOn() ? "on" : "off"), the game's to turn on \(npc.CanEnableRagdollComponent()), DisableRagdoll effects: \(StrLen(tagged) > 0 ? tagged : "none"), record \(TandemNames.Of(npc.GetRecordID())), \(FloatToStringPrec(away, 1)) m from our V, ragdolling \(npc.IsRagdolling())\(spot), \(TandemOutcomes.CutText(body))";
  }

  // A ragdoll asked for, the engine's way (research engine/presence.md
  // §13.203): a ragdoll starts from the body's animated pose, which the
  // animation system makes only for a body it counts as seen, so a body off
  // screen or far kept its request pending, never a physics body (corpse-rest,
  // soak, boss-chimera 2026-12-01/02). Animated though unseen (the animation
  // system's forced visibility, as vanilla's distraction devices), out of a
  // workspot first (as vanilla before a grapple), then made to ragdoll.
  // `why`: what its ragdoll's read said (TandemPresence.SendCorpse, LayCorpse).
  public static func Ragdoll(body: ref<ScriptedPuppet>, why: String) -> Void {
    if TandemCorpses.Freed(body, why) {
      TandemCorpses.Restart(body as NPCPuppet);
    }
    let workspots = GameInstance.GetWorkspotSystem(body.GetGame());
    if workspots.IsActorInWorkspot(body) {
      workspots.StopNpcInWorkspot(body);
    }
    TandemCorpses.Animated(body.GetGame(), body.GetEntityID(), true);
    body.QueueEvent(CreateForceRagdollEvent(n"tandem_corpse"));
  }

  // Its ragdoll's physics gone while its component still says it ragdolls: the
  // engine frees the physics of a body our V left far behind, and drops every
  // request for a new one while that is said (research engine/presence.md
  // §13.564: ten asks in vain, pair-corpse-far 2026-12-27). Not one held by
  // somebody or burning, nor in the first second after its death.
  public static func Freed(body: ref<ScriptedPuppet>, why: String) -> Bool {
    let npc = body as NPCPuppet;
    if !IsDefined(npc) || !npc.IsRagdolling() || NotEquals(why, "its physics body is no ragdoll") {
      return false;
    }
    let now = EngineTime.ToFloat(GameInstance.GetEngineTime(npc.GetGame()));
    return now - npc.tandemFellAt >= 1.0 && !TandemCorpses.Mounted(body) && !StatusEffectSystem.ObjectHasStatusEffectOfType(npc, gamedataStatusEffectType.Burning);
  }

  // Its component off and on: the engine ends the ragdoll it still counts
  // (what is left of it: its poses kept for the next, its instigator), and
  // takes the next request. Its cuts, cloth, hit shapes and loot are other
  // components'. Its end and its start are no news to its copies, and give it
  // no standing body's collision (OnRagdollDisabledEvent, HitReactions.reds).
  private static func Restart(npc: ref<NPCPuppet>) -> Void {
    npc.tandemRagdollAgain = true;
    npc.SetDisableRagdoll(true);
    npc.SetDisableRagdoll(false, true, true);
    TandemNative.LogDebug(s"corpse: \(TandemNames.Of(npc.GetRecordID())): its ragdoll's physics was let go far off: its ragdoll started anew");
  }

  // The forced visibility on or off (off once its ragdoll was read or laid,
  // or given up): by the entity's id, so a body gone is let go too.
  public static func Animated(game: GameInstance, id: EntityID, on: Bool) -> Void {
    let request = new ToggleVisibilityInAnimSystemRequest();
    request.entityID = id;
    request.isVisible = on;
    request.sourceName = n"tandem_corpse";
    request.transitionTime = 0.0;
    GameInstance.GetScriptableSystemsContainer(game).Get(n"AnimationSystemForcedVisibilityManager").QueueRequest(request);
  }

  public static func Of(game: GameInstance) -> ref<TandemCorpses> {
    let presence = TandemPresenceSync.Of(game);
    return IsDefined(presence) ? presence.Corpses() : null;
  }

  // Bodies told and remembered at most (the oldest forgotten first): a copy
  // streamed in again is laid again.
  public static func MaxShown() -> Int32 {
    return 64;
  }

  public func Start(game: GameInstance) -> Void {
    this.m_game = game;
  }

  // The end of the session: every body forgotten (the copies go with it).
  public func End() -> Void {
    for shown in this.m_shown {
      this.GiveUp(shown, "the session ended");
      TandemPresence.ForgetCorpse(shown.npc);
      this.LetGo(shown);
    }
    for watch in this.m_watched {
      this.Release(watch);
    }
    ArrayClear(this.m_shown);
    ArrayClear(this.m_watched);
    ArrayClear(this.m_bleeding);
    for apart in this.m_apart {
      this.LetApartGo(apart);
    }
    ArrayClear(this.m_apart);
  }

  // Its forced visibility let go (Ragdoll), if it was asked.
  private func Release(watch: ref<TandemCorpseWatch>) -> Void {
    if watch.forcedAt != 0.0 {
      TandemCorpses.Animated(this.m_game, watch.id, false);
    }
  }

  private func LetGo(shown: ref<TandemCorpseShown>) -> Void {
    if shown.forced {
      TandemCorpses.Animated(this.m_game, shown.id, false);
    }
  }

  // Test reset: the bodies the last scenario left are watched no more (their
  // physics gone once V is put back, each read a `corpse pose` fallback in
  // the next scenario: outcomes-knockout 2026-11-30).
  public func ClearTest() -> Void {
    for watch in this.m_watched {
      TandemPresence.ForgetCorpse(watch.npc);
      this.Release(watch);
    }
    for shown in this.m_shown {
      TandemPresence.ForgetCorpse(shown.npc);
      this.LetGo(shown);
    }
    ArrayClear(this.m_shown);
    ArrayClear(this.m_watched);
    ArrayClear(this.m_bleeding);
    for apart in this.m_apart {
      this.LetApartGo(apart);
    }
    ArrayClear(this.m_apart);
  }

  // ---- the owner: one of our shared NPCs died or was knocked out ----

  public static func Watch(game: GameInstance, npc: Uint32, id: EntityID) -> Void {
    let corpses = TandemCorpses.Of(game);
    if IsDefined(corpses) {
      corpses.Add(npc, id);
    }
  }

  public func Add(npc: Uint32, id: EntityID) -> Void {
    let now = this.Now();
    let kept: array<ref<TandemCorpseWatch>>;
    for watch in this.m_watched {
      if watch.npc != npc {
        ArrayPush(kept, watch);
      } else {
        this.Release(watch);
      }
    }
    this.m_watched = kept;
    TandemCorpses.NoteFell(GameInstance.FindEntityByID(this.m_game, id) as NPCPuppet, now);
    let watch = new TandemCorpseWatch();
    watch.npc = npc;
    watch.id = id;
    watch.since = now;
    watch.stillSince = now;
    watch.last = Vector4(0.0, 0.0, 0.0, 0.0);
    ArrayPush(this.m_watched, watch);
  }

  private static func NoteFell(npc: ref<NPCPuppet>, now: Float) -> Void {
    if IsDefined(npc) {
      npc.tandemFellAt = now;
    }
  }

  public func Tick(system: ref<TandemSystem>) -> Void {
    let now = this.Now();
    this.TickOwner(now);
    this.TickShown(now, system);
    this.TickBleeding(now, system);
    this.TickApart(now, system);
  }

  private func TickOwner(now: Float) -> Void {
    if ArraySize(this.m_watched) == 0 {
      return;
    }
    let kept: array<ref<TandemCorpseWatch>>;
    for watch in this.m_watched {
      let body = GameInstance.FindEntityByID(this.m_game, watch.id) as ScriptedPuppet;
      // (Dead in a vehicle's seat is the seat's pose, which its copies take
      // too: no carry.)
      let seated = IsDefined(body) && VehicleComponent.IsMountedToVehicle(this.m_game, body);
      let held = IsDefined(body) && !seated && TandemCorpses.Mounted(body);
      if watch.carried && IsDefined(body) && !held {
        // Let go: read where it now lies, as a body just fallen.
        watch.carried = false;
        this.Release(watch);
        watch.since = now;
        watch.stillSince = now;
        watch.last = Vector4(0.0, 0.0, 0.0, 0.0);
        watch.sends = 0;
        watch.forcedAt = 0.0;
        TandemNative.LogDebug(s"corpse: npc \(watch.npc) let go: read again where it lies");
      }
      if held && now - watch.since < 120.0 {
        // Carried (a stealth stash), grappled, seated: its ragdoll is off
        // while it is mounted; read once it is let go, two minutes at most.
        watch.carried = true;
        ArrayPush(kept, watch);
      } else if !IsDefined(body) || now - watch.since > 20.0 {
        // Gone, or long at rest: no more watched. One never sent is a
        // lesser path: the other games' copies lie as their own falls left
        // them.
        if IsDefined(body) && watch.sends == 0 && !seated {
          TandemDegraded.Fallback("corpse pose", s"npc \(watch.npc): its body was never read (held \(RoundF(now - watch.since)) s); the other games' copies lie as their own falls left them");
        } else if IsDefined(body) && watch.sends == 0 {
          // Dead in its seat all along: its ragdoll stays off there
          // (VehicleDeathTask), and every copy, seated in its copy of the
          // car, plays the seat's death too (HitReactions.reds,
          // presence::SeatDeathType): nothing to send.
          TandemNative.Log(s"corpse: npc \(watch.npc) dead in a vehicle seat: it lies in the seat's death pose, as its copies in theirs: nothing to send");
        } else if !IsDefined(body) && watch.sends == 0 {
          // Not there any more (streamed out, removed): no body to lie
          // anywhere, its copies go with it (TickShown).
          TandemNative.LogDebug(s"corpse: npc \(watch.npc) went \(FloatToStringPrec(now - watch.since, 1)) s after its death, before it was read: nothing to send");
        }
        TandemPresence.ForgetCorpse(watch.npc);
        this.Release(watch);
      } else if watch.sends == 0 && watch.forcedAt > 0.0 {
        // Made to ragdoll: read again each second.
        if now - watch.checkedAt < 1.0 {
          ArrayPush(kept, watch);
        } else {
          watch.checkedAt = now;
          if this.Send(watch, body, now) {
            ArrayPush(kept, watch);
          }
        }
      } else if watch.sends == 0 {
        let at = body.GetWorldPosition();
        if Vector4.Distance(at, watch.last) > 0.02 {
          watch.last = at;
          watch.stillSince = now;
        }
        // 3 s at least: the entity may stand still while its ragdoll falls.
        if (now - watch.since >= 3.0 && now - watch.stillSince >= 1.0) || now - watch.since >= 11.0 {
          if this.Send(watch, body, now) {
            ArrayPush(kept, watch);
          }
        } else {
          ArrayPush(kept, watch);
        }
      } else if now - watch.checkedAt >= 1.0 {
        watch.checkedAt = now;
        let drift = TandemPresence.CorpseDrift(watch.npc, body);
        if drift > 0.1 && watch.sends < 4 {
          TandemNative.LogDebug(s"corpse: npc \(watch.npc) slid \(FloatToStringPrec(drift, 2)) m after it was sent: sent again");
          this.Send(watch, body, now);
        }
        ArrayPush(kept, watch);
      } else {
        ArrayPush(kept, watch);
      }
    }
    this.m_watched = kept;
  }

  // Mounted to something (a V's shoulder or arms, a seat).
  public static func Mounted(body: ref<ScriptedPuppet>) -> Bool {
    let mount = GameInstance.GetMountingFacility(body.GetGame()).GetMountingInfoSingleWithObjects(body);
    return EntityID.IsDefined(mount.childId);
  }

  // Its body not read (why): made to ragdoll and read again, dropped after
  // a send, or the fallback (true: still watched).
  // script logic: each decision reads the body in the engine at that step
  // (mounted, its ragdoll component, a vehicle seat) and acts on it.
  private func Unreadable(watch: ref<TandemCorpseWatch>, body: ref<ScriptedPuppet>, why: String, now: Float) -> Bool {
    // Held by something (carried on a shoulder, grappled, a seat): its
    // ragdoll is off while it is mounted (MountingStartDisableComponents),
    // and one forced then never came after the throw (takedowns-host
    // 2026-11-29: carried, ragdolled, thrown, unread 10 s later). Read once
    // it is let go, made to ragdoll then; a minute at most.
    let mount = GameInstance.GetMountingFacility(body.GetGame()).GetMountingInfoSingleWithObjects(body);
    if watch.sends == 0 && EntityID.IsDefined(mount.childId) && now - watch.since < 60.0 {
      if watch.forcedAt != 0.0 {
        TandemNative.LogDebug(s"corpse: npc \(watch.npc) is held (mounted): read once it is let go");
      }
      this.Release(watch);
      watch.forcedAt = 0.0;
      return true;
    }
    if watch.sends == 0 && watch.forcedAt == 0.0 {
      // A death animation's body, no ragdoll yet (a gorilla arm's kill,
      // arms-host 2026-11-29): it falls into its ragdoll, as a copy does,
      // and is read again each second.
      watch.forcedAt = now;
      watch.checkedAt = now;
      // A kill that skips the ragdoll (Kill's disableNPCRagdoll: a
      // quickhack's or a finisher's death animation, hacks-ultimate
      // 2026-11-29) turned its component off: on again first, as a throw
      // does (Takedowns.reds Throw), or the event does nothing.
      let npc = body as NPCPuppet;
      if IsDefined(npc) {
        npc.SetDisableRagdoll(false, true, true);
      }
      TandemCorpses.Ragdoll(body, why);
      TandemNative.LogDebug(s"corpse: npc \(watch.npc) has no ragdoll yet (\(why)): ragdolled");
      return true;
    }
    if watch.sends == 0 && now - watch.forcedAt < 10.0 {
      // Asked again each second (a request the game dropped).
      TandemCorpses.Ragdoll(body, why);
      return true;
    }
    this.Release(watch);
    // Sent already, and its body unreadable since (put to sleep, its
    // physics gone with it): the copies lie as it was sent, no lesser path
    // (hacks-ultimate: a fallback said on a drift's resend, 2026-11-29).
    if watch.sends > 0 {
      TandemNative.LogDebug(s"corpse: npc \(watch.npc) no longer readable after its send (\(why)): no more watched");
      TandemPresence.ForgetCorpse(watch.npc);
      return false;
    }
    // Never ragdolled though asked 10 s (the engine's request pending while
    // the animation system makes no pose for it, research presence.md
    // §13.203): it lies in its death animation's pose. Its copies played
    // that same death where it fell (its reaction, HitReactions.reds), and
    // lie as it does: no lesser path (soak-host 2026-12-22, a crowd NPC
    // shot dead). Else (no death told, a ragdoll since, a seat) the
    // copies lie as their own falls left them.
    // (Which bodies: police-host-cars 2026-11-29, a police android dead
    // with three of its car's crew, never ragdolled: in its seat?)
    let inSeat = VehicleComponent.IsMountedToVehicle(body.GetGame(), body);
    let last = TandemPresence.LastDyingReaction(watch.npc);
    let state = TandemCorpses.RagdollState(body);
    if TandemOutcomes.IsChild(body) {
      // Killed on our own game alone (Outcomes.reds IsChild): it has neither a
      // death animation nor a ragdoll, on any game.
      TandemNative.Log(s"corpse: npc \(watch.npc) is a child: the game has no death for it on any game, nothing to send");
    } else if Equals(body.GetNPCType(), gamedataNPCType.Cerberus) {
      // The game never kills it (immortal, no health; q305 ends with V's
      // escape: research combat.md §13.241): dead only by a test's `boss
      // kill`, with no ragdoll and no death told to its copies.
      TandemNative.Log(s"corpse: npc \(watch.npc) is Cerberus, which the game never kills (\(why)): its body is not told");
    } else if TandemPresence.UnreadLiesAsCopies(watch.npc, inSeat) {
      TandemNative.Log(s"corpse: npc \(watch.npc) lies in its death animation, never ragdolled (\(why); \(state)): its copies play the same death, nothing to send");
    } else {
      let seated = inSeat ? ", in a vehicle seat" : "";
      TandemNative.Log(s"corpse: npc \(watch.npc)'s body could not be read (\(why)\(seated); \(state); its last reaction told \(last)): asked of the others, seen to as our V comes near");
      TandemPresence.ForgetCorpse(watch.npc);
      TandemPresence.AskCorpse(watch.npc);
      this.SetApart(watch.npc, watch.id, true, false, why);
      return false;
    }
    TandemPresence.ForgetCorpse(watch.npc);
    return false;
  }

  private func Send(watch: ref<TandemCorpseWatch>, body: ref<ScriptedPuppet>, now: Float) -> Bool {
    let at = body.GetWorldPosition();
    let why = TandemPresence.SendCorpse(watch.npc, body, at, Deg2Rad(body.GetWorldYaw()));
    if NotEquals(why, "") {
      return this.Unreadable(watch, body, why, now);
    }
    watch.sends += 1;
    watch.checkedAt = now;
    if watch.sends == 1 {
      this.Release(watch);
    }
    if watch.sends > 1 {
      return true;
    }
    this.m_sent += 1;
    // How many of its ragdoll's bodies a cut took: a copy's fallback names
    // its own (RagdollState), the two lines side by side.
    let line = s"corpse: npc \(watch.npc) at rest after \(FloatToStringPrec(now - watch.since, 1)) s: its bodies sent (\(TandemOutcomes.CutText(body)))";
    if this.m_sent == 1 {
      TandemNative.Log(line + " (the first body)");
    } else {
      TandemNative.LogDebug(line);
    }
    return true;
  }

  // ---- every other game: the bodies told, laid on our copies ----

  private func TickShown(now: Float, system: ref<TandemSystem>) -> Void {
    let told = TandemPresence.TakeCorpses();
    for corpse in told {
      this.Told(corpse.npc, now);
    }
    if ArraySize(this.m_shown) == 0 {
      return;
    }
    let npcs = system.NpcsSync();
    if !IsDefined(npcs) {
      return;
    }
    for shown in this.m_shown {
      let id = npcs.ProxyEntity(shown.npc);
      let body = GameInstance.FindEntityByID(this.m_game, id) as ScriptedPuppet;
      if IsDefined(body) {
        this.Show(shown, body, id, now, npcs);
      } else {
        // Its copy gone (its proxy removed: the owner's body deleted or
        // disposed of) before it could be laid.
        this.GiveUp(shown, "its copy went");
      }
    }
  }

  // A copy never laid though tried again (a lay failed): the `corpse pose`
  // fallback, once; then nothing more is done with it. The first try alone
  // is no fallback: a body just come has no ragdoll yet, it is made to and
  // laid a second later (Show); one gone within that second had no turn (a
  // passer-by dead in a crossfire, its copy's game teleported away:
  // pair-armed-leave, 2026-12-24).
  private func GiveUp(shown: ref<TandemCorpseShown>, what: String) -> Void {
    if shown.lays != 0 || StrLen(shown.lastWhy) == 0 || shown.triedAt <= shown.firstTry {
      return;
    }
    TandemDegraded.Fallback("corpse pose", s"npc \(shown.npc): its copy was not laid as its owner's body (\(what) after \(FloatToStringPrec(shown.triedAt - shown.firstTry, 1)) s of tries; the last: \(shown.lastWhy)); it lay as its own fall left it");
    this.LetGo(shown);
    shown.lays = 2;
    shown.measured = true;
  }

  private func Told(npc: Uint32, now: Float) -> Void {
    // One of those lying apart: laid as told once our V does not see it.
    for apart in this.m_apart {
      if apart.npc == npc && !apart.ours {
        apart.told = true;
        apart.tries = 0;
        apart.lays = 0;
        return;
      }
    }
    for shown in this.m_shown {
      if shown.npc == npc {
        // Told again (its owner's slid on): laid again; one never laid keeps
        // its first try, so its 10 s are not begun anew by each telling.
        this.LetGo(shown);
        if shown.lays > 0 {
          shown.firstTry = 0.0;
        }
        shown.lays = 0;
        shown.measured = false;
        shown.forced = false;
        shown.toldAt = now;
        shown.id = EntityID.FromHash(0ul);
        return;
      }
    }
    if ArraySize(this.m_shown) >= TandemCorpses.MaxShown() {
      this.GiveUp(this.m_shown[0], "more bodies told than kept");
      this.LetGo(this.m_shown[0]);
      TandemPresence.ForgetCorpse(this.m_shown[0].npc);
      ArrayErase(this.m_shown, 0);
    }
    let shown = new TandemCorpseShown();
    shown.npc = npc;
    shown.toldAt = now;
    shown.id = EntityID.FromHash(0ul);
    ArrayPush(this.m_shown, shown);
  }

  // A copy laid when it comes (or comes again), tried each second until its
  // ragdoll takes it (10 s at most), laid once more 1 s after (its own fall
  // may still have been moving it), then let sleep; 1 s after that, how far
  // it lies from its owner's is measured once. A copy made to ragdoll stays
  // animated until then: let go after its first lay, it was never laid
  // again nor measured (corpse-rest, instance c 2026-12-05; research
  // engine/presence.md §13.203). Its ragdoll is read back each tick: one the
  // engine ends before (a forced copy 93.5 m from V, within 1 s of its lay:
  // corpse-rest, instance a 2026-12-05) is measured by its last read.
  private func Show(shown: ref<TandemCorpseShown>, body: ref<ScriptedPuppet>, id: EntityID, now: Float, npcs: ref<TandemNpcs>) -> Void {
    if id != shown.id {
      this.LetGo(shown);
      // A new body (or the first): its tries begin; told again, the same
      // body keeps its first (Told).
      if EntityID.IsDefined(shown.id) || shown.firstTry <= 0.0 {
        shown.firstTry = now;
        shown.lastWhy = "";
      }
      shown.id = id;
      shown.lays = 0;
      shown.measured = false;
      shown.triedAt = -1.0;
      shown.forced = false;
      shown.lastApart = -1.0;
      shown.ended = false;
    }
    if shown.lays == 0 {
      if shown.triedAt >= 0.0 && now - shown.triedAt < 1.0 && now >= shown.triedAt {
        return;
      }
      // Told again, its owner's having slid on: not under our V's eyes.
      if shown.lain && !this.MayMove(shown.npc, body) {
        shown.firstTry = now;
        return;
      }
      shown.triedAt = now;
      // Cut on its own game with more bodies kept than its owner's: cut
      // again, laid on the next try.
      if this.Recuts(shown, body, npcs) {
        return;
      }
      let why = this.Lay(shown, body, now);
      if Equals(why, "") {
        return;
      }
      shown.lastWhy = why;
      if now - shown.firstTry >= 10.0 {
        // Not laid: as its own fall left it, until our V is near.
        TandemNative.Log(s"corpse: proxy \(shown.npc) could not be laid as its owner's body in 10 s (\(why); \(TandemCorpses.RagdollState(body))): seen to as our V comes near");
        this.SetApart(shown.npc, id, false, true, why);
        this.LetGo(shown);
        shown.lays = 2;
        shown.measured = true;
      } else {
        // The owner's body is a ragdoll; ours may still be a death
        // animation's: it falls into its ragdoll (asked again each second),
        // then is laid.
        if !shown.forced {
          TandemNative.LogDebug(s"corpse: proxy \(shown.npc) has no ragdoll yet (\(why); \(TandemOutcomes.CutText(body))): ragdolled");
        }
        shown.forced = true;
        TandemCorpses.Ragdoll(body, why);
      }
      return;
    }
    if shown.measured {
      this.KeepLaid(shown, body, now);
      return;
    }
    this.ReadBack(shown, body, now);
    if shown.lays == 1 && (shown.ended || now - shown.laidAt >= 1.0) {
      shown.lain = true;
      if !shown.ended && shown.lastApart >= 0.0 && shown.lastApart <= 0.1 {
        // It lies where it was laid, asleep: left alone.
        shown.lays = 2;
        return;
      }
      if !shown.ended && !this.MayMove(shown.npc, body) {
        // (KeepLaid sees to it once our V looks away.)
        shown.lays = 2;
        return;
      }
      let again = "its ragdoll ended";
      if !shown.ended {
        again = this.Lay(shown, body, now);
      }
      if NotEquals(again, "") {
        // Once, not retried: it lies as first laid, measured below.
        TandemNative.LogDebug(s"corpse: proxy \(shown.npc) not laid again (\(again); \(TandemCorpses.RagdollState(body))): it lies as first laid");
        shown.lays = 2;
      }
    } else if shown.lays >= 2 && (shown.ended || now - shown.laidAt >= 1.0) {
      shown.measured = true;
      this.LetGo(shown);
      this.Measured(shown, body);
      shown.keepUntil = now + 15.0;
      shown.keptAt = now;
      shown.keeps = 0;
    }
  }

  // Whether this body may be put where it was told to lie: not while our V
  // sees it, unless it is far off its place (presence::MayMoveBody).
  private func MayMove(npc: Uint32, body: ref<ScriptedPuppet>) -> Bool {
    let player = GetPlayer(this.m_game);
    let metres = IsDefined(player) ? Vector4.Distance(player.GetWorldPosition(), body.GetWorldPosition()) : -1.0;
    return TandemPresence.MayMoveBody(metres, TandemSummons.InView(this.m_game, body), TandemPresence.CorpseOff(npc, body, body.GetWorldPosition(), this.Limbs(npc)));
  }

  // A copy laid may be pushed on by another that falls on it (0.10 m off when
  // measured and 0.51 m off 14 s later, pair-corpse-pose 2026-12-25). Read each
  // second for 15 s more and laid again past 10 cm, the owner's own limit (3
  // times at most), where our V does not see it: until then it is watched on.
  // Not one never laid, or one a V carries.
  private func KeepLaid(shown: ref<TandemCorpseShown>, body: ref<ScriptedPuppet>, now: Float) -> Void {
    if shown.lastApart < 0.0 || shown.ended || now > shown.keepUntil || now - shown.keptAt < 1.0 {
      return;
    }
    shown.keptAt = now;
    if TandemCorpses.Mounted(body) {
      // Its place is its carrier's from here on.
      shown.keepUntil = 0.0;
      return;
    }
    this.ReadBack(shown, body, now);
    if shown.ended || shown.lastApart <= 0.1 || shown.keeps >= 3 {
      return;
    }
    if !this.MayMove(shown.npc, body) {
      shown.keepUntil = MaxF(shown.keepUntil, now + 5.0);
      return;
    }
    shown.keeps += 1;
    let slid = shown.lastApart;
    let why = this.Lay(shown, body, now);
    TandemNative.LogDebug(s"corpse: proxy \(shown.npc) slid \(FloatToStringPrec(slid, 2)) m from its owner's after its lay: \(Equals(why, "") ? "laid again" : why)");
  }

  // Its laid ragdoll read back, 0.2 s after its last lay at least (a read
  // the same tick is the lay itself); unreadable after a read: ended.
  private func ReadBack(shown: ref<TandemCorpseShown>, body: ref<ScriptedPuppet>, now: Float) -> Void {
    if shown.ended || now - shown.laidAt < 0.2 {
      return;
    }
    let apart = TandemPresence.CorpseApart(shown.npc, body, this.Limbs(shown.npc));
    if apart >= 0.0 {
      shown.lastApart = apart;
      shown.lastReadAt = now;
    } else {
      shown.ended = true;
    }
  }

  private func Measured(shown: ref<TandemCorpseShown>, body: ref<ScriptedPuppet>) -> Void {
    if shown.lastApart < 0.0 {
      TandemNative.Log(s"corpse: proxy \(shown.npc) laid, not measured: its ragdoll was never read back (\(TandemCorpses.RagdollState(body)))");
      return;
    }
    if shown.lastApart > this.m_worst {
      this.m_worst = shown.lastApart;
    }
    let when = shown.ended ? s" (read \(FloatToStringPrec(shown.lastReadAt - shown.laidAt, 1)) s after its last lay, its ragdoll ended since: \(TandemCorpses.RagdollState(body)))" : "";
    let line = s"corpse: proxy \(shown.npc) lies as its owner's: its bodies within \(FloatToStringPrec(shown.lastApart, 2)) m of the owner's\(when)";
    if this.m_laid == 1 {
      TandemNative.Log(line + " (the first body)");
    } else {
      TandemNative.LogDebug(line);
    }
  }

  // Its owner's cuts put on again (TandemOutcomes.Recut, npcs::RecutDue):
  // its ragdoll keeps more bodies than its owner told, after them.
  private func Recuts(shown: ref<TandemCorpseShown>, body: ref<ScriptedPuppet>, npcs: ref<TandemNpcs>) -> Bool {
    let proxy = npcs.ProxyOf(shown.npc);
    let outcomes = TandemOutcomes.Of(this.m_game);
    if !IsDefined(proxy) || !IsDefined(outcomes) {
      return false;
    }
    let told = TandemPresence.CorpseBodies(shown.npc);
    let ours = TandemPresence.RagdollBodies(body);
    if !TandemNpcRules.RecutDue(told, ours, proxy.woundsShown > 0, proxy.recut) {
      return false;
    }
    outcomes.Recut(proxy, body, told, ours);
    return true;
  }

  // The limbs its owner had cut off it, a bit each (TandemOutcomes.PartOf's
  // indices): 0 for none, or a copy gone.
  private func Limbs(npc: Uint32) -> Int32 {
    let system = GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"TandemSystem") as TandemSystem;
    let npcs = IsDefined(system) ? system.NpcsSync() : null;
    let proxy = IsDefined(npcs) ? npcs.ProxyOf(npc) : null;
    return IsDefined(proxy) ? TandemCorpses.LimbsOf(proxy.wounds) : 0;
  }

  // (A wound's packing: TandemOutcomes, the part its lowest three bits.)
  public static func LimbsOf(wounds: array<Int32>) -> Int32 {
    let limbs = 0;
    for packed in wounds {
      limbs = limbs | TandemStealth.BitOf(Cast<Uint32>(packed % 8) + 1u);
    }
    return limbs;
  }

  // "" when laid, else why not.
  private func Lay(shown: ref<TandemCorpseShown>, body: ref<ScriptedPuppet>, now: Float) -> String {
    let why = TandemPresence.LayCorpse(shown.npc, body, this.Limbs(shown.npc));
    if NotEquals(why, "") {
      return why;
    }
    if shown.lays == 0 {
      this.m_laid += 1;
      let line = s"corpse: proxy \(shown.npc) laid as its owner's body (its ragdoll's bodies set, at rest) after \(FloatToStringPrec(now - shown.firstTry, 1)) s (\(TandemOutcomes.CutText(body)))";
      if this.m_laid == 1 {
        TandemNative.Log(line + " (the first body)");
      } else {
        TandemNative.LogDebug(line);
      }
    }
    shown.lays += 1;
    shown.laidAt = now;
    return "";
  }

  // ---- a copy's blood pool, under its laid body ----

  // A copy about to die by its owner's word (Npcs.reds Die, before its
  // Kill): the death task's own pool is kept off it (a brain-off copy runs
  // no death task, research engine/presence.md "Hit reactions"; one that
  // does would spread it under its own fall), and it is queued here, when
  // the game would give it one at all: a human whose owner's NPC spreads one
  // (`pool`: NpcGone without kGoneNoPool; none after a takedown or where a
  // quest turned it off, as AIDeathReactionsTask.Activate asks), never the
  // copy's own setting (false after our own takedown of the copy, true after
  // another V's: regions.md, "Its blood pool").
  public static func Bleeds(game: GameInstance, npc: Uint32, body: ref<ScriptedPuppet>, pool: Bool) -> Void {
    let corpses = TandemCorpses.Of(game);
    // (One dead here already, by an effect of our own game before its
    // owner's word: queued all the same. A brain-off copy got no pool of
    // its own; the handler spreads one once, m_bloodPuddleSpawned.)
    if !IsDefined(corpses) || !IsDefined(body) {
      return;
    }
    TandemCorpses.NoteFell(body as NPCPuppet, corpses.Now());
    ScriptedPuppet.SetBloodPuddleSettings(body, false);
    if NotEquals(body.GetNPCType(), gamedataNPCType.Human) || !pool {
      return;
    }
    let bleed = new TandemCorpseBleed();
    bleed.npc = npc;
    bleed.diedAt = corpses.Now();
    ArrayPush(corpses.m_bleeding, bleed);
  }

  // How long a copy whose rest no word told waits for one before it bleeds
  // where it lies: its owner sends within 11 s of the fall (21 s for a body
  // made to ragdoll), and a lay is tried 10 s.
  public static func PoolWait() -> Float {
    return 12.0;
  }

  public static func PoolWaitLaid() -> Float {
    return 30.0;
  }

  // Each copy's pool once its lay is done (laid and measured, or given up),
  // or once no word of its rest came (a crowd body, an owner that could not
  // read its own): the game's own event, as the death task sends it, so the
  // copy's own handler spreads it under its Chest slot now.
  private func TickBleeding(now: Float, system: ref<TandemSystem>) -> Void {
    if ArraySize(this.m_bleeding) == 0 {
      return;
    }
    let npcs = system.NpcsSync();
    let kept: array<ref<TandemCorpseBleed>>;
    for bleed in this.m_bleeding {
      // (Its proxy's body as the proxy finds it: one not attached yet is
      // the DynamicEntitySystem's only, research engine/vehicles.md §13.417.)
      let body = IsDefined(npcs) ? npcs.ProxyBody(npcs.ProxyEntity(bleed.npc)) as ScriptedPuppet : null;
      let shown = this.ShownOf(bleed.npc);
      let waited = now - bleed.diedAt;
      if !IsDefined(body) || waited < 0.0 {
        // Gone (its pool with it), or a clock gone back.
        TandemNative.LogDebug(s"corpse: proxy \(bleed.npc) bleeds no more: \(IsDefined(body) ? "the clock went back" : "its body went")");
      } else if !body.IsAttached() {
        ArrayPush(kept, bleed);
      } else if (IsDefined(shown) && shown.measured) || (!IsDefined(shown) && waited >= TandemCorpses.PoolWait()) || waited >= TandemCorpses.PoolWaitLaid() {
        this.Pool(bleed, body, shown);
      } else {
        ArrayPush(kept, bleed);
      }
    }
    this.m_bleeding = kept;
  }

  private func ShownOf(npc: Uint32) -> ref<TandemCorpseShown> {
    for shown in this.m_shown {
      if shown.npc == npc {
        return shown;
      }
    }
    return null;
  }

  private func Pool(bleed: ref<TandemCorpseBleed>, body: ref<ScriptedPuppet>, shown: ref<TandemCorpseShown>) -> Void {
    // In a seat: none, as the death task's (SpawnBloodPuddle).
    if VehicleComponent.IsMountedToVehicle(this.m_game, body) {
      return;
    }
    let evt = new BloodPuddleEvent();
    evt.m_slotName = n"Chest";
    evt.cyberBlood = NPCManager.HasVisualTag(body, n"CyberTorso");
    body.QueueEvent(evt);
    this.m_pools += 1;
    let laid = IsDefined(shown) && shown.lays > 0;
    let at = body.GetWorldPosition();
    let line = s"corpse: proxy \(bleed.npc) bleeds \(laid ? "under its laid body" : "where it lies (no rest told)") at (\(FloatToStringPrec(at.X, 2)) \(FloatToStringPrec(at.Y, 2)) \(FloatToStringPrec(at.Z, 2))), \(FloatToStringPrec(this.Now() - bleed.diedAt, 1)) s after its death";
    if this.m_pools == 1 {
      TandemNative.Log(line + " (the first pool)");
    } else {
      TandemNative.LogDebug(line);
    }
  }

  // ---- the bodies that lie apart ----

  // Our V may not have this body after all (its owner refused the pick-up): our
  // copy back where it was told to lie, once it is let go.
  public static func PutBack(game: GameInstance, npc: Uint32) -> Void {
    let corpses = TandemCorpses.Of(game);
    if IsDefined(corpses) {
      corpses.Back(npc);
    }
  }

  private func Back(npc: Uint32) -> Void {
    if this.IsShown(npc) {
      this.SetApart(npc, EntityID.FromHash(0ul), false, true, "a pick-up its owner refused");
    }
  }

  private func SetApart(npc: Uint32, id: EntityID, ours: Bool, told: Bool, why: String) -> Void {
    for apart in this.m_apart {
      if apart.npc == npc {
        return;
      }
    }
    if ArraySize(this.m_apart) >= TandemCorpses.MaxShown() {
      this.LetApartGo(this.m_apart[0]);
      ArrayErase(this.m_apart, 0);
    }
    let apart = new TandemCorpseApart();
    apart.npc = npc;
    apart.id = id;
    apart.ours = ours;
    apart.told = told;
    apart.triedAt = -1.0;
    apart.lookedAt = -1.0;
    apart.goneAt = -1.0;
    apart.why = why;
    ArrayPush(this.m_apart, apart);
  }

  private func LetApartGo(apart: ref<TandemCorpseApart>) -> Void {
    if apart.forced {
      TandemCorpses.Animated(this.m_game, apart.id, false);
      apart.forced = false;
    }
  }

  private func TickApart(now: Float, system: ref<TandemSystem>) -> Void {
    let npcs = system.NpcsSync();
    if !IsDefined(npcs) {
      return;
    }
    for npc in TandemPresence.TakeCorpseAsks() {
      this.SetApart(npc, npcs.ProxyEntity(npc), false, false, "its owner cannot read its own");
    }
    let kept: array<ref<TandemCorpseApart>>;
    for apart in this.m_apart {
      if this.Settles(apart, now, npcs) {
        ArrayPush(kept, apart);
      } else {
        this.LetApartGo(apart);
        if !this.IsShown(apart.npc) {
          TandemPresence.ForgetCorpse(apart.npc);
        }
      }
    }
    this.m_apart = kept;
  }

  private func IsShown(npc: Uint32) -> Bool {
    for shown in this.m_shown {
      if shown.npc == npc {
        return true;
      }
    }
    return false;
  }

  // One look at a body lying apart (false: seen to, given up, or gone).
  // script logic: when to act is presence::SettleBody's; the rest does it
  private func Settles(apart: ref<TandemCorpseApart>, now: Float, npcs: ref<TandemNpcs>) -> Bool {
    if !apart.ours {
      apart.id = npcs.ProxyEntity(apart.npc);
    }
    let body = GameInstance.FindEntityByID(this.m_game, apart.id) as ScriptedPuppet;
    if !IsDefined(body) {
      // Streamed out a moment, or gone for good with its copies.
      if apart.goneAt < 0.0 {
        apart.goneAt = now;
      }
      return now - apart.goneAt < 30.0;
    }
    apart.goneAt = -1.0;
    if TandemCorpses.Mounted(body) {
      return true;
    }
    if apart.ours && !apart.told {
      apart.told = TandemPresence.TakeCorpseSeen(apart.npc);
      apart.tries = apart.told ? 0 : apart.tries;
    }
    // One asked of us is read at once, wherever our V is, each second.
    if !apart.ours && !apart.told {
      if apart.answered || now >= apart.lookedAt && now - apart.lookedAt < 1.0 {
        return true;
      }
      apart.lookedAt = now;
      if this.Answers(apart, body) {
        return true;
      }
    }
    let player = GetPlayer(this.m_game);
    let metres = IsDefined(player) ? Vector4.Distance(player.GetWorldPosition(), body.GetWorldPosition()) : -1.0;
    // steps: the seconds between two tries, a second or more
    let since = apart.triedAt >= 0.0 && now >= apart.triedAt ? now - apart.triedAt : -1.0;
    let off = apart.told ? TandemPresence.CorpseOff(apart.npc, body, body.GetWorldPosition(), this.Limbs(apart.npc)) : -1.0;
    if apart.lays > 0 && since >= 1.0 && off >= 0.0 && off <= 0.2 {
      // It lies where it was laid a second ago.
      return this.Settled(apart, metres);
    }
    let step = TandemPresence.SettleBody(metres, TandemSummons.InView(this.m_game, body), apart.tries, since, off);
    if step == 0 {
      return true;
    }
    if step == 2 {
      TandemDegraded.Fallback("corpse pose", s"npc \(apart.npc): \(apart.ours ? "our body" : "its copy") lies as its own fall left it, \(metres) m from our V (\(apart.why); \(TandemCorpses.RagdollState(body)))");
      return false;
    }
    apart.triedAt = now;
    if step == 3 {
      // From too far for anybody to tell how it lies: tried for as long as our
      // V is there, no lesser path when in vain.
      apart.far += 1;
      if apart.far % 10 == 0 {
        TandemNative.LogDebug(s"corpse: npc \(apart.npc): \(apart.ours ? "our body" : "its copy") not put right in \(apart.far) tries, \(metres) m from our V (\(apart.why); \(TandemCorpses.RagdollState(body))): tried on as our V comes nearer");
      }
    } else {
      apart.tries += 1;
    }
    return this.SettleNow(apart, body, metres);
  }

  // Told to its owner how our copy lies (true), if its ragdoll can be read.
  private func Answers(apart: ref<TandemCorpseApart>, body: ref<ScriptedPuppet>) -> Bool {
    let why = TandemPresence.AnswerCorpse(apart.npc, body, body.GetWorldPosition(), Deg2Rad(body.GetWorldYaw()));
    apart.answered = Equals(why, "");
    if apart.answered {
      TandemNative.Log(s"corpse: proxy \(apart.npc): its owner cannot read its own body: told how it lies here");
      this.LetApartGo(apart);
    } else {
      apart.why = why;
    }
    return apart.answered;
  }

  // Seen to (false: off the list).
  private func Settled(apart: ref<TandemCorpseApart>, metres: Float) -> Bool {
    TandemNative.Log(s"corpse: \(apart.ours ? "our npc" : "proxy") \(apart.npc), \(metres) m from our V, \(apart.told ? "laid as the others see it" : "read and told") after \(apart.tries + apart.far) tries");
    return false;
  }

  // Our V is near, and does not see it move: laid as told, once more a second
  // later when it did not stay (its own fall may still move it); or ours read
  // and told; or made to ragdoll for the next try.
  private func SettleNow(apart: ref<TandemCorpseApart>, body: ref<ScriptedPuppet>, metres: Float) -> Bool {
    let why = "";
    if apart.told {
      why = TandemPresence.LayCorpse(apart.npc, body, this.Limbs(apart.npc));
    } else if apart.ours {
      why = TandemPresence.SendCorpse(apart.npc, body, body.GetWorldPosition(), Deg2Rad(body.GetWorldYaw()));
    } else {
      why = apart.why;
    }
    if Equals(why, "") {
      apart.lays += 1;
      if apart.told && apart.lays < 2 {
        return true;
      }
      return this.Settled(apart, metres);
    }
    apart.why = why;
    apart.forced = true;
    TandemCorpses.Ragdoll(body, why);
    return true;
  }

  // The counts, then every copy here: how far its ragdoll's bodies lie now
  // from its owner's last word, read from the ragdoll itself.
  public func Report() -> Void {
    TandemNative.Log(s"corpse: sent \(this.m_sent) (our NPCs' bodies), laid \(this.m_laid) (copies; the worst \(FloatToStringPrec(this.m_worst, 2)) m from its owner's when measured), \(ArraySize(this.m_shown)) told, \(ArraySize(this.m_watched)) watched, \(this.m_pools) pools (\(ArraySize(this.m_bleeding)) waiting), \(ArraySize(this.m_apart)) lying apart");
    let system = TandemSystem.Of(this.m_game);
    let npcs = IsDefined(system) ? system.NpcsSync() : null;
    if !IsDefined(npcs) {
      return;
    }
    for shown in this.m_shown {
      let id = npcs.ProxyEntity(shown.npc);
      let body = GameInstance.FindEntityByID(this.m_game, id) as ScriptedPuppet;
      if IsDefined(body) && TandemCorpses.Mounted(body) {
        TandemNative.Log(s"corpse: proxy \(shown.npc) carried");
      }
      let apart = IsDefined(body) ? TandemPresence.CorpseApart(shown.npc, body, this.Limbs(shown.npc)) : -1.0;
      if apart >= 0.0 {
        TandemNative.Log(s"corpse: proxy \(shown.npc) now \(FloatToStringPrec(apart, 2)) m from its owner's body (laid \(shown.lays) times)");
      } else if IsDefined(body) && shown.lastApart >= 0.0 {
        // Its ragdoll ended: its last read stands.
        TandemNative.Log(s"corpse: proxy \(shown.npc) last read \(FloatToStringPrec(shown.lastApart, 2)) m from its owner's body, its ragdoll ended since (laid \(shown.lays) times)");
      } else if IsDefined(body) {
        TandemNative.Log(s"corpse: proxy \(shown.npc) not readable (laid \(shown.lays) times)");
      } else {
        TandemNative.Log(s"corpse: proxy \(shown.npc) has no copy here");
      }
    }
  }

  // (test) TandemCorpsesTest's blast, shove, where, pickup and drop.
  // script logic: (test) a test command, no rule of play
  public func TestTouch(what: String) -> Void {
    let player = GetPlayer(this.m_game);
    // "shove 19": that NPC's body, the same one on both games.
    let named = 0u;
    if StrContains(what, " ") {
      named = Cast<Uint32>(StringToInt(StrAfterFirst(what, " "), 0));
      what = StrBeforeFirst(what, " ");
    }
    if Equals(what, "drop") {
      let drop = new PSMPostponedParameterBool();
      drop.id = n"forceDropBody";
      drop.value = true;
      player.QueueEvent(drop);
      TandemNative.Log("corpse test: the body put down");
      return;
    }
    let first = Equals(what, "blast") || Equals(what, "shove") || Equals(what, "first");
    let npc = named;
    let body = named != 0u ? this.TestNamed(named) : this.TestBody(first, npc);
    if !IsDefined(body) {
      TandemNative.Log("corpse test: no body here");
      return;
    }
    if Equals(what, "blast") {
      let flags: array<SHitFlag>;
      let at = body.GetWorldPosition();
      // (Not on the ground nor against it: the blast struck the next body 2 m
      // off and not this one from 0.7 m and 0.2 m up, 2026-12-27.)
      at.X += 1.2;
      at.Z += 0.6;
      let attack = RPGManager.PrepareGameEffectAttack(this.m_game, player, player, t"Attacks.FragGrenade", at, flags);
      let started = IsDefined(attack) && attack.StartAttack();
      TandemNative.Log(s"corpse test: a blast beside proxy \(npc), started \(started)");
      return;
    }
    if Equals(what, "shove") {
      body.QueueEvent(CreateRagdollApplyImpulseEvent(body.GetWorldPosition(), Vector4(0.0, 6.0, 3.0, 0.0), 5.0));
      TandemNative.Log(s"corpse test: proxy \(npc) shoved");
      return;
    }
    if Equals(what, "where") || Equals(what, "first") {
      let lies = body.GetWorldPosition();
      let chest: WorldTransform; // assigned on every path: read only when GetSlotTransform filled it
      let slots = body.GetSlotComponent();
      if IsDefined(slots) && slots.GetSlotTransform(n"Chest", chest) {
        lies = WorldPosition.ToVector4(WorldTransform.GetWorldPosition(chest));
      }
      TandemNative.Log(s"corpse test: proxy \(npc) lies at \(FloatToStringPrec(lies.X, 2)) \(FloatToStringPrec(lies.Y, 2)) \(FloatToStringPrec(lies.Z, 2))");
      return;
    }
    let carry = new PSMAddOnDemandStateMachine();
    carry.owner = body;
    carry.stateMachineName = n"CarriedObject";
    player.QueueEvent(carry);
    TandemNative.Log(s"corpse test: proxy \(npc) taken on our V's shoulder");
  }

  private func TestNamed(npc: Uint32) -> ref<NPCPuppet> {
    let system = TandemSystem.Of(this.m_game);
    let npcs = IsDefined(system) ? system.NpcsSync() : null;
    if !IsDefined(npcs) {
      return null;
    }
    // (EntityOfNpc knows no dead copy.)
    let copy = npcs.ProxyEntity(npc);
    return GameInstance.FindEntityByID(this.m_game, EntityID.IsDefined(copy) ? copy : npcs.EntityOfNpc(npc)) as NPCPuppet;
  }

  // The first or last copy laid here, else of the test's own bodies.
  private func TestBody(first: Bool, out npc: Uint32) -> ref<NPCPuppet> {
    let system = TandemSystem.Of(this.m_game);
    let npcs = IsDefined(system) ? system.NpcsSync() : null;
    let count = ArraySize(this.m_shown);
    if IsDefined(npcs) && count > 0 {
      npc = this.m_shown[first ? 0 : count - 1].npc;
      return GameInstance.FindEntityByID(this.m_game, npcs.ProxyEntity(npc)) as NPCPuppet;
    }
    let found: ref<NPCPuppet> = null;
    for id in GameInstance.GetDynamicEntitySystem().GetTaggedIDs(n"Tandem.Test") {
      let own = GameInstance.FindEntityByID(this.m_game, id) as NPCPuppet;
      if IsDefined(own) && own.IsDead() && (!first || !IsDefined(found)) {
        found = own;
      }
    }
    if IsDefined(found) && IsDefined(system) {
      npc = system.SharedNpcOf(found.GetEntityID());
    }
    return found;
  }

  private func Now() -> Float {
    return EngineTime.ToFloat(GameInstance.GetEngineTime(this.m_game));
  }
}

// (test) "test query corpses kill": the test gangers ("npc spawn") die, each
// thrown its own way (a ragdoll with an impulse) by our V: bodies for two
// games to compare. "test query corpses cut": each of them, dead, loses a
// limb, another each (left arm, right arm, left leg, right leg, head): what
// presence::CutBodies is read from. "test query corpses blast", "pickup",
// "drop": a grenade of ours goes off beside the first copy laid here; our V
// takes the last one on its shoulder as the game's own pick-up does, and puts
// it down: what a laid body must still do. "shove": the first is pushed as the
// game pushes a dead body that is shot; "where", "first": where the last, the
// first lies (its chest). Where no copy is laid (their owner's game), the first
// and last of the test's own bodies: what the game's own do. "blast N",
// "shove N", "first N": NPC N's body, ours or its copy.
// "test query corpses": the report.
public class TandemCorpsesTest {
  private static func Cut(game: GameInstance) -> Void {
    let n = 0;
    for id in GameInstance.GetDynamicEntitySystem().GetTaggedIDs(n"Tandem.Test") {
      let npc = GameInstance.FindEntityByID(game, id) as NPCPuppet;
      if IsDefined(npc) && npc.IsDead() {
        DismembermentComponent.RequestDismemberment(npc, TandemOutcomes.PartOf(n % 5), gameDismWoundType.CLEAN, npc.GetWorldPosition());
        n += 1;
      }
    }
    TandemNative.Log(s"corpse test: \(n) dead ganger(s) lose a limb each");
  }

  public static func Command(game: GameInstance, command: String) -> Void {
    if StrBeginsWith(command, "test query corpses cut") {
      TandemCorpsesTest.Cut(game);
      return;
    }
    if !StrBeginsWith(command, "test query corpses kill") {
      let corpses = TandemCorpses.Of(game);
      let what = StrAfterFirst(command, "corpses ");
      if IsDefined(corpses) && (StrBeginsWith(what, "blast") || StrBeginsWith(what, "shove") || Equals(what, "where") || StrBeginsWith(what, "first") || Equals(what, "pickup") || Equals(what, "drop")) {
        corpses.TestTouch(what);
      } else if IsDefined(corpses) {
        corpses.Report();
      }
      return;
    }
    let ids = GameInstance.GetDynamicEntitySystem().GetTaggedIDs(n"Tandem.Test");
    let player = GetPlayer(game);
    let n = 0;
    for id in ids {
      let npc = GameInstance.FindEntityByID(game, id) as NPCPuppet;
      if IsDefined(npc) && !npc.IsDead() {
        npc.Kill(player, false, false);
        let at = npc.GetWorldPosition();
        let angle = Cast<Float>(n) * 2.1;
        let way = Vector4(CosF(angle) * 6.0, SinF(angle) * 6.0, 3.0, 0.0);
        npc.QueueEvent(CreateForceRagdollEvent(n"tandem_test"));
        GameInstance.GetDelaySystem(game).DelayEvent(npc, CreateRagdollApplyImpulseEvent(at, way, 5.0), 0.1, false);
        n += 1;
      }
    }
    TandemNative.Log(s"corpse test: \(n) ganger(s) killed and thrown");
  }
}

// Its ragdoll component is on (NPCPuppet's own, the one SetDisableRagdoll toggles).
@addMethod(NPCPuppet)
public func TandemRagdollOn() -> Bool {
  return IsDefined(this.m_npcRagdollComponent) && this.m_npcRagdollComponent.IsEnabled();
}
