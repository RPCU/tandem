// Quickhacks in a shared world (docs/architecture/combat.md, "Quickhacks from two
// players on one target"; docs/research/coop-perks.md §6).
//
// A guest's quickhack on a proxy runs in its own game as in solo: the
// panel, the RAM cost, its cooldown and queue, the upload bar, the effect
// on the proxy (its look, its damage ticks: hits for the host). The effects
// it lands go to the host as for a hit (NpcEffect, Combat.reds). Here:
//
// - Guest: the upload's start goes to the host (NpcHack), with the upload
//   time our game computed (our perks).
// - Host: the real NPC is being hacked for that long, as the game does it
//   for an upload (AIQuickHackStatusEffect.BeingHacked, and
//   BeingHackedWithTraceableHack for a traceable one), its uploads in the
//   order they arrive; a non-stealth quickhack effect a guest lands alerts
//   it, turns it on that guest's puppet and traces that guest (the game
//   only does this for the host's V: NPCPuppet.OnQuickHackEffectApplied
//   checks the instigator against the local player).
// - Host: every upload on its NPCs (ours and the guests') and every
//   quickhack effect on them goes to everyone (NpcHackState, NpcStatus);
//   guests show them on their proxies, so their quickhack menu's "already
//   affected" lockouts and the proxy's look are the host's.
// - NPC netrunners: a host NPC hacking a guest's puppet is that guest's
//   business (PlayerHack): its game runs the hack on its own V with its
//   proxy as the hacker (its ICE, the upload bar, the effect; an ICE
//   counterhack lands on the proxy and goes to the host as an effect).
// - Cars: a quickhack on the copy of a car another V drives is a request to
//   the driver's game (VehicleHack), which applies it to the car it drives.
//   One on a shared vehicle no V drives (traffic, parked, placed: Traffic.reds)
//   goes to every other game (TrafficHack): the vehicle's owner applies it
//   (ours: here, as in solo), and every game but ours marks it "Hacked by
//   NAME" in our colour while it lasts.
//
// Spreading (Contagion, Short Circuit, Synapse Burnout...): the vanilla
// spread is keyed to the local player (SpreadInitEffector and SpreadEffector
// take GetPlayer for the spread count, range and executor), so it runs on
// the caster's game only, over its proxies; each copy it lands is an effect
// on a proxy, forwarded like any other. The host never runs a guest's
// completion effects (no SpreadInitEffector there), so its spread map has no
// entry for them and a forwarded effect does not spread again.

public class TandemUpload {
  public let npc: Uint32;
  public let player: Uint32;
  public let action: TweakDBID;
  public let endsAt: Float;
  public let traceable: Bool;
  // The body it runs on (the session's ids are gone at its end).
  public let entity: EntityID;
}

// Guest: an effect put on a proxy because the host's NPC has it.
public class TandemMirroredEffect {
  public let npc: Uint32;
  public let effect: TweakDBID;
}

// Another player's quickhack on a shared vehicle, marked while it lasts.
public class TandemCarMark {
  public let id: Uint32;
  public let player: Uint32;
  public let mappin: NewMappinID;
  public let until: Float;
}

// The engine's word that the brakes it forced on the car our V drives let go
// (ForceBrakesUntilStoppedOrFor's callback): kept here, said on the tick.
public class TandemCarBrakesOver extends vehicleForceBrakesCallbackListener {
  public let over: Bool;
  public let interrupted: Bool;

  // job thread safe: it only sets its own fields; TandemHacks reads them on the tick.
  public cb func OnForceBrakeComplete(wasInterrupted: Bool) -> Bool {
    this.interrupted = wasInterrupted;
    this.over = true;
    return true;
  }
}

// A partner's hack on the car our V drives, while it holds (the driver).
public class TandemCarHackHeld {
  public let hack: Int32;
  public let player: Uint32;
  public let car: wref<VehicleObject>;
  public let since: Float;
  public let seconds: Float;
  public let brakes: ref<TandemCarBrakesOver>;
  public let late: Bool;
}

// Guest: an NPC's hack on our V that came before our proxy of that NPC
// (its NpcSpawn on its way, or its body not in yet): played once the proxy
// is here, given up after TandemHacks.NpcHackWait() s.
public class TandemPendingNpcHack {
  public let npc: Uint32;
  public let player: Uint32;
  public let action: TweakDBID;
  public let flags: Int32;
  public let since: Float;
}

public class TandemHacks extends ScriptableSystem {
  // Host: guests' uploads on our NPCs, in arrival order. Guest: the other
  // players' uploads on host NPCs, shown on our proxies.
  private let m_uploads: array<ref<TandemUpload>>;
  private let m_mirrored: array<ref<TandemMirroredEffect>>;
  private let m_now: Float;
  private let m_you: Uint32;
  private let m_carMarks: array<ref<TandemCarMark>>;
  private let m_carHeld: ref<TandemCarHackHeld>;
  private let m_npcHacks: array<ref<TandemPendingNpcHack>>;
  // What our own V's quickhacks upload to, and since when.
  private let m_ourTargets: array<EntityID>;
  private let m_ourSince: array<Float>;

