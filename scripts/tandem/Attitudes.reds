// How NPCs see the remote Vs: each puppet is in an attitude group of its own
// (tweaks/tandem/attitudes.tweak), never in V's `player` group, where an NPC
// turned hostile to one V turned hostile to every V (vanilla makes an NPC
// hostile to its target's whole group: AttitudeAgent.SetAttitudeTowardsAgentGroup;
// engine-knowledge §13.11).
//
// What the attitude system does (game 2.50 exe, engine-knowledge §13.17):
// - GetAttitudeRelation(a, b) reads the group table: TweakDB's relations
//   and the persistent overrides, symmetric. A group with no relation
//   record reads friendly.
// - SetAttitudeRelation(a, b, x) does not write that table: it sets x
//   between every agent now in group a and every agent now in group b
//   (per-agent pairs, both ways). Agents that join either group later do
//   not get it, and GetAttitudeRelation never shows it.
// So the group table must hold the puppets' relations from the start: the
// player's own Attitude records are cloned for each group of ours as the
// tweaks load (AttitudeTweak.reds). Start reads the table back and logs
// whether the engine took them ("attitudes: declared relations ...").
// What the records cannot give is copied at run time, agent by agent:
// - a relation of V's that changed since the records (a quest's or a
//   security system's persistent change), or every relation when the
//   records did not take: SetAttitudeRelation between a puppet's group and
//   each group seen on an NPC, a camera or a turret (or its security
//   system) around V or a puppet;
// - each NPC, as it and V see each other, onto the puppet's agent
//   (AttitudeAgent.SetAttitudeTowards) where that differs from what the
//   groups give: on the tick after the NPC came into the world
//   (NPCPuppet.OnGameAttached, queued), and every 2 s for what changed
//   since (a quest turning one NPC friendly). What changed between an NPC
//   and a puppet alone stays (that V provoked it).
//   What a V's own deed did (an NPC it provoked) is not copied: it is
//   shared with the Vs close to that fight alone (Anger.reds).
// Nothing is persistent: never saved.

// An NPC came into our world. It may run on a job thread while the world
// streams in: queued only, taken by TandemAttitudes.Spawned on the tick, and
// by TandemNpcAnims.Events as a change of its states (`attach`).
@wrapMethod(NPCPuppet)
protected cb func OnGameAttached() -> Bool {
  let result = wrappedMethod();
  TandemStreaming.QueueStreamed(TandemStreamKind.Npc(), this.GetEntityID(), n"attach", true);
  return result;
}

public class TandemNpcAttitude {
  public let npc: EntityID;
  public let body: EntityID;
  // EAIAttitude values (-1: not yet).
  public let toV: Int32;
  public let fromV: Int32;
  public let seenAt: Float;
}

public class TandemAttitudes {
  private let m_game: GameInstance;
  // The player each of Groups() is held by (0: free).
  private let m_holders: array<Uint32>;
  // The groups seen on NPCs, with V's relations to each as last copied:
  // V's towards it, and its towards V (EAIAttitude values; -1: not yet).
  private let m_seen: array<CName>;
  private let m_vTowards: array<Int32>;
  private let m_towardsV: array<Int32>;
  private let m_lastScan: Float;
  // The scan under way (0: none; else its next step, ScanOn), and the NPCs it
  // found; weak: one may leave the world between two of its ticks.
  private let m_scanStep: Int32;
  private let m_around: array<wref<NPCPuppet>>;
  // Each NPC around and each puppet, with the NPC's attitudes to and from V
  // as last copied onto that puppet.
  private let m_pairs: array<ref<TandemNpcAttitude>>;
  // Where the last one was found (Pair).
  private let m_pairAt: Int32;
  // NPCs that came into the world next to a puppet, by what the engine's
  // own relations gave the puppet on our first tick with them: V's
  // attitudes, or not (then copied).
  private let m_freshSame: Int32;
  private let m_freshDiffer: Int32;
  private let m_lastFresh: EntityID;
  // The NPC queue (TandemStreamKind.Npc), taken here and split: the NPCs
  // that came into the world (ours, Spawned), and what the game changed on
  // one (NpcAnims.reds: its states, weapon, workspot), kept for TakeChanged.
  // A coming is a change too: the states a body attaches with are written
  // by no state event (NpcAnims.reds, Events).
  private let m_came: array<TandemStreamed>;
  private let m_changed: array<TandemStreamed>;
  // The NPCs that came, for TandemNpcs (TakeAttached): those the targeting
  // system does not list are shared all the same.
  private let m_attached: array<EntityID>;
  // When the proxies last took their owners' word (Mirror).
  private let m_mirroredAt: Float;
  // Whom a provoked gang fights (Anger.reds), and our player id as last told.
  private let m_anger: ref<TandemAnger>;
  private let m_you: Uint32;

  // One per puppet at a time (3 guests at most, core endpoint.hpp kMaxGuests).
  public static func Groups() -> array<CName> {
    return [n"tandem_player_1", n"tandem_player_2", n"tandem_player_3"];
  }

