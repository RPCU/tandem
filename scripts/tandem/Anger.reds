// Whom a provoked gang fights (npcs.md, "Whom a provoked gang fights"; the
// user, 2026-12-24): a neutral NPC that one V turned on itself, by what it
// did, turns on every V close to that fight too, whichever V did it and
// whichever game runs the NPC; on no V far away. Decided on the game that
// runs the NPC (core npcs::AngerFor), our V and the puppets alike; its word
// on each V (NpcAttitude) carries it to the others.
//
// A deed is what the game itself takes for one, both told by hooks:
// AIActionHelper.TryChangingAttitudeToHostile (a hit, a shot heard, a body
// found, a squad mate's fight: the NPC's whole attitude group turns on that
// V's), and a security zone turned on who crossed it. A quest that turns its
// people on V is no deed: its word goes to every V as before
// (Attitudes.reds, CopyAgents), wherever they are, and so does all that a
// quest's NPC does (TandemLedger.QuestNpc).
//
// Drawn in is hostile, not seen: no threat is given, the NPC has to find
// that V itself. Let go of once the NPC has calmed, or that V got away from
// it; one who hits the gang meanwhile has a deed of its own, and stays its
// enemy as in single player. The police are each V's own heat (Police.reds).
// A copy's own reaction is no deed, and turns nobody: the game that runs that
// NPC says whom it fights (copies just come, their brains not off yet, turned
// on both Vs beside a fight, their NPCs neutral all along; the first call
// turns the whole group on that V, those we run too: round-1, 2026-12-24).

// An attitude group turned by one player's deed. `table`: the group table
// itself changed (a zone set to change it for good), which every NPC of the
// group reads.
public class TandemDeed {
  public let group: CName;
  public let player: Uint32;
  public let table: Bool;
}

// One NPC turned by us on a V that did nothing.
public class TandemDrawn {
  public let npc: EntityID;
  public let body: EntityID;
  public let player: Uint32;
  public let since: Float;
  public let seenAt: Float;
}

// When an NPC around was last seen fighting.
public class TandemFought {
  public let npc: EntityID;
  public let at: Float;
}

public class TandemAnger {
  private let m_game: GameInstance;
  private let m_deeds: array<ref<TandemDeed>>;
  private let m_drawn: array<ref<TandemDrawn>>;
  private let m_fought: array<ref<TandemFought>>;

  public func Start(game: GameInstance) -> Void {
    this.m_game = game;
    TandemStreaming.TakePoints(TandemPointKind.Anger());
  }

  public static func Of(game: GameInstance) -> ref<TandemAnger> {
    let system = TandemSystem.Of(game);
    return IsDefined(system) && IsDefined(system.m_attitudes) ? system.m_attitudes.Anger() : null;
  }

  // The deeds the hooks queued since the last call. Before anything reads an
  // attitude this tick: the deed and the attitude it set come together.
  public func Take(you: Uint32) -> Void {
    let points = TandemStreaming.TakePoints(TandemPointKind.Anger());
    for point in points {
      this.Heard(point, you);
    }
  }

  // One deed queued: `entity` an NPC that turned on `other` (a zone: both the
  // V that set it off).
  public func Heard(point: TandemStreamedPoint, you: Uint32) -> Void {
    let player = this.PlayerOf(point.other, you);
    if player == 0u || !IsNameValid(point.name) || Equals(point.name, n"police") {
      return;
    }
    if point.entity != point.other {
      let npc = GameInstance.FindEntityByID(this.m_game, point.entity) as ScriptedPuppet;
      let who = GameInstance.FindEntityByID(this.m_game, point.other) as GameObject;
      if IsDefined(npc) && (npc.IsPrevention() || TandemAnger.CopysOwn(npc, who)) {
        return;
      }
    }
    this.Note(point.name, player, point.value == 1);
  }

  private func PlayerOf(body: EntityID, you: Uint32) -> Uint32 {
    let player = GetPlayer(this.m_game);
    if IsDefined(player) && player.GetEntityID() == body {
      return you;
    }
    let system = TandemSystem.Of(this.m_game);
    return IsDefined(system) ? system.PlayerOfPuppet(body) : 0u;
  }