  public static func Get(game: GameInstance) -> ref<TandemHacks> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemHacks") as TandemHacks;
  }

  public static func Session(game: GameInstance) -> ref<TandemSystem> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemSystem") as TandemSystem;
  }

  // Every frame, from TandemSystem.Tick (you: our player id, 0 when not in
  // a session or not playing yet).
  public static func Tick(game: GameInstance, now: Float, you: Uint32) -> Void {
    let hacks = TandemHacks.Get(game);
    if IsDefined(hacks) {
      hacks.Update(game, now, you);
    }
  }

  public func Update(game: GameInstance, now: Float, you: Uint32) -> Void {
    this.m_now = now;
    let events = TandemNative.TakeHackEvents();
    if you == 0u {
      if this.m_you != 0u {
        this.Reset();
      }
      this.m_you = 0u;
      return;
    }
    this.m_you = you;
    for event in events {
      if event.kind == 1 {
        this.StartRemoteUpload(game, event);
      } else if event.kind == 2 {
        this.ShowUpload(game, event);
      } else if event.kind == 3 {
        this.MirrorEffect(game, event);
      } else if event.kind == 4 {
        if !this.HackedByNpc(game, event.npc, event.action, event.flags) {
          this.HoldNpcHack(event);
        }
      } else if event.kind == 5 {
        this.CarHacked(game, event);
      } else if event.kind == 6 {
        this.TrafficHacked(game, event);
      }
    }
    this.RetryNpcHacks(game);
    this.EndUploads(game);
    this.EndCarMarks(game, false);
    this.WatchCarHack(game);
  }

  public func You() -> Uint32 {
    return this.m_you;
  }

  public static func StepName(step: Int32) -> String {
    if step == 0 {
      return "runs";
    }
    return step == 1 ? "finished" : "failed";
  }

  public static func CarHackName(hack: Int32) -> String {
    if hack == 0 {
      return "brakes";
    }
    return hack == 1 ? "explode" : "accelerate";
  }

  private func Reset() -> Void {
    this.EndCarMarks(GetGameInstance(), true);
    this.m_carHeld = null;
    ArrayClear(this.m_npcHacks);
    // Uploads still running for players gone with the session: what we held
    // on their NPC for them comes off (alone it stayed "being hacked").
    for upload in this.m_uploads {
      let npc = GameInstance.FindEntityByID(GetGameInstance(), upload.entity) as ScriptedPuppet;
      if IsDefined(npc) && !npc.HasActiveQuickHackUpload() {
        StatusEffectHelper.RemoveStatusEffect(npc, t"AIQuickHackStatusEffect.BeingHacked");
        StatusEffectHelper.RemoveStatusEffect(npc, t"AIQuickHackStatusEffect.BeingHackedWithTraceableHack");
      }
    }
    ArrayClear(this.m_uploads);
    ArrayClear(this.m_mirrored);
  }

  // ---- who is who ----

  public static func NpcOf(game: GameInstance, id: EntityID) -> Uint32 {
    let system = TandemHacks.Session(game);
    return IsDefined(system) ? system.NpcOf(id) : 0u;
  }

  public static func NpcEntity(game: GameInstance, npc: Uint32) -> ref<ScriptedPuppet> {
    let system = TandemHacks.Session(game);
    if !IsDefined(system) {
      return null;
    }
    let id = system.NpcEntity(npc);
    return EntityID.IsDefined(id) ? GameInstance.FindEntityByID(game, id) as ScriptedPuppet : null;
  }

  // The player a V entity in our world is: our V (us), a puppet (them), 0.
  public static func PlayerOf(game: GameInstance, id: EntityID) -> Uint32 {
    let system = TandemHacks.Session(game);
    if !IsDefined(system) || !EntityID.IsDefined(id) {
      return 0u;
    }
    let player = GetPlayer(game);
    if IsDefined(player) && player.GetEntityID() == id {
      return system.You();
    }
    return system.PlayerOfPuppet(id);
  }

  // ---- uploads ----

  // Every upload to an NPC (ScriptedPuppet.OnUploadProgressStateChanged,
  // below): our V's on a proxy goes to the host; our V's on one of our NPCs
  // (host) goes to everyone.
  public static func UploadEvent(target: ref<ScriptedPuppet>, evt: ref<UploadProgramProgressEvent>) -> Void {
    if !Equals(evt.progressBarContext, EProgressBarContext.QuickHack) || !Equals(evt.progressBarType, EProgressBarType.UPLOAD) {
      return;
    }
    let action = evt.action;
    if !IsDefined(action) || !IsDefined(target) {
      return;
    }
    let game = target.GetGame();
    let player = GetPlayer(game);
    let executor = action.GetExecutor();
    if !IsDefined(player) || !IsDefined(executor) || executor.GetEntityID() != player.GetEntityID() {
      return;
    }
    let hacks = TandemHacks.Get(game);
    let npc = TandemHacks.NpcOf(game, target.GetEntityID());
    if npc == 0u || !IsDefined(hacks) || hacks.You() == 0u {
      return;
    }
    let started = Equals(evt.state, EUploadProgramState.STARTED);
    if !started && !Equals(evt.state, EUploadProgramState.COMPLETED) {
      return;
    }
    if TandemOwn.Npc(game, npc) {
      TandemNative.SendNpcHackState(npc, hacks.You(), action.GetObjectActionID(), started ? 0 : 1, started ? evt.duration : 0.0);
      return;
    }
    if started {
      let traceable = QuickHackableHelper.WillHackRevealPlayer(player, target.GetRecordID(), action);
      TandemNative.SendNpcHack(npc, action.GetObjectActionID(), evt.duration, traceable ? 1 : 0);
      TandemNative.Log(s"hacks: our upload of \(TandemNames.Of(action.GetObjectActionID())) on proxy \(npc) sent to the host (\(evt.duration) s\(traceable ? ", traceable" : ""))");
    }
  }

  // Host: a guest is uploading on our NPC. The NPC is being hacked for as
  // long as the guest's upload takes, as for one of ours; the effect comes
  // when the guest's upload completes (NpcEffect).
  private func StartRemoteUpload(game: GameInstance, event: TandemHackEvent) -> Void {
    let npc = TandemHacks.NpcEntity(game, event.npc);
    let puppet = TandemNpcs.PuppetOf(game, event.player);
    if !IsDefined(npc) || npc.IsDead() || !IsDefined(puppet) {
      TandemNative.SendNpcHackState(event.npc, event.player, event.action, 2, 0.0);
      TandemNative.Log(s"hacks: player \(event.player)'s upload of \(TandemNames.Of(event.action)) on npc \(event.npc) failed (no NPC or no puppet)");
      return;
    }
    // An actor of our V's scene, while it lasts: the upload fails, as one
    // the NPC is out of reach for (Restrictions.reds, the host's backstop).
    if TandemHacks.SceneRefuses(game, npc, event.npc, event.player, event.action) {
      TandemNative.SendNpcHackState(event.npc, event.player, event.action, 2, 0.0);
      return;
    }
    let ahead = 0;
    for running in this.m_uploads {
      if running.npc == event.npc {
        ahead += 1;
      }
    }
    if npc.HasActiveQuickHackUpload() {
      ahead += 1; // our own V's
    }
    let upload = new TandemUpload();
    upload.npc = event.npc;
    upload.player = event.player;
    upload.action = event.action;
    upload.endsAt = this.m_now + MaxF(event.seconds, 0.0);
    upload.traceable = (event.flags & 1) != 0;
    upload.entity = npc.GetEntityID();
    ArrayPush(this.m_uploads, upload);
    TandemHacks.HoldBeingHacked(npc, upload, puppet.GetEntityID());
    TandemNative.SendNpcHackState(event.npc, event.player, event.action, 0, event.seconds);
    TandemCommsNative.PartnerUpload(event.npc, event.player, event.action, 0, event.seconds);
    TandemNative.Log(s"hacks: player \(event.player) uploads \(TandemNames.Of(event.action)) on npc \(event.npc) (\(event.seconds) s, \(ahead) other upload(s) on it)");
  }

  // Host: a guest's quickhack on an actor of our V's scene, during it (its
  // upload here; the effects it lands in Npcs.reds).
  public static func SceneRefuses(game: GameInstance, npc: ref<ScriptedPuppet>, id: Uint32, player: Uint32, action: TweakDBID) -> Bool {
    let story = TandemStorySystem.Get(game);
    return IsDefined(story) && IsDefined(story.Restrictions())
      && story.Restrictions().RefusesHack(npc, id, player, TandemNames.Of(action));
  }

  // A status effect from someone (or no one: an undefined id).
  public static func Put(target: ref<ScriptedPuppet>, effect: TweakDBID, from: EntityID) -> Void {
    if EntityID.IsDefined(from) {
      StatusEffectHelper.ApplyStatusEffect(target, effect, from);
    } else {
      StatusEffectHelper.ApplyStatusEffect(target, effect);
    }
  }

  // What OnUploadProgressStateChanged applies on STARTED. Applied again if
  // something removed it while an upload still runs (our V's upload ending
  // removes it whatever else is uploading).
  public static func HoldBeingHacked(npc: ref<ScriptedPuppet>, upload: ref<TandemUpload>, from: EntityID) -> Void {
    if !StatusEffectSystem.ObjectHasStatusEffect(npc, t"AIQuickHackStatusEffect.BeingHacked") {
      TandemHacks.Put(npc, t"AIQuickHackStatusEffect.BeingHacked", from);
    }
    if upload.traceable && !StatusEffectSystem.ObjectHasStatusEffect(npc, t"AIQuickHackStatusEffect.BeingHackedWithTraceableHack") {
      TandemHacks.Put(npc, t"AIQuickHackStatusEffect.BeingHackedWithTraceableHack", from);
    }
  }

  // Uploads whose time is up, in the order they arrived (host: the real
  // NPC's; guest: the others' shown on our proxies).
  private func EndUploads(game: GameInstance) -> Void {
    let kept: array<ref<TandemUpload>>;
    let ended: array<ref<TandemUpload>>;
    for upload in this.m_uploads {
      if this.m_now >= upload.endsAt {
        ArrayPush(ended, upload);
      } else {
        ArrayPush(kept, upload);
      }
    }
    this.m_uploads = kept;
    for upload in ended {
      let npc = TandemHacks.NpcEntity(game, upload.npc);
      if TandemOwn.Npc(game, upload.npc) {
        let alive = IsDefined(npc) && !npc.IsDead();
        TandemNative.SendNpcHackState(upload.npc, upload.player, upload.action, alive ? 1 : 2, 0.0);
        TandemCommsNative.PartnerUpload(upload.npc, upload.player, upload.action, alive ? 1 : 2, 0.0);
        TandemNative.Log(s"hacks: player \(upload.player)'s upload of \(TandemNames.Of(upload.action)) on npc \(upload.npc) \(alive ? "done" : "failed")");
      }
      if IsDefined(npc) && !this.Uploading(upload.npc) && !npc.HasActiveQuickHackUpload() {
        StatusEffectHelper.RemoveStatusEffect(npc, t"AIQuickHackStatusEffect.BeingHacked");
        StatusEffectHelper.RemoveStatusEffect(npc, t"AIQuickHackStatusEffect.BeingHackedWithTraceableHack");
      }
    }
    // Still running: still being hacked.
    for upload in this.m_uploads {
      let npc = TandemHacks.NpcEntity(game, upload.npc);
      let puppet = TandemNpcs.PuppetOf(game, upload.player);
      if IsDefined(npc) && !npc.IsDead() {
        TandemHacks.HoldBeingHacked(npc, upload, IsDefined(puppet) ? puppet.GetEntityID() : EntityID());
      }
    }
  }

  // proto::kTimeHacking (16) while a quickhack of our V's uploads, whatever the
  // target, else 0: from the game's own upload bar on it, gone with its end,
  // done or cut short.
  public func OurUploads(game: GameInstance, now: Float) -> Int32 {
    let player = GetPlayer(game);
    for began in TandemStreaming.TakePoints(TandemPointKind.UploadBegan()) {
      if IsDefined(player) && began.other == player.GetEntityID() && !ArrayContains(this.m_ourTargets, began.entity) {
        ArrayPush(this.m_ourTargets, began.entity);
        ArrayPush(this.m_ourSince, now);
      }
    }
    let i = ArraySize(this.m_ourTargets) - 1;
    while i >= 0 {
      if !this.BarUp(game, this.m_ourTargets[i]) || now < this.m_ourSince[i] || now - this.m_ourSince[i] > 60.0 {
        ArrayErase(this.m_ourTargets, i);
        ArrayErase(this.m_ourSince, i);
      }
      i -= 1;
    }
    return ArraySize(this.m_ourTargets) > 0 ? 16 : 0;
  }

  private func BarUp(game: GameInstance, target: EntityID) -> Bool {
    return GameInstance.GetStatPoolsSystem(game).IsStatPoolAdded(Cast<StatsObjectID>(target), gamedataStatPoolType.QuickHackUpload);
  }

  // A quickhack of that player's is on its way to a living NPC.
  public func Uploads(game: GameInstance, player: Uint32) -> Bool {
    for upload in this.m_uploads {
      if upload.player == player && this.m_now < upload.endsAt {
        let npc = TandemHacks.NpcEntity(game, upload.npc);
        if !IsDefined(npc) || !npc.IsDead() {
          return true;
        }
      }
    }
    return false;
  }

  private func Uploading(npc: Uint32) -> Bool {
    for upload in this.m_uploads {
      if upload.npc == npc {
        return true;
      }
    }
    return false;
  }

  // Guest: the host's word on an upload to one of its NPCs. Ours: the host
  // runs it. Another player's: shown on our proxy until it ends.
  private func ShowUpload(game: GameInstance, event: TandemHackEvent) -> Void {
    let what = TandemNames.Of(event.action);
    if event.player == this.m_you {
      TandemNative.Log(s"hacks: the host \(TandemHacks.StepName(event.state)) our upload of \(what) on npc \(event.npc)");
      return;
    }
    // A partner's: its indicator, tinted, while we are linked (Comms.reds).
    TandemCommsNative.PartnerUpload(event.npc, event.player, event.action, event.state, event.seconds);
    if event.state == 0 {
      let upload = new TandemUpload();
      upload.npc = event.npc;
      upload.player = event.player;
      upload.action = event.action;
      upload.endsAt = this.m_now + MaxF(event.seconds, 0.0) + 1.0; // the host's end, or this
      ArrayPush(this.m_uploads, upload);
      let proxy = TandemHacks.NpcEntity(game, event.npc);
      let puppet = TandemNpcs.PuppetOf(game, event.player);
      if IsDefined(proxy) {
        TandemHacks.HoldBeingHacked(proxy, upload, IsDefined(puppet) ? puppet.GetEntityID() : EntityID());
      }
      TandemNative.Log(s"hacks: player \(event.player) uploads \(what) on npc \(event.npc) (\(event.seconds) s, shown on its proxy)");
    } else {
      // Ended on the host: ends here at once.
      for upload in this.m_uploads {
        if upload.npc == event.npc && upload.player == event.player && upload.action == event.action {
          upload.endsAt = this.m_now;
        }
      }
      TandemNative.Log(s"hacks: player \(event.player)'s upload of \(what) on npc \(event.npc) \(event.state == 1 ? "done" : "failed")");
    }
  }

  // ---- quickhack effects on the host's NPCs ----

  // Host: a status effect came onto one of our NPCs (NPCPuppet
  // .OnStatusEffectApplied, below).
  public static func EffectApplied(npc: ref<NPCPuppet>, evt: ref<ApplyStatusEffectEvent>) -> Void {
    if !TandemOwn.Entity(npc.GetGame(), npc.GetEntityID()) || !evt.isNewApplication || evt.isAppliedOnSpawn || !IsDefined(evt.staticData) {
      return;
    }
    let effect = evt.staticData.GetID();
    if effect == t"AIQuickHackStatusEffect.BeingHacked" || effect == t"AIQuickHackStatusEffect.BeingHackedWithTraceableHack" {
      return; // uploads travel as NpcHackState
    }
    let tags = evt.staticData.GameplayTags();
    // A breach's daemons too (Breach.reds): an owner's NPC weakened by
    // another player's breach looks so on every proxy. And what stops a
    // netrunner's upload (Interrupts): its proxy wears it where the upload
    // runs on another V's game.
    let interrupt = TandemHacks.Interrupts(evt.staticData);
    if !ArrayContains(tags, n"Quickhack") && !TandemBreach.IsDaemonEffect(effect) && !interrupt {
      return;
    }
    let game = npc.GetGame();
    let hacks = TandemHacks.Get(game);
    let id = TandemHacks.NpcOf(game, npc.GetEntityID());
    if id == 0u || !IsDefined(hacks) || hacks.You() == 0u {
      return;
    }
    let who = TandemHacks.PlayerOf(game, evt.instigatorEntityID);
    TandemNative.SendNpcStatus(id, who, effect, true);
    TandemCommsNative.PartnerEffect(id, who, effect, true, TandemComms.EffectSeconds(npc, effect));
    // A guest's loud quickhack: what the game does for ours, when its queue
    // allows the NPC to notice (a queued hack's DisallowsAwarenessBumpInQueue,
    // as vanilla's OnStatusEffectApplied asks).
    if who != 0u && who != hacks.You() && ArrayContains(tags, n"Quickhack") && !ArrayContains(tags, n"Stealth") && QuickHackableQueueHelper.IsAwarenessBumpingAllowed(npc) {
      hacks.Victim(npc, id, who, effect);
    }
  }

  // What stops an NPC netrunner's upload on a V: vanilla's listener reads it
  // on the netrunner each tick (UploadFromNPCToPlayerListener
  // .OnStatPoolValueChanged, final.reds:195098), applied by the NPC's
  // behaviour and senses, both off on a proxy.
  public static func Interrupts(record: ref<StatusEffect_Record>) -> Bool {
    if !IsDefined(record) {
      return false;
    }
    let id = record.GetID();
    return id == t"AIQuickHackStatusEffect.HackingInterrupted" || id == t"AIQuickHackStatusEffect.HackRevealInterrupted" || record.GameplayTagsContains(n"CyberwareMalfunction");
  }

  public static func EffectRemoved(npc: ref<NPCPuppet>, evt: ref<RemoveStatusEffect>) -> Void {
    if !TandemOwn.Entity(npc.GetGame(), npc.GetEntityID()) || !evt.isFinalRemoval || !IsDefined(evt.staticData) {
      return;
    }
    let tags = evt.staticData.GameplayTags();
    if !ArrayContains(tags, n"Quickhack") && !TandemBreach.IsDaemonEffect(evt.staticData.GetID()) && !TandemHacks.Interrupts(evt.staticData) {
      return;
    }
    let id = TandemHacks.NpcOf(npc.GetGame(), npc.GetEntityID());
    if id != 0u {
      TandemNative.SendNpcStatus(id, 0u, evt.staticData.GetID(), false);
      TandemCommsNative.PartnerEffect(id, 0u, evt.staticData.GetID(), false, 0.0);
    }
  }

  // Host: our NPC was hit by a guest's non-stealth quickhack. Vanilla, for
  // our V (NonStealthQuickHackVictimEvent): trace the hacker
  // (RevealPlayerPositionIfNeeded) or else alert, and turn hostile to them.
  // The guest's game decides the trace (its V's combat and reveal state):
  // here the NPC is alerted either way.
  public func Victim(npc: ref<NPCPuppet>, id: Uint32, player: Uint32, effect: TweakDBID) -> Void {
    // One alert and trace per burst of effects (2 s), kept on the NPC
    // itself: this runs inside its status effect event, and a spread lands
    // on several NPCs in one frame, their events maybe at once (re.md
    // §13.229): two of them pushing into one array of this system is the
    // heap corruption of 2026-11-20 and 2026-12-06.
    let last = npc.m_tandemHackAlertAt;
    if last > 0.0 && this.m_now >= last && this.m_now - last < 2.0 {
      return;
    }
    let puppet = TandemNpcs.PuppetOf(npc.GetGame(), player);
    if !IsDefined(puppet) || npc.IsDead() {
      return;
    }
    npc.m_tandemHackAlertAt = this.m_now;
    NPCStatesComponent.AlertPuppet(npc);
    AIActionHelper.TryChangingAttitudeToHostile(npc, puppet);
    // A boss traces no one outside its fight (NPCPuppet
    // .RevealPlayerPositionIfNeeded).
    let traces = !ScriptedPuppet.IsBoss(npc) || Equals(npc.GetHighLevelStateFromBlackboard(), gamedataNPCHighLevelState.Combat);
    if traces {
      TandemNative.SendPlayerHack(player, id, t"AIQuickHack.HackRevealPosition", 1);
    }
    TandemNative.Log(s"hacks: npc \(id) noticed player \(player)'s quickhack (\(TandemNames.Of(effect))): alerted, hostile\(traces ? ", tracing them" : " (a boss out of its fight: no trace)")");
  }

  // Those of proxies gone or dead since (their word "off" never comes) go
  // before the list grows long: a session of many hours.
  private func PruneMirrored(game: GameInstance) -> Void {
    if ArraySize(this.m_mirrored) < 64 {
      return;
    }
    let live: array<ref<TandemMirroredEffect>>;
    for held in this.m_mirrored {
      let body = TandemHacks.NpcEntity(game, held.npc);
      if IsDefined(body) && !body.IsDead() {
        ArrayPush(live, held);
      }
    }
    this.m_mirrored = live;
  }

  // Guest: an effect on the host's NPC from another V's hack, or one that
  // left it: on our proxy as well.
  private func MirrorEffect(game: GameInstance, event: TandemHackEvent) -> Void {
    let proxy = TandemHacks.NpcEntity(game, event.npc);
    let what = TandemNames.Of(event.action);
    // A partner's effect: its indicator, tinted, while linked (Comms.reds;
    // the remaining time read once the proxy has it).
    let applied = event.state == 1;
    if applied && IsDefined(proxy) && !proxy.IsDead() && !StatusEffectSystem.ObjectHasStatusEffect(proxy, event.action) {
      let puppet = TandemNpcs.PuppetOf(game, event.player);
      TandemHacks.Put(proxy, event.action, IsDefined(puppet) ? puppet.GetEntityID() : EntityID());
      this.PruneMirrored(game);
      let mirrored = new TandemMirroredEffect();
      mirrored.npc = event.npc;
      mirrored.effect = event.action;
      ArrayPush(this.m_mirrored, mirrored);
      TandemNative.Log(s"hacks: npc \(event.npc) has \(what) from player \(event.player): on its proxy");
    }
    TandemCommsNative.PartnerEffect(event.npc, event.player, event.action, applied, applied ? TandemComms.EffectSeconds(proxy, event.action) : 0.0);
    if applied {
      return;
    }
    let kept: array<ref<TandemMirroredEffect>>;
    for mirrored in this.m_mirrored {
      if mirrored.npc == event.npc && mirrored.effect == event.action {
        if IsDefined(proxy) {
          StatusEffectHelper.RemoveStatusEffect(proxy, event.action);
        }
        TandemNative.Log(s"hacks: npc \(event.npc) lost \(what): off its proxy");
      } else {
        ArrayPush(kept, mirrored);
      }
    }
    this.m_mirrored = kept;
  }

  // ---- NPC netrunners against guests ----

  // Host: an NPC's hack about to land on a remote player's puppet (the
  // NPC-to-NPC path, since a puppet is no PlayerPuppet). It is that
  // player's: their game runs it on their V. True: handled, not to land here.
  public static func ForwardToGuest(target: ref<ScriptedPuppet>, evt: ref<HackTargetEvent>) -> Bool {
    if !IsDefined(target) {
      return false;
    }
    let game = target.GetGame();
    let system = TandemHacks.Session(game);
    let player = IsDefined(system) ? system.PlayerOfPuppet(target.GetEntityID()) : 0u;
    if player == 0u {
      return false;
    }
    let npc = TandemHacks.NpcOf(game, evt.netrunnerID);
    if npc == 0u || !IsDefined(evt.objectRecord) {
      TandemNative.Log(s"hacks: a hack on player \(player)'s puppet dropped (netrunner not shared)");
      return true;
    }
    let flags = 0;
    if evt.settings.isRevealPositionAction {
      flags += 1;
    }
    if evt.settings.showDirectionalIndicator {
      flags += 2;
    }
    if evt.settings.skipBeingHackedSetUp {
      flags += 4;
    }
    TandemNative.SendPlayerHack(player, npc, evt.objectRecord.GetID(), flags);
    TandemNative.Log(s"hacks: npc \(npc) hacks player \(player) (\(TandemNames.Of(evt.objectRecord.GetID()))): sent to their game");
    return true;
  }

  // How long an NPC's hack on our V waits for our proxy of its netrunner.
  public static func NpcHackWait() -> Float {
    return 3.0;
  }

  // Its netrunner's proxy not here yet: held (RetryNpcHacks).
  private func HoldNpcHack(event: TandemHackEvent) -> Void {
    let pending = new TandemPendingNpcHack();
    pending.npc = event.npc;
    pending.player = event.player;
    pending.action = event.action;
    pending.flags = event.flags;
    pending.since = this.m_now;
    ArrayPush(this.m_npcHacks, pending);
    TandemNative.Log(s"hacks: npc \(event.npc)'s hack \(TandemNames.Of(event.action)) on our V waits for our proxy of it");
  }

  // The held hacks: played once their proxy is here; too late, given up
  // (fallback `npc hack lost`).
  private func RetryNpcHacks(game: GameInstance) -> Void {
    if ArraySize(this.m_npcHacks) == 0 {
      return;
    }
    let kept: array<ref<TandemPendingNpcHack>>;
    for pending in this.m_npcHacks {
      if this.HackedByNpc(game, pending.npc, pending.action, pending.flags) {
        TandemNative.Log(s"hacks: npc \(pending.npc)'s hack played \(this.m_now - pending.since) s late, once our proxy of it came");
      } else if this.m_now - pending.since >= TandemHacks.NpcHackWait() {
        TandemDegraded.Fallback("npc hack lost", s"npc \(pending.npc)'s hack \(TandemNames.Of(pending.action)) on our V: no proxy of it here within \(TandemHacks.NpcHackWait()) s");
      } else {
        ArrayPush(kept, pending);
      }
    }
    this.m_npcHacks = kept;
  }

  // Guest: the host's NPC hacks our V: the same hack, from our proxy of it,
  // through the game's own path (ScriptedPuppet.OnHackTargetEvent: the
  // upload bar, ICE, the effect on our V). False: our proxy of the NPC is
  // not here yet (held: HoldNpcHack); true: played, or dropped with its
  // reason.
  private func HackedByNpc(game: GameInstance, npc: Uint32, action: TweakDBID, flags: Int32) -> Bool {
    let v = GetPlayer(game);
    let proxy = TandemHacks.NpcEntity(game, npc);
    let record = TweakDBInterface.GetObjectActionRecord(action);
    let what = TandemNames.Of(action);
    if !IsDefined(proxy) {
      return false;
    }
    if !IsDefined(v) || proxy.IsDead() || !IsDefined(record) {
      TandemNative.Log(s"hacks: npc \(npc)'s hack \(what) on our V dropped (\(!IsDefined(v) ? "no V" : proxy.IsDead() ? "its netrunner is dead" : "no such action here"))");
      return true;
    }
    let reveal = (flags & 1) != 0;
    // RevealPlayerPositionIfNeeded's own conditions, on the V they are about.
    if reveal && (v.IsInCombat() || v.IsBeingRevealed()) {
      TandemNative.Log(s"hacks: npc \(npc) would trace our V: in combat or already traced");
      return true;
    }
    // ScriptedPuppet.OnHackTargetEvent returns without a word on these two
    // (final.reds:22119): said here instead.
    if GameInstance.GetStatusEffectSystem(game).HasStatusEffect(v.GetEntityID(), t"AIQuickHackStatusEffect.BeingHacked") {
      TandemNative.Log(s"hacks: npc \(npc)'s hack \(what) on our V: another upload runs on it, the game drops this one");
      return true;
    }
    let prereqs: array<wref<IPrereq_Record>>;
    record.TargetPrereqs(prereqs);
    if !RPGManager.CheckPrereqs(prereqs, v) {
      TandemNative.Log(s"hacks: npc \(npc)'s hack \(what) on our V: its target prereqs refuse our V, the game drops it");
      return true;
    }
    let evt = new HackTargetEvent();
    evt.targetID = v.GetEntityID();
    evt.netrunnerID = proxy.GetEntityID();
    evt.objectRecord = record;
    evt.settings.isRevealPositionAction = reveal;
    evt.settings.showDirectionalIndicator = (flags & 2) != 0;
    evt.settings.skipBeingHackedSetUp = (flags & 4) != 0;
    if reveal {
      evt.settings.HUDData.bottomText = "LocKey#92249";
      evt.settings.HUDData.failedText = "LocKey#92985";
      evt.settings.HUDData.completedText = "LocKey#92985";
      evt.settings.HUDData.type = SimpleMessageType.Reveal;
    }
    v.QueueEvent(evt);
    if reveal {
      // As RevealPlayerPositionIfNeeded does after queuing its trace
      // (final.reds:126798): where the trace began. The upload's listener
      // stops a trace whose V is farther than RevealPositionMaxDistance from
      // it (final.reds:195077); unset, it is the world's origin and every
      // trace on a guest stopped at its first tick, without a word.
      GameInstance.GetBlackboardSystem(game).Get(GetAllBlackboardDefs().HackingMinigame).SetVector4(GetAllBlackboardDefs().HackingMinigame.LastPlayerHackPosition, v.GetWorldPosition());
    }
    TandemNative.Log(s"hacks: npc \(npc) hacks our V with \(what)\(reveal ? " (trace)" : "")");
    return true;
  }

  // The V's game: the NPC a trace on our V comes from, when it is a proxy
  // (0: none, or one we run). Its trace's end is then its owner's to play
  // (Traced; the wrap of UploadFromNPCToPlayerListener below).
  public static func TracingProxy(netrunner: wref<ScriptedPuppet>, trace: Bool) -> Uint32 {
    if !trace || !IsDefined(netrunner) {
      return 0u;
    }
    return TandemCombat.ProxyNpc(netrunner.GetGame(), netrunner);
  }

  // The netrunner's owner: its trace on player's V ran to its end on that
  // V's game. What the game does then (UploadFromNPCToPlayerListener
  // .OnStatPoolMaxValueReached, final.reds:194925), here where the
  // netrunner's squad is: it and each squadmate turn hostile to the V's
  // puppet and know where it is, and the security system hears of combat.
  public static func Traced(game: GameInstance, npc: Uint32, player: Uint32, npcs: ref<TandemNpcs>) -> Void {
    let netrunner = npcs.Owns(npc) ? GameInstance.FindEntityByID(game, npcs.EntityOfNpc(npc)) as ScriptedPuppet : null;
    let puppet = TandemNpcs.PuppetOf(game, player) as ScriptedPuppet;
    if !IsDefined(netrunner) || !IsDefined(puppet) || netrunner.IsDead() {
      TandemNative.Log(s"hacks: npc \(npc)'s trace of player \(player) ended, dropped (no netrunner or puppet here)");
      return;
    }
    let squad: array<EntityID>;
    AISquadHelper.GetSquadmatesID(netrunner, squad);
    let tracker: wref<TargetTrackingExtension>;
    let first = ArraySize(squad) > 0 ? GameInstance.FindEntityByID(game, squad[0]) as ScriptedPuppet : null;
    if !TargetTrackingExtension.Get(first, tracker) && !TargetTrackingExtension.Get(netrunner, tracker) {
      TandemNative.Log(s"hacks: npc \(npc)'s trace of player \(player) ended, dropped (no target tracker)");
      return;
    }
    TandemHacks.StartCombat(puppet, netrunner, tracker);
    for id in squad {
      TandemHacks.StartCombat(puppet, GameInstance.FindEntityByID(game, id) as ScriptedPuppet, tracker);
    }
    TandemNative.Log(s"hacks: npc \(npc)'s trace of player \(player) ran to its end: it and \(ArraySize(squad)) squadmate(s) are on them");
  }

  // An effect whose instigator is another V's puppet: that V's doing,
  // whose game runs its own side of it.
  public static func ByAnotherV(owner: ref<GameObject>, instigator: ref<GameObject>) -> Bool {
    return IsDefined(owner) && IsDefined(instigator) && TandemCombat.PuppetPlayer(owner.GetGame(), instigator) != 0u;
  }

  // The netrunner's owner: its hack on player's V ran to its end on that
  // V's game. The game signals HackingCompleted to the netrunner then
  // (UploadFromNPCToPlayerListener.OnStatPoolMaxValueReached), which ends
  // its AI's hack action (AISubActionQuickHack.Update waits for it): here,
  // where its AI runs, or it stood hacking a V it had finished with.
  public static func Done(game: GameInstance, npc: Uint32, player: Uint32, npcs: ref<TandemNpcs>) -> Void {
    let netrunner = npcs.Owns(npc) ? GameInstance.FindEntityByID(game, npcs.EntityOfNpc(npc)) as ScriptedPuppet : null;
    if !IsDefined(netrunner) || netrunner.IsDead() {
      TandemNative.Log(s"hacks: npc \(npc)'s hack on player \(player) ended, dropped (no netrunner here)");
      return;
    }
    ScriptedPuppet.SendActionSignal(netrunner, n"HackingCompleted", 1.0);
    TandemNative.Log(s"hacks: npc \(npc)'s hack on player \(player) ran to its end: its hack action ends");
  }

  // The listener's TryStartCombat, final.reds:194913.
  private static func StartCombat(target: ref<ScriptedPuppet>, npc: ref<ScriptedPuppet>, tracker: wref<TargetTrackingExtension>) -> Void {
    if IsDefined(npc) && !npc.IsDead() && AIActionHelper.TryChangingAttitudeToHostile(npc, target) {
      // A puppet this NPC holds as an unknown threat: taken off, injected
      // anew on the tick (the add below cannot make it hostile).
      TandemThreats.Renew(npc, target, 1.0, -1.0);
      tracker.AddThreat(target, true, target.GetWorldPosition(), 1.0, -1.0, false);
      npc.TriggerSecuritySystemNotification(target.GetWorldPosition(), target, ESecurityNotificationType.COMBAT);
    }
  }

  // ---- cars ----

  // The player whose car this is a copy of (0: a car of our world).
  public static func RemoteDriver(game: GameInstance, car: ref<VehicleObject>) -> Uint32 {
    let system = TandemHacks.Session(game);
    return IsDefined(system) && IsDefined(car) && system.You() != 0u ? system.PlayerOfCar(car.GetEntityID()) : 0u;
  }

  // A quickhack on the copy of a remote player's car: theirs to apply
  // (hack: 0 brakes, 1 explode, 2 accelerate). True: sent, not to apply here.
  public static func HackRemoteCar(game: GameInstance, car: ref<VehicleObject>, hack: Int32, seconds: Float) -> Bool {
    let driver = TandemHacks.RemoteDriver(game, car);
    if driver == 0u {
      return false;
    }
    TandemNative.SendVehicleHack(driver, hack, seconds);
    TandemNative.Log(s"hacks: our car hack \(hack) on player \(driver)'s car sent to them (\(seconds) s)");
    return true;
  }

  // A quickhack on a shared vehicle no V drives (a traffic car, a parked or
  // placed one, Traffic.reds): every other game hears it (TrafficHack), its
  // owner applies it and they mark it. True: its owner is another game, not
  // to apply here (our copy follows the owner's). Read and queue only: the
  // wraps below may run on any thread.
  public static func HackSharedCar(game: GameInstance, car: ref<VehicleObject>, hack: Int32, seconds: Float) -> Bool {
    let traffic = TandemTraffic.Of(game);
    if !IsDefined(car) || !IsDefined(traffic) || !TandemNative.IsStarted() {
      return false;
    }
    let id = traffic.IdOfBody(car.GetEntityID());
    if id == 0u {
      return false;
    }
    TandemNative.SendTrafficHack(id, hack, seconds);
    let mine = traffic.Mine(id);
    TandemNative.Log(s"hacks: our car hack \(hack) on shared vehicle \(id) said to the others (\(seconds) s, \(mine ? "ours: applied here" : "its owner applies it"))");
    return !mine;
  }

  // Another player quickhacked a shared vehicle: ours to apply when our game
  // runs it (the game's own effects of the hack on a vehicle, as
  // VehicleComponentPS.OnVehicleOverride* starts them); marked in every game
  // that has it, in the hacker's colour, while it lasts.
  private func TrafficHacked(game: GameInstance, event: TandemHackEvent) -> Void {
    let traffic = TandemTraffic.Of(game);
    let body = IsDefined(traffic) ? TandemTraffic.Body(game, traffic.BodyOf(event.npc)) : null;
    if !IsDefined(body) {
      TandemNative.Log(s"hacks: player \(event.player)'s car hack \(event.state) on vehicle \(event.npc): not in our world");
      return;
    }
    let applied = event.flags == 1;
    if applied {
      if event.state == 0 {
        body.ActivateNetrunnerQuickhack(VehicleNetrunnerQuickhackType.ForceBrakes);
      } else if event.state == 1 {
        body.ActivateNetrunnerQuickhack(VehicleNetrunnerQuickhackType.Explode);
      } else if event.state == 2 {
        body.EnableHighPriorityPanicDriving();
        body.ActivateNetrunnerQuickhack(VehicleNetrunnerQuickhackType.Accelerate);
      } else {
        applied = false;
      }
    }
    TandemNative.Log(s"hacks: player \(event.player) hacked vehicle \(event.npc): \(TandemHacks.CarHackName(event.state)) (\(event.seconds) s)\(applied ? ", applied (we run it)" : "")");
    this.MarkCar(game, body, event.npc, event.player, event.seconds > 0.0 ? event.seconds : 6.0);
  }

  // "Hacked by NAME" on the vehicle (world, minimap, map; the hacker's
  // colour), for `seconds`; the markers setting off shows none.
  private func MarkCar(game: GameInstance, body: ref<VehicleObject>, id: Uint32, player: Uint32, seconds: Float) -> Void {
    let comms = TandemComms.Of(game);
    if !TandemSettings.Markers() || !IsDefined(comms) {
      return;
    }
    for mark in this.m_carMarks {
      if mark.id == id && mark.player == player {
        mark.until = MaxF(mark.until, this.m_now + seconds);
        return;
      }
    }
    let mark = new TandemCarMark();
    mark.id = id;
    mark.player = player;
    mark.until = this.m_now + seconds;
    let name = TandemCoop.NameOf(player);
    mark.mappin = comms.MarkerOn(body, n"car", TandemText.F("Devices-HackedBy", name), TandemText.F("Devices-HackedByDescription", name), player);
    ArrayPush(this.m_carMarks, mark);
    TandemNative.Log(s"hacks: vehicle \(id) marked: hacked by player \(player) for \(seconds) s, registered \(mark.mappin.value != 0ul)");
  }

  // Each tick: the marks whose hack is over (all: the session's end).
  private func EndCarMarks(game: GameInstance, all: Bool) -> Void {
    let kept: array<ref<TandemCarMark>>;
    let shown = TandemSettings.Markers();
    for mark in this.m_carMarks {
      if all || !shown || this.m_now >= mark.until || this.m_now < mark.until - 600.0 {
        if mark.mappin.value != 0ul {
          GameInstance.GetMappinSystem(game).UnregisterMappin(mark.mappin);
        }
        TandemNative.Log(s"hacks: vehicle \(mark.id) unmarked (player \(mark.player)'s hack)");
      } else {
        ArrayPush(kept, mark);
      }
    }
    this.m_carMarks = kept;
  }

  // (test) TestQuery.reds, "car marks": the vehicles marked now (ids), or none.
  public func CarMarks() -> String {
    let out = "";
    for mark in this.m_carMarks {
      out += Equals(out, "") ? s"\(mark.id)" : s" \(mark.id)";
    }
    return Equals(out, "") ? "none" : out;
  }

  // The driver: someone hacked the car our V drives.
  private func CarHacked(game: GameInstance, event: TandemHackEvent) -> Void {
    let v = GetPlayer(game);
    let car: wref<VehicleObject>;
    if !IsDefined(v) || !VehicleComponent.GetVehicle(game, v, car) || !IsDefined(car) || !VehicleComponent.IsDriver(game, v) {
      TandemNative.Log(s"hacks: player \(event.player)'s car hack \(event.state) dropped (we are not driving)");
      return;
    }
    let held = new TandemCarHackHeld();
    held.hack = event.state;
    held.player = event.player;
    held.car = car;
    held.since = this.m_now;
    held.seconds = MaxF(event.seconds, 1.0);
    // Brakes: as the police netrunner's hack on V's car
    // (PreventionSystemHackerLoop.StopVehicle), braked to a stop or for its
    // length, then the wheel is V's again. Accelerate: the quickhack's own
    // effect, which the engine ends after its length (research §13.23).
    if event.state == 0 {
      held.brakes = new TandemCarBrakesOver();
      car.ForceBrakesUntilStoppedOrFor(held.seconds, held.brakes);
    } else if event.state == 1 {
      car.ActivateNetrunnerQuickhack(VehicleNetrunnerQuickhackType.Explode);
      held = null;
    } else if event.state == 2 {
      car.ActivateNetrunnerQuickhack(VehicleNetrunnerQuickhackType.Accelerate);
    } else {
      return;
    }
    this.m_carHeld = held;
    TandemNative.Log(s"hacks: player \(event.player) hacked the car we drive: \(TandemHacks.CarHackName(event.state)) (\(event.seconds) s)");
  }

  // The driver, each tick: the hack on our car over (the brakes let go, the
  // accelerate effect ended, the car gone), said once with how long it held
  // and whether our V is still at the wheel; one still on well past its
  // length is said too (a hack that never lets go: pair-car-hack).
  // script logic: no co-op rule, only the engine's own end of the hack read
  // (its callback, its flag) and said for the tests.
  private func WatchCarHack(game: GameInstance) -> Void {
    let held = this.m_carHeld;
    if !IsDefined(held) {
      return;
    }
    let car = held.car;
    let lasted = this.m_now - held.since;
    let over = !IsDefined(car) || (IsDefined(held.brakes) ? held.brakes.over : !car.IsVehicleAccelerateQuickhackActive());
    if over {
      let v = GetPlayer(game);
      let ours: wref<VehicleObject>;
      let seated = IsDefined(v) && IsDefined(car) && VehicleComponent.GetVehicle(game, v, ours) && ours == car && VehicleComponent.IsDriver(game, v);
      let interrupted = IsDefined(held.brakes) && held.brakes.interrupted;
      TandemNative.Log(s"hacks: the car we drive is ours again: player \(held.player)'s \(TandemHacks.CarHackName(held.hack)) over after \(lasted) s (length \(held.seconds) s), interrupted \(interrupted), our V at the wheel \(seated)");
      this.m_carHeld = null;
    } else if !held.late && lasted > held.seconds + 15.0 {
      held.late = true;
      TandemNative.Log(s"hacks: the car we drive still hacked after \(lasted) s: player \(held.player)'s \(TandemHacks.CarHackName(held.hack)) (length \(held.seconds) s)");
    }
  }
}