  // The puppet records' own (tweaks/tandem/puppet.tweak), and every
  // puppet's beyond Groups().
  public static func Shared() -> CName {
    return n"tandem_player";
  }

  public static func IsOurs(group: CName) -> Bool {
    return StrBeginsWith(NameToString(group), "tandem_player");
  }

  public func Start(game: GameInstance) -> Void {
    this.m_game = game;
    this.m_holders = [0u, 0u, 0u];
    this.m_anger = new TandemAnger();
    this.m_anger.Start(game);
    let declared = 0;
    for id in [t"Attitudes.Group_TandemPlayer", t"Attitudes.Group_TandemPlayer1", t"Attitudes.Group_TandemPlayer2", t"Attitudes.Group_TandemPlayer3"] {
      if IsDefined(TweakDBInterface.GetAttitudeGroupRecord(id)) {
        declared += 1;
      }
    }
    TandemNative.Log(s"attitudes: \(declared) of 4 puppet groups declared");
    TandemStreaming.TakeStreamed(TandemStreamKind.Npc());
    ArrayClear(this.m_came);
    ArrayClear(this.m_changed);
    ArrayClear(this.m_attached);
    this.Befriend(TandemAttitudes.Shared());
    TandemNative.Log(this.Declared());
  }

  // Whether the engine's group table holds the relations AttitudeTweak.reds
  // declared: every vanilla group's relation to `player` next to its
  // relation to the first group of ours, both read from the table
  // (GetAttitudeRelation never shows what the runtime copy sets). A group
  // of ours with no relation reads friendly (0), so the groups that tell are
  // those `player` is not friendly with. One line, for the log and for
  // "puppet relations" (test).
  public func Declared() -> String {
    let read = TweakDBInterface.GetInt(TandemAttitudeRelations.ReadFlat(), -1);
    let cloned = TweakDBInterface.GetInt(TandemAttitudeRelations.MirroredFlat(), -1);
    let tweak = s"tweak: \(read) Attitude records read, \(TweakDBInterface.GetInt(TandemAttitudeRelations.PlayersFlat(), -1)) with player, \(cloned) cloned";
    if read < 0 {
      tweak = "tweak: never ran";
    }
    let system = GameInstance.GetAttitudeSystem(this.m_game);
    let all = TandemAttitudes.Groups();
    let ours = all[0];
    let groups = TandemAttitudeRelations.RecordsOf("AttitudeGroup");
    let telling = 0;
    let same = 0;
    let differ = "";
    for record in groups {
      let group = record as AttitudeGroup_Record;
      let name = n"None";
      if IsDefined(group) {
        name = group.Name();
      }
      if IsNameValid(name) && !TandemAttitudes.IsOurs(name) && NotEquals(name, n"player") {
        let players = EnumInt(system.GetAttitudeRelation(n"player", name));
        let puppets = EnumInt(system.GetAttitudeRelation(ours, name));
        if players != 0 {
          telling += 1;
        }
        if players == puppets && players != 0 {
          same += 1;
        } else if players != puppets && StrLen(differ) < 120 {
          differ += s" \(NameToString(name)) \(players)/\(puppets)";
        }
      }
    }
    let verdict = "unknown (no group player is not friendly with)";
    if telling > 0 && same == telling {
      verdict = "took";
    } else if telling > 0 && same == 0 {
      verdict = "did NOT take (the runtime copy carries them)";
    } else if telling > 0 {
      verdict = "took in part";
    }
    // "In part" is the save at work: a quest or the story changed some of
    // V's relations at run time (q001_scavengers, a gang turned hostile),
    // which no TweakDB record can know and the runtime copy carries
    // (measured 2026-11-22: 260 of 270 took, the 10 others quest groups).
    // Only records that did not reach the engine at all are a degradation.
    if telling > 0 && same == 0 { TandemDegraded.State("attitude relations", s"declared relations \(verdict): \(same) of \(telling) groups"); } else if telling > 0 { TandemDegraded.Over("attitude relations"); }
    if telling > 0 && same > 0 && same < telling {
      verdict = "took (the rest changed at run time by the save, carried by the runtime copy)";
    }
    let line = s"attitudes: declared relations \(verdict): \(same) of \(telling) groups player is not friendly with read the same for \(NameToString(ours)), of \(ArraySize(groups)) groups (\(tweak))";
    if StrLen(differ) > 0 {
      line += s"; player/\(NameToString(ours)) differ:\(differ)";
    }
    return line;
  }

  // (test query attitude ...) "V a/b puppet c/d": how V and a puppet stand
  // with a group (the engine's group table: the group to it / it to the
  // group) or with an NPC (agent to agent: the NPC to it / it to the NPC);
  // EAIAttitude values, 0 friendly, 1 neutral, 2 hostile.
  public func QueryGroup(group: CName, puppet: CName) -> String {
    let system = GameInstance.GetAttitudeSystem(this.m_game);
    let vGroup = this.PlayerGroup();
    return s"V \(EnumInt(system.GetAttitudeRelation(group, vGroup)))/\(EnumInt(system.GetAttitudeRelation(vGroup, group))) puppet \(EnumInt(system.GetAttitudeRelation(group, puppet)))/\(EnumInt(system.GetAttitudeRelation(puppet, group)))";
  }