  public func Note(group: CName, player: Uint32, table: Bool) -> Void {
    let deed = this.DeedOf(group, player);
    if !IsDefined(deed) {
      if ArraySize(this.m_deeds) >= 64 {
        ArrayErase(this.m_deeds, 0);
      }
      deed = new TandemDeed();
      deed.group = group;
      deed.player = player;
      ArrayPush(this.m_deeds, deed);
      TandemNative.Log(s"anger: \(NameToString(group)) turned on player \(player) by what their V did");
    }
    deed.table = deed.table || table;
  }

  private func DeedOf(group: CName, player: Uint32) -> ref<TandemDeed> {
    for deed in this.m_deeds {
      if deed.player == player && Equals(deed.group, group) {
        return deed;
      }
    }
    return null;
  }

  // V's relation to a group, for the puppets to copy: not the one a zone's
  // deed of V's own changed (that is this rule's to share).
  public func Relation(group: CName, you: Uint32, relation: Int32) -> Int32 {
    let deed = this.DeedOf(group, you);
    return relation == 2 && IsDefined(deed) && deed.table ? 1 : relation;
  }

  // An NPC's attitude to our V, for the puppets to copy: neutral still where
  // only a deed (ours, or another V's: drawn in) made it hostile. A group
  // table that says hostile is a quest's or the game's own word: copied.
  public func ToCopy(npc: ref<NPCPuppet>, player: ref<GameObject>, you: Uint32, attitude: Int32) -> Int32 {
    if attitude != 2 {
      return attitude;
    }
    if IsDefined(this.DrawnOf(npc.GetEntityID(), you)) {
      return 1;
    }
    let group = npc.GetAttitudeAgent().GetAttitudeGroup();
    let deed = this.DeedOf(group, you);
    if !IsDefined(deed) || TandemLedger.QuestNpc(npc) {
      return attitude;
    }
    let table = EnumInt(GameInstance.GetAttitudeSystem(this.m_game).GetAttitudeRelation(group, player.GetAttitudeAgent().GetAttitudeGroup()));
    return table == 2 && !deed.table ? attitude : 1;
  }

  // An NPC another game runs, turning here on a V by itself: not when our V hit
  // that copy (then the gang around it, those we run too, turns as in single
  // player). Reads only: called from the hook below.
  public static func CopysOwn(npc: ref<ScriptedPuppet>, target: ref<GameObject>) -> Bool {
    if !TandemNative.IsStarted() || !IsDefined(npc) || !TandemOwn.IsProxy(npc.GetGame(), npc.GetEntityID()) {
      return false;
    }
    let body = npc as NPCPuppet;
    let hit = IsDefined(target) && IsDefined(body) && target.IsPlayer() && TandemPolice.OwnHitAt(body) > 0.0;
    return !hit;
  }

  // Said once a body, for our V alone: a behaviour asks again and again.
  public static func SayRefused(npc: ref<ScriptedPuppet>, target: ref<GameObject>) -> Void {
    if target.IsPlayer() && !npc.m_tandemOwnTurnSaid {
      npc.m_tandemOwnTurnSaid = true;
      TandemNative.LogDebug(s"anger: a copy turned on our V by itself, refused: \(TandemNames.Of(npc.GetRecordID()))");
    }
  }

  // The attitude our V has to copy onto `player`'s puppet (ToCopy) is not
  // to undo what this rule keeps there: that V did it, or was drawn in. An NPC
  // handed to us mid-fight is new to our copying, and lost its culprit so
  // (round-1, 2026-12-24: hostile to player 1 for half a second).
  // A quest's NPC has its own word, for every V (ToCopy).
  public func Keeps(npc: ref<NPCPuppet>, body: ref<GameObject>, attitude: Int32) -> Bool {
    let agent = npc.GetAttitudeAgent();
    if attitude == 2 || !Equals(agent.GetAttitudeTowards(body.GetAttitudeAgent()), EAIAttitude.AIA_Hostile) || TandemLedger.QuestNpc(npc) {
      return false;
    }
    let player = this.PlayerOf(body.GetEntityID(), 0u);
    return player != 0u && (IsDefined(this.DrawnOf(npc.GetEntityID(), player)) || IsDefined(this.DeedOf(agent.GetAttitudeGroup(), player)));
  }

  private func DrawnOf(npc: EntityID, player: Uint32) -> ref<TandemDrawn> {
    for drawn in this.m_drawn {
      if drawn.player == player && drawn.npc == npc {
        return drawn;
      }
    }
    return null;
  }