// (test) tools/game.sh cmd "hack npc [RECORD]", "hack car [brakes|accelerate|take]"
// (WorldCommands.reds).
public abstract class TandemHacksTest {
  public static func Run(game: GameInstance, command: String, proxy: ref<ScriptedPuppet>, car: ref<VehicleObject>) -> Void {
    if StrBeginsWith(command, "hack npc") {
      let record = StrLen(command) > 9 ? StrAfterFirst(StrAfterFirst(command, " "), " ") : "QuickHack.OverheatLvl1Hack";
      if !IsDefined(proxy) {
        TandemNative.Log("hack npc: no proxy");
        return;
      }
      // The game's own way to run a quickhack from our V on an NPC
      // (ScriptedPuppet.OnExecutePuppetActionEvent): cost, upload, effect.
      let run = new ExecutePuppetActionEvent();
      run.actionID = TDBID.Create(record);
      proxy.QueueEvent(run);
      TandemNative.Log(s"hack npc: \(record) on \(EntityID.ToDebugStringDecimal(proxy.GetEntityID()))");
    } else if Equals(command, "hack car") {
      if !IsDefined(car) || !TandemHacks.HackRemoteCar(game, car, 0, 3.0) {
        TandemNative.Log("hack car: no remote car");
      }
    } else if StrBeginsWith(command, "hack car ") {
      TandemHacksTest.Quickhack(game, StrAfterFirst(command, "hack car "), car);
    } else {
      TandemNative.Log(s"hack: unknown command \(command)");
    }
  }