  public func QueryNpc(npc: ref<GameObject>, body: ref<GameObject>) -> String {
    let player = GetPlayer(this.m_game);
    if !IsDefined(npc) || !IsDefined(body) || !IsDefined(player) || !IsDefined(npc.GetAttitudeAgent()) || !IsDefined(body.GetAttitudeAgent()) {
      return "none";
    }
    let group = npc.GetAttitudeAgent().GetAttitudeGroup();
    return s"V \(EnumInt(GameObject.GetAttitudeBetween(npc, player)))/\(EnumInt(GameObject.GetAttitudeBetween(player, npc))) puppet \(EnumInt(GameObject.GetAttitudeBetween(npc, body)))/\(EnumInt(GameObject.GetAttitudeBetween(body, npc))) (\(NameToString(group)))";
  }

  // (test query attitude fresh) the NPCs that came next to a puppet since
  // the session began, by what the engine alone gave the puppet, and the
  // last one (QueryNpc reads it: "test query attitude npc fresh").
  public func QueryFresh() -> String {
    return s"\(this.m_freshSame) same \(this.m_freshDiffer) differ";
  }

  // The NPCs that came into the world since the last call (TandemNpcs).
  public func TakeAttached() -> array<EntityID> {
    this.Drain();
    let taken = this.m_attached;
    ArrayClear(this.m_attached);
    return taken;
  }

  public func LastFresh() -> EntityID {
    return this.m_lastFresh;
  }

  // The NPC queue since the last call, each event to its reader's list.
  private func Drain() -> Void {
    let streamed = TandemStreaming.TakeStreamed(TandemStreamKind.Npc());
    for event in streamed {
      if event.attached {
        ArrayPush(this.m_came, event);
        if ArraySize(this.m_attached) < 1024 {
          ArrayPush(this.m_attached, event.entity);
        }
      }
      ArrayPush(this.m_changed, event);
    }
    // Nobody takes the changes (no session, not recording): they are of no
    // use later.
    if ArraySize(this.m_changed) > 4096 {
      ArrayClear(this.m_changed);
    }
  }

  // What the game changed on NPCs since the last call (cls: what; queued by
  // the wraps of NpcAnims.reds, `attach` by OnGameAttached), in order. Game
  // thread.
  public func TakeChanged() -> array<TandemStreamed> {
    this.Drain();
    let taken = this.m_changed;
    ArrayClear(this.m_changed);
    return taken;
  }

  // Each tick: the NPCs that came into the world since the last one get
  // V's attitudes on every puppet now, not at the next 2 s scan. Logged
  // (debug) per NPC and puppet: what the engine's relations alone gave
  // ("engine alone": the declared relations at work), and what stands after
  // the copy, which is what the NPC's first decisions read.
  public func Spawned(now: Float, bodies: array<ref<GameObject>>) -> Void {
    this.Drain();
    this.m_you = TandemNative.You();
    this.m_anger.Take(this.m_you);
    let streamed = this.m_came;
    ArrayClear(this.m_came);
    let player = GetPlayer(this.m_game);
    if ArraySize(streamed) == 0 || ArraySize(bodies) == 0 || !IsDefined(player) {
      return;
    }
    let vAgent = player.GetAttitudeAgent();
    let fresh: array<ref<NPCPuppet>>;
    for event in streamed {
      let npc = GameInstance.FindEntityByID(this.m_game, event.entity) as NPCPuppet;
      if IsDefined(npc) && IsDefined(npc.GetAttitudeAgent()) && !npc.IsPrevention() && !ArrayContains(fresh, npc) {
        let group = npc.GetAttitudeAgent().GetAttitudeGroup();
        if !TandemAttitudes.IsOurs(group) {
          ArrayPush(fresh, npc);
        }
      }
    }
    if ArraySize(fresh) == 0 || !IsDefined(vAgent) {
      return;
    }
    let before: array<Bool>;
    for npc in fresh {
      for body in bodies {
        ArrayPush(before, this.AsV(npc, vAgent, body));
      }
    }
    let none: array<CName>;
    this.See(fresh, none);
    this.CopyAgents(now, player, fresh, bodies);
    let i = 0;
    for npc in fresh {
      this.m_lastFresh = npc.GetEntityID();
      for body in bodies {
        let after = this.AsV(npc, vAgent, body);
        if before[i] {
          this.m_freshSame += 1;
        } else {
          this.m_freshDiffer += 1;
        }
        let group = npc.GetAttitudeAgent().GetAttitudeGroup();
        TandemNative.LogDebug(s"attitudes: fresh npc \(EntityID.ToDebugStringDecimal(npc.GetEntityID())) (\(NameToString(group))) to V \(EnumInt(npc.GetAttitudeAgent().GetAttitudeTowards(vAgent))), puppet \(EntityID.ToDebugStringDecimal(body.GetEntityID())) engine alone: \(before[i] ? "same" : "differs"), on its first tick: \(after ? "same" : "differs")");
        i += 1;
      }
    }
  }