  // A V is drawn in now: to be let go of, partners here or not.
  public func DrewIn() -> Bool {
    return ArraySize(this.m_drawn) > 0;
  }

  // Each scan (Attitudes.reds, every 2 s): the NPCs we run around the Vs,
  // each against every V here (`players[i]` in `bodies[i]`, ours too).
  public func Step(now: Float, npcs: array<ref<NPCPuppet>>, bodies: array<ref<GameObject>>, players: array<Uint32>, you: Uint32) -> Void {
    if ArraySize(this.m_deeds) == 0 && ArraySize(this.m_drawn) == 0 {
      return;
    }
    this.OwnDeeds(you);
    let looked = npcs;
    this.AddFar(looked);
    for npc in looked {
      let agent = npc.GetAttitudeAgent();
      if IsDefined(agent) && !npc.IsPrevention() && !npc.IsDead() && !TandemLedger.QuestNpc(npc) {
        this.StepOne(now, npc, agent, bodies, players, you);
      }
    }
    this.LetGoUnseen(now);
  }

  // Those that drew a V in and are in no V's range any more: the scan reaches
  // 60 m, as far as the rule holds on, so one who got away was let go of only
  // once out of range for 30 s (round-1, 2026-12-24).
  private func AddFar(out npcs: array<ref<NPCPuppet>>) -> Void {
    for drawn in this.m_drawn {
      let npc = GameInstance.FindEntityByID(this.m_game, drawn.npc) as NPCPuppet;
      if IsDefined(npc) && !ArrayContains(npcs, npc) && !TandemOwn.IsProxy(this.m_game, drawn.npc) {
        ArrayPush(npcs, npc);
      }
    }
  }

  private func StepOne(now: Float, npc: ref<NPCPuppet>, agent: ref<AttitudeAgent>, bodies: array<ref<GameObject>>, players: array<Uint32>, you: Uint32) -> Void {
    let group = agent.GetAttitudeGroup();
    let culprits: array<Vector4>;
    let i = 0;
    while i < ArraySize(bodies) {
      if this.Culprit(npc, agent, group, bodies[i], players[i]) {
        ArrayPush(culprits, bodies[i].GetWorldPosition());
      }
      i += 1;
    }
    let goesOn = this.GoesOn(now, npc);
    i = 0;
    while i < ArraySize(bodies) {
      if !this.Culprit(npc, agent, group, bodies[i], players[i]) {
        this.StepPair(now, npc, agent, bodies[i], players[i], culprits, goesOn, you);
      }
      i += 1;
    }
  }

  // That V turned this NPC on itself: its group by a deed of that V, and
  // not by us. (An old deed against others of the gang does not count: they
  // are neutral to that V.)
  private func Culprit(npc: ref<NPCPuppet>, agent: ref<AttitudeAgent>, group: CName, body: ref<GameObject>, player: Uint32) -> Bool {
    return IsDefined(this.DeedOf(group, player)) && !IsDefined(this.DrawnOf(npc.GetEntityID(), player)) && Equals(agent.GetAttitudeTowards(body.GetAttitudeAgent()), EAIAttitude.AIA_Hostile);
  }

  // One NPC and one V that did nothing to it.
  private func StepPair(now: Float, npc: ref<NPCPuppet>, agent: ref<AttitudeAgent>, body: ref<GameObject>, player: Uint32, culprits: array<Vector4>, goesOn: Bool, you: Uint32) -> Void {
    let theirs = body.GetAttitudeAgent();
    let drawn = this.DrawnOf(npc.GetEntityID(), player);
    let at = body.GetWorldPosition();
    let step = TandemNpcRules.AngerFor(IsDefined(drawn), ArraySize(culprits) > 0, goesOn, EnumInt(agent.GetAttitudeTowards(theirs)), Vector4.Distance(npc.GetWorldPosition(), at), TandemAnger.Nearest(at, culprits));
    if step == 1 && !this.Apart(npc, player, you) {
      agent.SetAttitudeTowards(theirs, EAIAttitude.AIA_Hostile);
      if !IsDefined(drawn) {
        drawn = this.Draw(now, npc.GetEntityID(), body.GetEntityID(), player);
        TandemNative.Log(s"anger: \(TandemNames.Of(npc.GetRecordID())) turns on player \(player) too, close to the fight");
      }
    } else if step == 2 {
      this.LetGo(drawn, agent, theirs, goesOn ? "got away" : "it calmed");
    }
    if IsDefined(drawn) {
      drawn.seenAt = now;
    }
  }