  // "hack car brakes|accelerate|take": the vehicle quickhack's own action
  // queued on the copy of a remote player's car, as the quickhack menu does
  // (the VehicleComponentPS hooks below run: brakes and accelerate go to
  // the driver's game, a takeover is refused).
  public static func Quickhack(game: GameInstance, which: String, car: ref<VehicleObject>) -> Void {
    let player = GetPlayer(game);
    let ps = IsDefined(car) ? car.GetVehiclePS() : null;
    if !IsDefined(ps) || !IsDefined(player) || TandemHacks.RemoteDriver(game, car) == 0u {
      TandemNative.Log("hack car: no remote car");
      return;
    }
    let action: ref<ActionBool>;
    if Equals(which, "brakes") {
      let brakes = new VehicleOverrideForceBrakes();
      brakes.SetProperties(false, true);
      action = brakes;
    } else if Equals(which, "accelerate") {
      let accelerate = new VehicleOverrideAccelerate();
      accelerate.SetProperties(false, true);
      action = accelerate;
    } else if Equals(which, "take") {
      let take = new ToggleTakeOverControl();
      take.SetProperties(false, true);
      action = take;
    } else {
      TandemNative.Log(s"hack car: unknown quickhack \(which)");
      return;
    }
    action.SetExecutor(player);
    GameInstance.GetPersistencySystem(game).QueuePSEvent(ps.GetID(), ps.GetClassName(), action);
    TandemNative.Log(s"hack car: \(which) quickhack on player \(TandemHacks.RemoteDriver(game, car))'s car \(TandemNative.EntityHex(car.GetEntityID()))");
  }
}