  // Whether an NPC and a puppet see each other as the NPC and V do.
  private func AsV(npc: ref<NPCPuppet>, vAgent: ref<AttitudeAgent>, body: ref<GameObject>) -> Bool {
    let npcAgent = npc.GetAttitudeAgent();
    let bodyAgent = body.GetAttitudeAgent();
    if !IsDefined(bodyAgent) || !TandemAttitudes.IsOurs(bodyAgent.GetAttitudeGroup()) {
      return true;
    }
    return Equals(npcAgent.GetAttitudeTowards(bodyAgent), npcAgent.GetAttitudeTowards(vAgent)) && Equals(bodyAgent.GetAttitudeTowards(npcAgent), vAgent.GetAttitudeTowards(npcAgent));
  }

  // A group for this player's puppet: the one it holds, a free one, or the
  // shared one when all are taken.
  public func Claim(player: Uint32) -> CName {
    let groups = TandemAttitudes.Groups();
    let i = 0;
    while i < ArraySize(groups) {
      if this.m_holders[i] == player {
        return groups[i];
      }
      i += 1;
    }
    i = 0;
    while i < ArraySize(groups) {
      if this.m_holders[i] == 0u {
        this.m_holders[i] = player;
        return groups[i];
      }
      i += 1;
    }
    return TandemAttitudes.Shared();
  }

  public func Release(player: Uint32) -> Void {
    this.m_anger.Forget(player);
    let i = 0;
    while i < ArraySize(this.m_holders) {
      if this.m_holders[i] == player {
        this.m_holders[i] = 0u;
      }
      i += 1;
    }
  }

  // Puts a puppet in a group, then, in one of ours, gives it V's
  // relations towards the agents around now (SetAttitudeRelation only
  // reaches agents already in the group: the puppet must be in it first).
  // Returns the group the puppet reads back.
  public func Put(body: ref<GameObject>, group: CName) -> CName {
    let agent = body.GetAttitudeAgent();
    if !IsDefined(agent) {
      return n"";
    }
    agent.SetAttitudeGroup(group);
    let now = agent.GetAttitudeGroup();
    if TandemAttitudes.IsOurs(now) {
      this.Befriend(now);
      this.CopyAll(now);
    }
    return now;
  }

  // Every 2 s while there are puppets (or our V is drawn into a fight of one
  // that left, Anger.reds): new groups around V and the puppets,
  // and V's relations that changed.
  public func Tick(now: Float, bodies: array<ref<GameObject>>) -> Void {
    if this.m_scanStep > 0 {
      this.ScanOn(now, bodies);
      return;
    }
    if now - this.m_lastScan < 2.0 {
      return;
    }
    this.m_lastScan = now;
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    let around = player.GetNPCsAroundObject(60.0);
    let places: array<Vector4>;
    ArrayPush(places, player.GetWorldPosition());
    for body in bodies {
      ArrayPush(places, body.GetWorldPosition());
      let near = body.GetNPCsAroundObject(60.0);
      for npc in near {
        if !ArrayContains(around, npc) {
          ArrayPush(around, npc);
        }
      }
    }
    // The groups of the cameras and turrets around (a security system
    // with no NPC of its faction near): a puppet takes V's relation to
    // them as to any group seen.
    let devices = TandemDevices.Get(this.m_game);
    let sensors: array<CName>;
    if IsDefined(devices) {
      sensors = devices.SensorGroupsNear(places, 60.0);
    }
    this.See(around, sensors);
    ArrayClear(this.m_around);
    for npc in around {
      ArrayPush(this.m_around, npc);
    }
    this.m_scanStep = 1;
  }