  private func Draw(now: Float, npc: EntityID, body: EntityID, player: Uint32) -> ref<TandemDrawn> {
    let drawn = this.DrawnOf(npc, player);
    if !IsDefined(drawn) {
      drawn = new TandemDrawn();
      drawn.npc = npc;
      drawn.player = player;
      ArrayPush(this.m_drawn, drawn);
    }
    drawn.body = body;
    drawn.since = now;
    drawn.seenAt = now;
    return drawn;
  }

  // (The zone's hook) that zone's group is neutral to that body in a session.
  public static func ZoneNeutral(game: GameInstance, zone: CName, who: wref<GameObject>) -> Bool {
    return TandemNative.IsStarted() && IsDefined(who) && IsDefined(who.GetAttitudeAgent())
      && Equals(GameInstance.GetAttitudeSystem(game).GetAttitudeRelation(zone, who.GetAttitudeAgent().GetAttitudeGroup()), EAIAttitude.AIA_Neutral);
  }

  // The nearest of `places` (none: -1).
  public static func Nearest(at: Vector4, places: array<Vector4>) -> Float {
    let best = -1.0;
    for place in places {
      let metres = Vector4.Distance(at, place);
      if best < 0.0 || metres < best {
        best = metres;
      }
    }
    return best;
  }

  // A fist fight's opponent is its two fighters' alone (Contests.reds).
  private func Apart(npc: ref<NPCPuppet>, player: Uint32, you: Uint32) -> Bool {
    let contests = TandemContests.Of(this.m_game);
    let system = TandemSystem.Of(this.m_game);
    let npcs = IsDefined(system) ? system.NpcsSync() : null;
    return IsDefined(contests) && IsDefined(npcs) && contests.Refuses(npc, npcs.NpcOfEntity(npc.GetEntityID()), player, you);
  }

  private func GoesOn(now: Float, npc: ref<NPCPuppet>) -> Bool {
    let state = npc.GetHighLevelStateFromBlackboard();
    let fights = NPCPuppet.IsInCombat(npc) || Equals(state, gamedataNPCHighLevelState.Combat) || Equals(state, gamedataNPCHighLevelState.Alerted);
    let id = npc.GetEntityID();
    for fought in this.m_fought {
      if fought.npc == id {
        fought.at = fights ? now : fought.at;
        return TandemNpcRules.FightGoesOn(fights, fought.at, now);
      }
    }
    if fights {
      this.Fights(now, id);
    }
    return fights;
  }

  private func Fights(now: Float, npc: EntityID) -> Void {
    for known in this.m_fought {
      if known.npc == npc {
        known.at = now;
        return;
      }
    }
    let fought = new TandemFought();
    fought.npc = npc;
    fought.at = now;
    if ArraySize(this.m_fought) >= 256 {
      ArrayErase(this.m_fought, 0);
    }
    ArrayPush(this.m_fought, fought);
  }

  // A V drawn in that hit one of the gang: the gang's enemy by its own deed
  // from now on.
  private func OwnDeeds(you: Uint32) -> Void {
    if ArraySize(this.m_drawn) == 0 {
      return;
    }
    let system = TandemSystem.Of(this.m_game);
    let npcs = IsDefined(system) ? system.NpcsSync() : null;
    if !IsDefined(npcs) {
      return;
    }
    let known = npcs.Known();
    for one in known {
      this.OwnDeed(one.id, one.lastHitBy, one.lastHitAt);
      this.OwnDeed(one.id, you, one.lastOwnHitAt);
    }
  }

  // `player`'s V last hit that NPC at `at` (none: 0): a deed when it was
  // drawn in by then, not one of an earlier fight.
  public func OwnDeed(npc: EntityID, player: Uint32, at: Float) -> Void {
    let drawn = player != 0u ? this.DrawnOf(npc, player) : null;
    if !IsDefined(drawn) || at <= drawn.since {
      return;
    }
    let body = GameInstance.FindEntityByID(this.m_game, npc) as NPCPuppet;
    if IsDefined(body) && IsDefined(body.GetAttitudeAgent()) {
      let group = body.GetAttitudeAgent().GetAttitudeGroup();
      this.Note(group, player, false);
      this.Keep(group, player);
    }
  }