// Owner: when this NPC last reacted to another V's loud quickhack
// (TandemHacks.Victim), in the session clock; 0: never.
@addField(NPCPuppet)
public let m_tandemHackAlertAt: Float;

// Every quickhack's upload as its bar appears on the target, an NPC, a device
// or a car (StartUpload): whose it is, for the others (OurUploads).
@wrapMethod(QuickHackUploadListener)
protected cb func OnStatPoolAdded() -> Bool {
  let result = wrappedMethod();
  if TandemNative.IsStarted() && IsDefined(this.m_action) && this.m_action.IsQuickHack() {
    let by = this.m_action.GetExecutor();
    if IsDefined(by) && by.IsPlayer() {
      TandemStreaming.QueuePoint(TandemPointKind.UploadBegan(), this.m_action.GetRequesterID(), by.GetEntityID(), n"None", Vector4(0.0, 0.0, 0.0, 0.0), 0);
    }
  }
  return result;
}

// Every upload to an NPC, as the game reports it to the target.
@wrapMethod(ScriptedPuppet)
protected cb func OnUploadProgressStateChanged(evt: ref<UploadProgramProgressEvent>) -> Bool {
  let result = wrappedMethod(evt);
  TandemHacks.UploadEvent(this, evt);
  return result;
}

// Host: an NPC netrunner's hack on a remote player's puppet goes to them.
@wrapMethod(ScriptedPuppet)
protected cb func OnHackTargetEvent(evt: ref<HackTargetEvent>) -> Bool {
  if TandemHacks.ForwardToGuest(this, evt) {
    return true;
  }
  return wrappedMethod(evt);
}