  // The scan goes on, a tick a step: 16 NPCs copied, then the next, then the
  // anger. In one tick it was the session's most regular long one (6 ms every
  // 2 s, 2027-01-01).
  private func ScanOn(now: Float, bodies: array<ref<GameObject>>) -> Void {
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      this.m_scanStep = 0;
      return;
    }
    let first = (this.m_scanStep - 1) * 16;
    let last = first < ArraySize(this.m_around) ? first + 16 : ArraySize(this.m_around);
    let copies = first < ArraySize(this.m_around);
    let here: array<ref<NPCPuppet>>;
    let i = copies ? first : 0;
    while i < last && i < ArraySize(this.m_around) {
      let npc: ref<NPCPuppet> = this.m_around[i];
      if IsDefined(npc) && npc.IsAttached() {
        ArrayPush(here, npc);
      }
      i += 1;
    }
    if copies {
      this.CopyAgents(now, player, here, bodies);
      this.m_scanStep += 1;
      return;
    }
    this.ForgetPairs(now);
    this.StepAnger(now, player, here, bodies);
    ArrayClear(this.m_around);
    this.m_scanStep = 0;
  }

  public func Anger() -> ref<TandemAnger> {
    return this.m_anger;
  }

  // A provoked gang and the Vs close to it (Anger.reds): ours and the
  // puppets, against the NPCs we run.
  private func StepAnger(now: Float, player: ref<GameObject>, around: array<ref<NPCPuppet>>, bodies: array<ref<GameObject>>) -> Void {
    let system = TandemSystem.Of(this.m_game);
    if !IsDefined(system) || this.m_you == 0u {
      return;
    }
    let vs: array<ref<GameObject>>;
    let players: array<Uint32>;
    ArrayPush(vs, player);
    ArrayPush(players, this.m_you);
    for body in bodies {
      let who = system.PlayerOfPuppet(body.GetEntityID());
      if who != 0u && IsDefined(body.GetAttitudeAgent()) {
        ArrayPush(vs, body);
        ArrayPush(players, who);
      }
    }
    this.m_anger.Step(now, this.Ours(around), vs, players, this.m_you);
  }

  // Those of them our game runs: a proxy takes its owner's word (Mirror).
  private func Ours(around: array<ref<NPCPuppet>>) -> array<ref<NPCPuppet>> {
    let ours: array<ref<NPCPuppet>>;
    for npc in around {
      if !TandemOwn.IsProxy(this.m_game, npc.GetEntityID()) {
        ArrayPush(ours, npc);
      }
    }
    return ours;
  }

  // The session is over (System.reds); not for a world that is going away.
  public static func End(attitudes: ref<TandemAttitudes>, worldStays: Bool) -> Void {
    if IsDefined(attitudes) && worldStays {
      attitudes.m_anger.End();
    }
  }

  // The groups of these NPCs (and devices: `extra`) that are new to us,
  // and V's relation to every group seen, where it is new or changed,
  // between the agents of that group and of ours.
  private func See(around: array<ref<NPCPuppet>>, extra: array<CName>) -> Void {
    let vGroup = this.PlayerGroup();
    let added = "";
    let groups = extra;
    for npc in around {
      let agent = npc.GetAttitudeAgent();
      // The police look at each V as its own heat says (Police.reds):
      // V's relation to them is never a puppet's.
      if IsDefined(agent) && !npc.IsPrevention() {
        ArrayPush(groups, agent.GetAttitudeGroup());
      }
    }
    for group in groups {
      if IsNameValid(group) && !ArrayContains(this.m_seen, group) && !TandemAttitudes.IsOurs(group) && NotEquals(group, vGroup) && NotEquals(group, n"police") {
        ArrayPush(this.m_seen, group);
        ArrayPush(this.m_vTowards, -1);
        ArrayPush(this.m_towardsV, -1);
        added += s" \(NameToString(group))";
      }
    }
    if StrLen(added) > 0 {
      TandemNative.Log(s"attitudes: \(ArraySize(this.m_seen)) groups follow \(NameToString(vGroup))'s relations, new:\(added)");
    }
    let system = GameInstance.GetAttitudeSystem(this.m_game);
    let active = this.Active();
    let i = 0;
    while i < ArraySize(this.m_seen) {
      let other = this.m_seen[i];
      let vTowards = this.m_anger.Relation(other, this.m_you, EnumInt(system.GetAttitudeRelation(vGroup, other)));
      let towardsV = this.m_anger.Relation(other, this.m_you, EnumInt(system.GetAttitudeRelation(other, vGroup)));
      if vTowards != this.m_vTowards[i] || towardsV != this.m_towardsV[i] {
        let why = this.m_vTowards[i] < 0 ? "new" : "V's changed";
        for ours in active {
          this.CopyRelation(ours, other, vTowards, towardsV, why);
        }
        this.m_vTowards[i] = vTowards;
        this.m_towardsV[i] = towardsV;
      }
      i += 1;
    }
  }

  // V's group relation to a group, between the agents in one of ours and
  // the agents in that group now (relations are symmetric: one call sets
  // both ways; the group table it does not touch is logged for reference).
  private func CopyRelation(ours: CName, other: CName, vTowards: Int32, towardsV: Int32, why: String) -> Void {
    let system = GameInstance.GetAttitudeSystem(this.m_game);
    // A group met for the first time whose declared relation is V's
    // already: nothing to set (the engine gives it to every agent, those
    // to come too).
    if Equals(why, "new") && EnumInt(system.GetAttitudeRelation(ours, other)) == vTowards && EnumInt(system.GetAttitudeRelation(other, ours)) == towardsV {
      return;
    }
    system.SetAttitudeRelation(ours, other, IntEnum<EAIAttitude>(vTowards));
    TandemNative.Log(s"attitudes: \(NameToString(ours)) / \(NameToString(other)) (\(why)): V's \(vTowards)/\(towardsV) set between their agents (group table \(EnumInt(system.GetAttitudeRelation(ours, other))))");
  }

  // Each NPC around, as it sees V and V sees it, onto each puppet's agent
  // where the groups alone do not give it (a relation the attitude system
  // did not take, or an NPC's own attitude to V that a quest set): once per
  // NPC and puppet, then whenever the NPC's attitude to V changes. What
  // changed between an NPC and a puppet alone stays.
  private func CopyAgents(now: Float, player: ref<GameObject>, around: array<ref<NPCPuppet>>, bodies: array<ref<GameObject>>) -> Void {
    let vAgent = player.GetAttitudeAgent();
    if !IsDefined(vAgent) {
      return;
    }
    let copied = 0;
    // A proxy takes its owner's word instead (Mirror): its attitude to our
    // V is the owner's NPC's to our puppet there, not to theirs.
    let ours = this.Ours(around);
    this.m_pairAt = -1;
    for body in bodies {
      let bodyAgent = body.GetAttitudeAgent();
      if IsDefined(bodyAgent) && TandemAttitudes.IsOurs(bodyAgent.GetAttitudeGroup()) {
        for npc in ours {
          let npcAgent = npc.GetAttitudeAgent();
          if IsDefined(npcAgent) && !TandemAttitudes.IsOurs(npcAgent.GetAttitudeGroup()) && !npc.IsPrevention() {
            let toV = IntEnum<EAIAttitude>(this.m_anger.ToCopy(npc, player, this.m_you, EnumInt(npcAgent.GetAttitudeTowards(vAgent))));
            let fromV = IntEnum<EAIAttitude>(this.m_anger.ToCopy(npc, player, this.m_you, EnumInt(vAgent.GetAttitudeTowards(npcAgent))));
            let pair = this.Pair(npc.GetEntityID(), body.GetEntityID());
            pair.seenAt = now;
            if EnumInt(toV) != pair.toV || EnumInt(fromV) != pair.fromV {
              let keeps = this.m_anger.Keeps(npc, body, EnumInt(toV));
              if !keeps && NotEquals(npcAgent.GetAttitudeTowards(bodyAgent), toV) {
                npcAgent.SetAttitudeTowards(bodyAgent, toV);
                copied += 1;
              }
              if !keeps && NotEquals(bodyAgent.GetAttitudeTowards(npcAgent), fromV) {
                bodyAgent.SetAttitudeTowards(npcAgent, fromV);
                copied += 1;
              }
              pair.toV = EnumInt(toV);
              pair.fromV = EnumInt(fromV);
            }
          }
        }
      }
    }
    if copied > 0 {
      TandemNative.Log(s"attitudes: \(copied) NPC attitudes copied from V's onto puppets");
    }
  }

  // NPCs gone for 30 s are forgotten (back in range, they start from V's again).
  private func ForgetPairs(now: Float) -> Void {
    let kept: array<ref<TandemNpcAttitude>>;
    for pair in this.m_pairs {
      if now - pair.seenAt < 30.0 {
        ArrayPush(kept, pair);
      }
    }
    this.m_pairs = kept;
  }

  private func Pair(npc: EntityID, body: EntityID) -> ref<TandemNpcAttitude> {
    // The one after the last found first: the scan asks in the list's own
    // order, nearly always.
    let next = this.m_pairAt + 1;
    if next < ArraySize(this.m_pairs) && this.m_pairs[next].npc == npc && this.m_pairs[next].body == body {
      this.m_pairAt = next;
      return this.m_pairs[next];
    }
    let i = 0;
    for known in this.m_pairs {
      if known.npc == npc && known.body == body {
        this.m_pairAt = i;
        return known;
      }
      i += 1;
    }
    this.m_pairAt = ArraySize(this.m_pairs);
    let pair = new TandemNpcAttitude();
    pair.npc = npc;
    pair.body = body;
    pair.toV = -1;
    pair.fromV = -1;
    ArrayPush(this.m_pairs, pair);
    return pair;
  }

  // V's group (quests may move V to another).
  private func PlayerGroup() -> CName {
    let player = GetPlayer(this.m_game);
    if IsDefined(player) && IsDefined(player.GetAttitudeAgent()) {
      return player.GetAttitudeAgent().GetAttitudeGroup();
    }
    return n"player";
  }

  // Our groups in use: the held ones and the shared one.
  private func Active() -> array<CName> {
    let groups = TandemAttitudes.Groups();
    let active: array<CName>;
    let i = 0;
    while i < ArraySize(groups) {
      if this.m_holders[i] != 0u {
        ArrayPush(active, groups[i]);
      }
      i += 1;
    }
    ArrayPush(active, TandemAttitudes.Shared());
    return active;
  }

  // Vs are friends: V and every puppet.
  private func Befriend(group: CName) -> Void {
    let system = GameInstance.GetAttitudeSystem(this.m_game);
    let vGroup = this.PlayerGroup();
    system.SetAttitudeRelation(group, vGroup, EAIAttitude.AIA_Friendly);
    system.SetAttitudeRelation(vGroup, group, EAIAttitude.AIA_Friendly);
    let ours = TandemAttitudes.Groups();
    ArrayPush(ours, TandemAttitudes.Shared());
    for other in ours {
      system.SetAttitudeRelation(group, other, EAIAttitude.AIA_Friendly);
      system.SetAttitudeRelation(other, group, EAIAttitude.AIA_Friendly);
    }
  }

  private func CopyAll(group: CName) -> Void {
    let system = GameInstance.GetAttitudeSystem(this.m_game);
    let vGroup = this.PlayerGroup();
    for other in this.m_seen {
      this.CopyRelation(group, other, this.m_anger.Relation(other, this.m_you, EnumInt(system.GetAttitudeRelation(vGroup, other))), this.m_anger.Relation(other, this.m_you, EnumInt(system.GetAttitudeRelation(other, vGroup))), "puppet put in");
    }
  }

  // ---- Attitudes across games (npcs.md, "Attitudes") ----

  // Owner (Npcs.reds, ShareSlow): one of ours, its attitude to each V (our
  // own, a remote V's puppet: index i, player i + 1), told when it changes,
  // read in its slice (Npcs.reds ShareSlow, a pass every 0.25 s) or at once
  // after a hit, once a round (0.1 s) at most. The owner's AI turned it (a provoked
  // civilian, a gang on whoever hit its member, police, a fight's end): its
  // proxies follow.
  public static func Say(now: Float, npc: ref<NPCPuppet>, known: ref<TandemNpcKnown>, watched: array<ref<GameObject>>) -> Void {
    if known.attitudesSaid && now >= known.attitudesAt && now - known.attitudesAt < 0.1 {
      return;
    }
    known.attitudesAt = now;
    let towards: array<Int32>;
    for v in watched {
      ArrayPush(towards, IsDefined(v) ? EnumInt(GameObject.GetAttitudeTowards(npc, v)) : -1);
    }
    let mask = TandemNpcRules.AttitudeMask(towards);
    if known.attitudesSaid && mask == known.attitudes {
      return;
    }
    if known.attitudesSaid {
      TandemNative.LogDebug(s"attitudes: our npc \(known.npc) now \(mask) to the Vs (2 bits per player; was \(known.attitudes))");
    }
    known.attitudes = mask;
    known.attitudesSaid = true;
    TandemFight.SendNpcAttitude(known.npc, mask);
  }

  // Any game that shows proxies: each proxy's attitude to each V here (ours,
  // a puppet) as its owner's NPC has it, when its owner's word changes, four
  // times a second. One call sets the pair both ways, so the V's side
  // follows (research engine/npcs.md §13.17). What our game changed since
  // the owner's last word stays (Shots.reds: its shot at us).
  public func Mirror(now: Float, npcs: ref<TandemNpcs>, you: Uint32) -> Void {
    if !IsDefined(npcs) || you == 0u || (now >= this.m_mirroredAt && now - this.m_mirroredAt < 0.25) {
      return;
    }
    this.m_mirroredAt = now;
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    // Each V here by player (index i: player i + 1), and which are here.
    let vs: array<ref<AttitudeAgent>>;
    let present = 0;
    let bit = 1;
    let p = 1u;
    while p <= 8u {
      let v = p == you ? player : TandemNpcs.PuppetOf(this.m_game, p);
      let agent = IsDefined(v) ? v.GetAttitudeAgent() : null;
      ArrayPush(vs, agent);
      if IsDefined(agent) {
        present += bit;
      }
      bit *= 2;
      p += 1u;
    }
    for proxy in npcs.Proxies() {
      let body = npcs.ProxyBody(proxy.id) as NPCPuppet;
      let agent = IsDefined(body) && !proxy.dead ? body.GetAttitudeAgent() : null;
      if IsDefined(agent) {
        this.MirrorOne(proxy, agent, vs, present, you);
      }
    }
  }

  private func MirrorOne(proxy: ref<TandemNpcProxy>, agent: ref<AttitudeAgent>, vs: array<ref<AttitudeAgent>>, present: Int32, you: Uint32) -> Void {
    let said = TandemFight.NpcAttitudes(proxy.npc);
    let before = proxy.attitudesSet ? proxy.attitudes : -1;
    let i = 0;
    while i < ArraySize(vs) {
      let theirs = vs[i];
      let player = Cast<Uint32>(i + 1);
      if IsDefined(theirs) {
        let set = TandemNpcRules.MirrorAttitude(said, before, player, EnumInt(agent.GetAttitudeTowards(theirs)));
        if set >= 0 {
          agent.SetAttitudeTowards(theirs, IntEnum<EAIAttitude>(set));
          TandemNative.LogDebug(s"attitudes: proxy \(proxy.npc) to \(player == you ? "our V" : s"player \(player)") \(set) (its owner's word)");
        }
      }
      i += 1;
    }
    proxy.attitudes = TandemNpcRules.MirrorApplied(said, before, present);
    proxy.attitudesSet = true;
  }

  // (test, pair-npc-attitude) "npc attitude hostile|neutral [N]": NPC N we
  // run, else the test NPC NearestOurs picks, turned on the first puppet's
  // player's V the game's own way
  // (AIActionHelper.TryChangingAttitudeToHostile: its whole agent group on
  // the target's) and set on it, or calmed (GameObject.ChangeAttitudeToNeutral); "npc
  // attitude provoke N": NPC N on our own V, who it fights at once; "npc
  // attitude target": the NPC it would pick, untouched; "npc attitude
  // report": each proxy within 30 m, its attitude to our V and its owner's
  // word.
  public func Command(command: String, system: ref<TandemSystem>) -> Void {
    let player = GetPlayer(this.m_game);
    let npcs = system.NpcsSync();
    if !IsDefined(player) || !IsDefined(npcs) {
      TandemNative.Log("npc attitude: not in a session");
      return;
    }
    if Equals(command, "npc attitude report") {
      let shown = 0;
      for proxy in npcs.Proxies() {
        let body = npcs.ProxyBody(proxy.id) as NPCPuppet;
        if IsDefined(body) && Vector4.Distance(body.GetWorldPosition(), player.GetWorldPosition()) < 30.0 {
          let said = TandemNpcRules.AttitudeOf(TandemFight.NpcAttitudes(proxy.npc), system.m_you);
          TandemNative.Log(s"npc attitude: proxy \(proxy.npc) to our V \(EnumInt(GameObject.GetAttitudeTowards(body, player))) (its owner's word \(said))");
          shown += 1;
        }
      }
      TandemNative.Log(s"npc attitude report: \(shown) proxies within 30 m");
      return;
    }
    let hostile = StrBeginsWith(command, "npc attitude hostile");
    let named = Cast<Uint32>(StringToInt(StrAfterFirst(StrAfterFirst(command, "attitude "), " "), 0));
    let puppet = ArraySize(system.m_puppets) > 0 ? system.m_puppets[0] : null;
    let body = IsDefined(puppet) ? GameInstance.GetDynamicEntitySystem().GetEntity(puppet.id) as GameObject : null;
    let target = named != 0u && npcs.Owns(named) ? GameInstance.FindEntityByID(this.m_game, npcs.EntityOfNpc(named)) as NPCPuppet : this.NearestOurs(body, npcs);
    if !IsDefined(target) || !IsDefined(body) {
      let known = npcs.Known();
      TandemNative.Log(s"npc attitude: no NPC of ours near a puppet (puppet \(IsDefined(body)), \(ArraySize(known)) NPC(s) we run, named \(named))");
      return;
    }
    if Equals(command, "npc attitude target") {
      TandemNative.Log(s"npc attitude: target npc \(npcs.NpcOfEntity(target.GetEntityID())) \(TandemNames.Of(target.GetRecordID())) \(Vector4.Distance(target.GetWorldPosition(), body.GetWorldPosition())) m from player \(puppet.player)'s puppet");
      return;
    }
    if StrBeginsWith(command, "npc attitude provoke") {
      let turned = AIActionHelper.TryChangingAttitudeToHostile(target, player);
      TargetTrackingExtension.InjectThreat(target, player);
      TandemNative.Log(s"npc attitude: our npc \(npcs.NpcOfEntity(target.GetEntityID())) provoked by our V: \(EnumInt(GameObject.GetAttitudeTowards(target, player))) (turned \(turned))");
      return;
    }
    let how = "neutral";
    if hostile {
      how = AIActionHelper.TryChangingAttitudeToHostile(target, body) ? "the game's own way" : "per agent";
      GameObject.ChangeAttitudeToHostile(target, body);
      // And at it, as one it provoked is: hostile is not seen, and one that
      // never noticed that V fought nobody (pair-npc-attitude, 2026-12-25).
      TargetTrackingExtension.InjectThreat(target, body);
    } else {
      GameObject.ChangeAttitudeToNeutral(target, body);
    }
    TandemNative.Log(s"npc attitude: our npc \(npcs.NpcOfEntity(target.GetEntityID())) \(TandemNames.Of(target.GetRecordID())) to player \(puppet.player): \(EnumInt(GameObject.GetAttitudeTowards(target, body))) (\(how)), to our V \(EnumInt(GameObject.GetAttitudeTowards(target, player)))");
  }

  // The test NPC ("npc spawn", "npc hostile") we run nearest a puppet,
  // alive, within 30 m. Read from the NPCs we run, not the targeting
  // system's: asked around a puppet (GetNPCsAroundObject) it listed none
  // while our hooligan stood within 13 m of it, shared for 5 s
  // (pair-npc-attitude, 2026-12-06).
  private func NearestOurs(body: ref<GameObject>, npcs: ref<TandemNpcs>) -> ref<NPCPuppet> {
    if !IsDefined(body) {
      return null;
    }
    let tests = GameInstance.GetDynamicEntitySystem().GetTaggedIDs(n"Tandem.Test");
    let here = body.GetWorldPosition();
    let best: ref<NPCPuppet>;
    let bestDistance = 30.0;
    let known = npcs.Known();
    for one in known {
      let npc = GameInstance.FindEntityByID(this.m_game, one.id) as NPCPuppet;
      let distance = IsDefined(npc) ? Vector4.Distance(npc.GetWorldPosition(), here) : bestDistance;
      if distance < bestDistance && !one.dead && !npc.IsDead() && ArrayContains(tests, one.id) {
        best = npc;
        bestDistance = distance;
      }
    }
    return best;
  }
}