  // The gang stays hostile to that V: none of it is ours to calm any more.
  private func Keep(group: CName, player: Uint32) -> Void {
    let i = ArraySize(this.m_drawn) - 1;
    while i >= 0 {
      let drawn = this.m_drawn[i];
      let npc = GameInstance.FindEntityByID(this.m_game, drawn.npc) as NPCPuppet;
      if drawn.player == player && (!IsDefined(npc) || !IsDefined(npc.GetAttitudeAgent()) || Equals(npc.GetAttitudeAgent().GetAttitudeGroup(), group)) {
        ArrayErase(this.m_drawn, i);
      }
      i -= 1;
    }
  }

  private func LetGo(drawn: ref<TandemDrawn>, agent: ref<AttitudeAgent>, theirs: ref<AttitudeAgent>, why: String) -> Void {
    if IsDefined(agent) && IsDefined(theirs) && Equals(agent.GetAttitudeTowards(theirs), EAIAttitude.AIA_Hostile) {
      agent.SetAttitudeTowards(theirs, EAIAttitude.AIA_Neutral);
    }
    ArrayRemove(this.m_drawn, drawn);
    TandemNative.Log(s"anger: player \(drawn.player) let go of (\(why))");
  }

  // An NPC of ours given to another game: which of the Vs it is hostile to
  // (`hostile`, index i: player i + 1) were only drawn in, a bit each. They
  // are the new owner's to let go of. The deeds since the last scan first:
  // one drawn in that hit it just now did it.
  public func HandedOut(npc: EntityID, hostile: array<Bool>, you: Uint32) -> Int32 {
    this.Take(you);
    this.OwnDeeds(you);
    let drawnIn: array<Bool>;
    let p = 1u;
    for against in hostile {
      let drawn = this.DrawnOf(npc, p);
      ArrayPush(drawnIn, against && IsDefined(drawn));
      if IsDefined(drawn) {
        ArrayRemove(this.m_drawn, drawn);
      }
      p += 1u;
    }
    return TandemNpcRules.HostileMask(drawnIn);
  }

  // An NPC ours to run from now on, hostile as it came (`vs[i]`: player
  // i + 1's V here): who was drawn in and who did it, as its old owner said
  // (core npcs::AngerHanded). It counts as fighting now: its brain wakes.
  public func HandedIn(now: Float, npc: ref<NPCPuppet>, vs: array<ref<GameObject>>, event: TandemRegionEvent) -> Void {
    let agent = npc.GetAttitudeAgent();
    if !IsDefined(agent) || npc.IsPrevention() || TandemLedger.QuestNpc(npc) {
      return;
    }
    let system = GameInstance.GetAttitudeSystem(this.m_game);
    let group = agent.GetAttitudeGroup();
    let p = 1u;
    for v in vs {
      let theirs = IsDefined(v) ? v.GetAttitudeAgent() : null;
      if IsDefined(theirs) {
        let hostile = Equals(agent.GetAttitudeTowards(theirs), EAIAttitude.AIA_Hostile);
        let step = TandemNpcRules.AngerHanded(hostile, TandemNpcRules.HostileTo(event.hostileTo, p), TandemNpcRules.HostileTo(event.drawnIn, p), (event.flags & 8) != 0, IsDefined(this.DeedOf(group, p)), EnumInt(system.GetAttitudeRelation(group, theirs.GetAttitudeGroup())));
        if step == 1 {
          this.Draw(now, npc.GetEntityID(), v.GetEntityID(), p);
        } else if step == 2 {
          this.Note(group, p, false);
        }
      }
      p += 1u;
    }
    this.Fights(now, npc.GetEntityID());
  }

  // Out of every V's range for 30 s, or gone: let go of too.
  private func LetGoUnseen(now: Float) -> Void {
    let i = ArraySize(this.m_drawn) - 1;
    while i >= 0 {
      let drawn = this.m_drawn[i];
      if now - drawn.seenAt >= 30.0 || now < drawn.seenAt {
        this.LetGoOf(drawn, "out of range");
      }
      i -= 1;
    }
  }