// A hack on our V from a proxy (HackedByNpc) ran to its end: the game's own
// end of it, and the netrunner's owner ends its AI's hack (HackDone: the
// game signals HackingCompleted to the netrunner here, our proxy, whose AI
// is off). A trace's squad part (each squadmate turned on our V,
// final.reds 194958-194978) is the owner's too (TandemHacks.Traced): the
// proxy has no squad here, and that part reads its first squadmate
// whatever.
@wrapMethod(UploadFromNPCToPlayerListener)
protected cb func OnStatPoolMaxValueReached(value: Float) -> Bool {
  let npc = TandemHacks.TracingProxy(this.m_npcPuppet, this.m_ssAction);
  if npc == 0u {
    let proxy = IsDefined(this.m_npcPuppet) ? TandemCombat.ProxyNpc(this.m_npcPuppet.GetGame(), this.m_npcPuppet) : 0u;
    let done = wrappedMethod(value);
    if proxy != 0u {
      TandemFight.SendHackDone(proxy);
      TandemNative.LogDebug(s"hacks: npc \(proxy)'s hack on our V ran to its end: its owner ends its hack");
    }
    return done;
  }
  this.m_ssAction = false;
  let result = wrappedMethod(value);
  this.m_ssAction = true;
  this.m_playerPuppet.RemoveLinkedStatusEffects(true);
  TandemFight.SendTraced(npc);
  TandemFight.SendHackDone(npc);
  TandemNative.Log(s"hacks: npc \(npc)'s trace of our V ran to its end: its owner sets its squad on us");
  return result;
}

@addField(UploadFromNPCToPlayerListener)
private let m_tandemStopSaid: Bool;

// A trace on our V from a proxy, each tick of its upload: when one of the
// reasons the game stops it holds (final.reds:195063-195092, the trace's
// branch), said once; the game stops it without a word.
@wrapMethod(UploadFromNPCToPlayerListener)
public func OnStatPoolValueChanged(oldValue: Float, newValue: Float, percToPoints: Float) -> Void {
  let npc = this.m_tandemStopSaid ? 0u : TandemHacks.TracingProxy(this.m_npcPuppet, this.m_ssAction);
  if npc != 0u {
    let why = "";
    let v = this.m_playerPuppet as PlayerPuppet;
    if this.m_useInterruptionPrereqs {
      why = this.m_action.CanInterrupt(this.m_npcPuppet) ? "its interruption prereqs hold on the proxy" : "";
    } else if !IsDefined(v) || !ScriptedPuppet.IsActive(v) {
      why = "our V is not active";
    } else if v.IsInCombat() {
      why = "our V is in combat";
    } else {
      let from = GameInstance.GetBlackboardSystem(this.m_gameInstance).Get(GetAllBlackboardDefs().HackingMinigame).GetVector4(GetAllBlackboardDefs().HackingMinigame.LastPlayerHackPosition);
      let most = GameInstance.GetStatsSystem(this.m_gameInstance).GetStatValue(Cast<StatsObjectID>(v.GetEntityID()), gamedataStatType.RevealPositionMaxDistance);
      let far = Vector4.Distance(v.GetWorldPosition(), from);
      if far > most {
        why = s"our V is \(far) m from where it began, more than \(most)";
      } else if this.StopHackBasedOnTier(v.GetPlayerStateMachineBlackboard().GetInt(GetAllBlackboardDefs().PlayerStateMachine.HighLevel)) {
        why = "our V's scene tier forbids it";
      } else if !ScriptedPuppet.IsActive(this.m_npcPuppet) {
        why = "the proxy is not active";
      } else if GameInstance.GetStatusEffectSystem(this.m_gameInstance).HasStatusEffect(v.GetEntityID(), t"BaseStatusEffect.RevealInterrupted") {
        why = "our V has RevealInterrupted";
      }
    }
    if StrLen(why) > 0 {
      this.m_tandemStopSaid = true;
      TandemNative.Log(s"hacks: npc \(npc)'s trace of our V stops at \(newValue)%: \(why)");
    }
  }
  wrappedMethod(oldValue, newValue, percToPoints);
}