  private func LetGoOf(drawn: ref<TandemDrawn>, why: String) -> Void {
    let npc = GameInstance.FindEntityByID(this.m_game, drawn.npc) as GameObject;
    let body = GameInstance.FindEntityByID(this.m_game, drawn.body) as GameObject;
    let ours = IsDefined(npc) && !TandemOwn.IsProxy(this.m_game, drawn.npc);
    this.LetGo(drawn, ours ? npc.GetAttitudeAgent() : null, IsDefined(body) ? body.GetAttitudeAgent() : null, why);
  }

  // A player gone (its puppet leaves): what its V did goes with it.
  public func Forget(player: Uint32) -> Void {
    let i = ArraySize(this.m_drawn) - 1;
    while i >= 0 {
      if this.m_drawn[i].player == player {
        ArrayErase(this.m_drawn, i);
      }
      i -= 1;
    }
    i = ArraySize(this.m_deeds) - 1;
    while i >= 0 {
      if this.m_deeds[i].player == player {
        ArrayErase(this.m_deeds, i);
      }
      i -= 1;
    }
  }

  // The session is over: our V is no longer anyone's enemy for a partner's
  // deed.
  public func End() -> Void {
    let i = ArraySize(this.m_drawn) - 1;
    while i >= 0 {
      this.LetGoOf(this.m_drawn[i], "the session is over");
      i -= 1;
    }
    ArrayClear(this.m_deeds);
    ArrayClear(this.m_fought);
  }
}

// This copy's own turn on our V was refused, and said (the hook below).
@addField(ScriptedPuppet)
public let m_tandemOwnTurnSaid: Bool;

// An NPC turned on `target` by what it saw, heard or felt of it: the game's
// own way for every deed (a quest's commands set the attitude themselves).
// job thread safe: reads the two attitudes, our proxies (TandemOwn.IsProxy)
// and when our V hit it, calls the wrapped method and queues
// (TandemStreaming.QueuePoint); it writes one flag of that NPC's own body and
// a log line (two at once say it twice, no more); an NPC's behaviour and
// reactions run here, several at once.
@wrapMethod(AIActionHelper)
public final static func TryChangingAttitudeToHostile(owner: ref<ScriptedPuppet>, target: ref<GameObject>) -> Bool {
  let mine = IsDefined(owner) ? owner.GetAttitudeAgent() : null;
  let theirs = IsDefined(target) ? target.GetAttitudeAgent() : null;
  let neutral = TandemNative.IsStarted() && IsDefined(mine) && IsDefined(theirs) && Equals(mine.GetAttitudeTowards(theirs), EAIAttitude.AIA_Neutral);
  if neutral && TandemAnger.CopysOwn(owner, target) {
    TandemAnger.SayRefused(owner, target);
    return false;
  }
  let result = wrappedMethod(owner, target);
  if neutral && result {
    TandemStreaming.QueuePoint(TandemPointKind.Anger(), owner.GetEntityID(), target.GetEntityID(), mine.GetAttitudeGroup(), owner.GetWorldPosition(), 0);
  }
  return result;
}

// A security zone turned on whoever crossed it or set it off: its whole
// group, by the zone's own setting for now or for good. Not a quest's.
// job thread safe: as above; a device's persistent state.
@wrapMethod(SecuritySystemControllerPS)
private final func SetSecuritySystemAttitude(desiredAttitude: EAIAttitude, input: ref<SecuritySystemInput>, opt isComingFromQuest: Bool) -> Void {
  let who = IsDefined(input) ? input.GetWhoBreached() : null;
  let zone = this.GetSecuritySystemAttitudeGroupName();
  let turns = !isComingFromQuest && !this.m_suppressAbilityToModifyAttitude && Equals(desiredAttitude, EAIAttitude.AIA_Hostile) && TandemAnger.ZoneNeutral(this.GetGameInstance(), zone, who);
  wrappedMethod(desiredAttitude, input, isComingFromQuest);
  if turns {
    let forGood = Equals(this.m_attitudeChangeMode, EShouldChangeAttitude.PERSISTENTLY);
    TandemStreaming.QueuePoint(TandemPointKind.Anger(), who.GetEntityID(), who.GetEntityID(), zone, who.GetWorldPosition(), forGood ? 1 : 0);
  }
}