// Host: quickhack effects on our NPCs, for everyone (and a guest's alert).
@wrapMethod(NPCPuppet)
protected cb func OnStatusEffectApplied(evt: ref<ApplyStatusEffectEvent>) -> Bool {
  let result = wrappedMethod(evt);
  TandemHacks.EffectApplied(this, evt);
  return result;
}

@wrapMethod(NPCPuppet)
protected cb func OnStatusEffectRemoved(evt: ref<RemoveStatusEffect>) -> Bool {
  let result = wrappedMethod(evt);
  TandemHacks.EffectRemoved(this, evt);
  return result;
}

// Vehicle quickhacks on the copy of a car another V drives: requests to the
// driver's game (the copy only follows the driver's car). On a shared
// vehicle no V drives: told to every other game, applied by its owner (here
// when it is ours).
@wrapMethod(VehicleComponentPS)
protected func OnVehicleOverrideForceBrakes(evt: ref<VehicleOverrideForceBrakes>) -> EntityNotificationType {
  if TandemHacks.HackRemoteCar(this.GetGameInstance(), this.GetOwnerEntity(), 0, TweakDBInterface.GetFloat(t"player.vehicleQuickHacks.forceBrakesDuration", 0.0)) {
    return EntityNotificationType.DoNotNotifyEntity;
  }
  if TandemHacks.HackSharedCar(this.GetGameInstance(), this.GetOwnerEntity(), 0, TweakDBInterface.GetFloat(t"player.vehicleQuickHacks.forceBrakesDuration", 0.0)) {
    return EntityNotificationType.DoNotNotifyEntity;
  }
  return wrappedMethod(evt);
}

@wrapMethod(VehicleComponentPS)
protected func OnVehicleOverrideExplode(evt: ref<VehicleOverrideExplode>) -> EntityNotificationType {
  if TandemHacks.HackRemoteCar(this.GetGameInstance(), this.GetOwnerEntity(), 1, 0.0) {
    return EntityNotificationType.DoNotNotifyEntity;
  }
  if TandemHacks.HackSharedCar(this.GetGameInstance(), this.GetOwnerEntity(), 1, 0.0) {
    return EntityNotificationType.DoNotNotifyEntity;
  }
  return wrappedMethod(evt);
}

@wrapMethod(VehicleComponentPS)
protected func OnVehicleOverrideAccelerate(evt: ref<VehicleOverrideAccelerate>) -> EntityNotificationType {
  if TandemHacks.HackRemoteCar(this.GetGameInstance(), this.GetOwnerEntity(), 2, TweakDBInterface.GetFloat(t"player.vehicleQuickHacks.accelerateDuration", 0.0)) {
    return EntityNotificationType.DoNotNotifyEntity;
  }
  if TandemHacks.HackSharedCar(this.GetGameInstance(), this.GetOwnerEntity(), 2, TweakDBInterface.GetFloat(t"player.vehicleQuickHacks.accelerateDuration", 0.0)) {
    return EntityNotificationType.DoNotNotifyEntity;
  }
  return wrappedMethod(evt);
}

// Taking control of a car (remote-views.md): a car another V drives, at its
// wheel or remotely, or a partner's own car, is that V's: the takeover is
// refused, and our V told who has it (RemoteView.reds, on the tick: read
// and queue only here). Any other car is taken as in single player; a
// shared one another game runs is handed to ours by the host (traffic.md).
@wrapMethod(VehicleComponentPS)
protected func OnToggleTakeOverControl(evt: ref<ToggleTakeOverControl>) -> EntityNotificationType {
  let car = this.GetOwnerEntity();
  let driver = TandemRemoteView.TakenBy(this.GetGameInstance(), car);
  if driver != 0u {
    TandemStreaming.QueuePoint(TandemPointKind.RemoteRefused(), car.GetEntityID(), EntityID.FromHash(0ul), n"None", car.GetWorldPosition(), Cast<Int32>(driver));
    return EntityNotificationType.DoNotNotifyEntity;
  }
  return wrappedMethod(evt);
}

// System Collapse from another V on an NPC here (its effect forwarded or
// mirrored, the caster's puppet its instigator): its trace and RAM cost
// buffs are the caster's, which its own game gives it, where the effect
// runs on its target too (final.reds SystemCollapseModifyRevealBarEffector:
// GetPlayer); here they went to our V (coop-perks §6.2).
// job thread safe: reads only; skips or calls the wrapped method.
@wrapMethod(SystemCollapseModifyRevealBarEffector)
protected func ActionOn(owner: ref<GameObject>) -> Void {
  if !TandemHacks.ByAnotherV(owner, this.GetInstigator()) {
    wrappedMethod(owner);
  }
}

@wrapMethod(SystemCollapseModifyRevealBarEffector)
protected func RepeatedAction(owner: ref<GameObject>) -> Void {
  if !TandemHacks.ByAnotherV(owner, this.GetInstigator()) {
    wrappedMethod(owner);
  }
}


// Its end takes the cost buff off the caster: ours only for our own cast.
// job thread safe: reads only; skips or calls the wrapped method.
@wrapMethod(SystemCollapseLifetimeEffector)
protected func Uninitialize(game: GameInstance) -> Void {
  if !TandemHacks.ByAnotherV(this.GetOwner(), this.GetInstigator()) {
    wrappedMethod(game);
  }
}
