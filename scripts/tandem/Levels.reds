// Levels (docs/architecture/progression.md). Each V keeps its own level; the
// enemies the host runs are scaled to the mean of the levels of the players
// in the session instead of the host's (decided 2026-11-18).
//
// Every game tells the host its V's level (PlayerLevel). The host's endpoint
// works out the mean (SessionLevel, to everyone). The host's game moves each
// NPC it shares from "scaled to the host" to "scaled to the session" with the
// game's own tools: the NPC's content assignment holds the curve that turns a
// player level into its level (the journal reads it the same way,
// final.reds:357928), and its PowerLevel takes one additive stat modifier for
// the difference (what the game's own ScaleNPCsToPlayerLevel does,
// final.reds:82742). Health, armour and damage follow the stat. The modifier
// is a plain AddModifier: never saved (the saved kind is AddSavedModifier).
// An NPC of a constant level, or with no content assignment, keeps its level.
//
// The host then says each NPC's level (NpcLevel) and every guest gives the
// proxy the same, so a hit is computed against the same health and armour on
// both games and an NPC's skill XP is worth the same to everyone. The level
// is not all of an NPC's health: the engine gives each body a rarity of its
// own (a proxy's is not its owner's NPC's), whose modifiers scale it (research
// engine/combat.md §13.223). So the owner also says its NPC's maximum health
// before enemy scaling, and the proxy carries one Health multiplier that
// makes its own the same (progress::ProxyHealthFit). The rarity itself is
// read by the damage a V's hit computes (a boss's or an elite's bonus, the
// share of health some attacks take) and by IsBoss: the owner says it
// (NpcRarity) with the two defences it scales that a hit reads, HitShapeArmor
// over Armor and DamageReductionExplosion; the proxy's body is given the
// rarity (TandemNative.SetNpcRarity: the engine's own modifiers when the body
// had none) and one modifier for each defence (progress::ProxyStatFit). All
// are read again every second: what the engine changes on a body later is
// said too (progression.md, "A proxy's rarity"). A guest
// that owns NPCs (regions.md) does the same for them: its own NPCs are
// scaled from its V's level to the session's, their levels said, and every
// game linked with it gives its proxies the same (the owner's word, wherever
// the owner is).

public class TandemLevels {
  private let m_game: GameInstance;
  // Our V's level as last told to the host (0: not yet), and when.
  private let m_sent: Int32;
  private let m_sentAt: Float;
  private let m_lastOwn: Float;
  // The session's level and how many players it is the mean of (0: not told).
  private let m_session: Int32;
  private let m_players: Int32;
  // Host: moved on whenever the answer may change (the session's level, our
  // own): each NPC is worked out again once (TandemNpcKnown.levelGen).
  private let m_gen: Int32;
  private let m_own: Float;
  private let m_max: Float;
  // Host: the modifiers on now, and what was decided for the NPCs seen.
  private let m_on: Int32;
  private let m_scaled: Int32;
  private let m_fixed: Int32;
  private let m_unassigned: Int32;
  // Each shown NPC's level and maximum health (0: not said) as its owner
  // said (kept for a proxy not there yet).
  private let m_npcs: array<Uint32>;
  private let m_npcLevels: array<Float>;
  private let m_npcHealths: array<Float>;
  // ...and its rarity (-1: not said), HitShapeArmor over Armor and
  // DamageReductionExplosion.
  private let m_npcRarities: array<Int32>;
  private let m_npcArmorShares: array<Float>;
  private let m_npcBlasts: array<Float>;

  public func Start(game: GameInstance) -> Void {
    this.m_game = game;
    this.m_gen = 1;
    this.m_max = 0.0;
  }

  public static func LevelOf(game: GameInstance, id: EntityID) -> Float {
    return GameInstance.GetStatsSystem(game).GetStatValue(Cast<StatsObjectID>(id), gamedataStatType.PowerLevel);
  }

  // test reset: our V's level said and sent again.
  public func ResayForTests() -> Void {
    this.m_sent = 0;
  }

  // Our V's level, to the host: when it changes, at each session's start,
  // and every half minute (a repeat changes nothing there).
  public func Tick(now: Float) -> Void {
    if now - this.m_lastOwn < 1.0 {
      return;
    }
    this.m_lastOwn = now;
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    let own = TandemLevels.LevelOf(this.m_game, player.GetEntityID());
    let level = RoundF(own);
    if level < 1 {
      return;
    }
    if AbsF(own - this.m_own) >= 0.01 {
      this.m_own = own;
      this.m_gen += 1;
    }
    if level != this.m_sent || now - this.m_sentAt >= 30.0 {
      if level != this.m_sent {
        TandemNative.Log(s"levels: our V is level \(level)");
      }
      this.m_sent = level;
      this.m_sentAt = now;
      TandemProgress.SendOwnLevel(level);
    }
  }

  // The session's level (TandemFightEvent kind 10).
  public func OnSession(level: Int32, players: Int32) -> Void {
    if level == this.m_session && players == this.m_players {
      return;
    }
    this.m_session = level;
    this.m_players = players;
    this.m_gen += 1;
    TandemNative.Log(s"levels: the session's level is \(level) (\(players) players, ours \(this.m_sent))");
    if players > 1 && this.m_sent > 0 && level != this.m_sent {
      TandemCoop.Notice(this.m_game, "Levels-Scaled", s"\(level)");
    }
  }

  public func Session() -> Int32 {
    return this.m_session;
  }

  // ---- the owner (the host, or a guest for its own NPCs) ----

  // One of our NPCs, each round it is shared: scaled to the session's level,
  // and its level told to the games that show it when it is first known or
  // changes.
  // scaled: enemy scaling's Health multiplier on it now (Scaling.reds).
  public func Host(known: ref<TandemNpcKnown>, npc: ref<ScriptedPuppet>, scaled: Float, now: Float) -> Void {
    if known.levelGen != this.m_gen {
      known.levelGen = this.m_gen;
      this.Scale(known, npc);
    }
    if now - known.levelAt >= 1.0 || known.levelAt <= 0.0 {
      known.levelAt = now;
      this.Say(known, npc, scaled);
      this.SayRarity(known, npc);
    }
  }

  // Its level as the session's moves it (Host, once a round of the
  // session's level).
  private func Scale(known: ref<TandemNpcKnown>, npc: ref<ScriptedPuppet>) -> Void {
    let stats = GameInstance.GetStatsSystem(this.m_game);
    let id = Cast<StatsObjectID>(npc.GetEntityID());
    let level = stats.GetStatValue(id, gamedataStatType.PowerLevel);
    // Alone, or not told yet: as our game made it.
    let session: Float = this.m_players > 1 ? Cast<Float>(this.m_session) : 0.0;
    let atHost: Float = -1.0;
    let atSession: Float = -1.0;
    let fixed = true;
    let kind = 0;
    let record = TweakDBInterface.GetCharacterRecord(npc.GetRecordID());
    let assignment: wref<ContentAssignment_Record>;
    if IsDefined(record) {
      assignment = record.ContentAssignment();
    }
    if IsDefined(assignment) {
      let curve = assignment.PowerLevelMod() as CurveStatModifier_Record;
      if IsDefined(curve) {
        // The game's own scaling: the level this content gives a player of
        // a given level.
        fixed = false;
        kind = 1;
        if session > 0.0 {
          let data = GameInstance.GetStatsDataSystem(this.m_game);
          atHost = data.GetValueFromCurve(StringToName(curve.Id()), this.m_own, StringToName(curve.Column()));
          atSession = data.GetValueFromCurve(StringToName(curve.Id()), session, StringToName(curve.Column()));
        }
      } else {
        kind = 2;
      }
    }
    if !known.levelSeen {
      known.levelSeen = true;
      if kind == 1 {
        this.m_scaled += 1;
      } else if kind == 2 {
        this.m_fixed += 1;
      } else {
        this.m_unassigned += 1;
      }
    }
    if this.m_max <= 0.0 {
      this.m_max = TweakDBInterface.GetStatRecord(t"BaseStats.PowerLevel").Max();
    }
    let shift = TandemProgress.NpcLevelShift(level, known.levelShift, this.m_own, session, atHost, atSession, fixed, this.m_max);
    let own = level - known.levelShift;
    if AbsF(shift - known.levelShift) >= 0.01 {
      // Its health as a share of what it had: the pool follows the new
      // maximum.
      let pools = GameInstance.GetStatPoolsSystem(this.m_game);
      let health = pools.GetStatPoolValue(id, gamedataStatPoolType.Health, true);
      this.Release(known, npc.GetEntityID());
      if shift != 0.0 {
        let modifier = RPGManager.CreateStatModifier(gamedataStatType.PowerLevel, gameStatModifierType.Additive, shift);
        if stats.AddModifier(id, modifier) {
          known.levelMod = modifier;
          known.levelShift = shift;
          this.m_on += 1;
        }
      }
      if health > 0.0 {
        pools.RequestSettingStatPoolValue(id, gamedataStatPoolType.Health, health, null, true);
      }
      TandemNative.Log(s"levels: npc \(known.npc) \(TandemNames.Of(npc.GetRecordID())) level \(own) -> \(own + known.levelShift) (session \(this.m_session), ours \(this.m_own), curve \(atHost) -> \(atSession))");
    }
  }

  // Its level and maximum health before enemy scaling, as its body has them
  // now, told when either changes (the engine sets a body's after it spawns
  // too).
  private func Say(known: ref<TandemNpcKnown>, npc: ref<ScriptedPuppet>, scaled: Float) -> Void {
    let stats = GameInstance.GetStatsSystem(this.m_game);
    let id = Cast<StatsObjectID>(npc.GetEntityID());
    let level = stats.GetStatValue(id, gamedataStatType.PowerLevel);
    let health = stats.GetStatValue(id, gamedataStatType.Health) / MaxF(scaled, 0.01);
    if AbsF(level - known.levelSent) < 0.01 && AbsF(health - known.healthSent) <= 0.005 * MaxF(health, 1.0) {
      return;
    }
    known.levelSent = level;
    known.healthSent = health;
    TandemProgress.SendNpcLevel(known.npc, level, health);
    TandemNative.LogDebug(s"levels: npc \(known.npc) \(TandemNames.Of(npc.GetRecordID())) said at level \(level), health \(health) (rarity \(EnumInt(npc.GetNPCRarity())))");
  }

  // Its rarity and the two defences it scales that a hit reads, as its body
  // has them now, told when any changes (Say's round).
  private func SayRarity(known: ref<TandemNpcKnown>, npc: ref<ScriptedPuppet>) -> Void {
    let stats = GameInstance.GetStatsSystem(this.m_game);
    let id = Cast<StatsObjectID>(npc.GetEntityID());
    let rarity = EnumInt(npc.GetNPCRarity());
    let armor = stats.GetStatValue(id, gamedataStatType.Armor);
    let share = armor > 0.0 ? stats.GetStatValue(id, gamedataStatType.HitShapeArmor) / armor : 0.0;
    let blast = stats.GetStatValue(id, gamedataStatType.DamageReductionExplosion);
    if rarity + 1 == known.raritySent && AbsF(share - known.armorShareSent) < 0.001 && AbsF(blast - known.blastSent) < 0.001 {
      return;
    }
    known.raritySent = rarity + 1;
    known.armorShareSent = share;
    known.blastSent = blast;
    TandemProgress.SendNpcRarity(known.npc, rarity, share, blast);
    TandemNative.LogDebug(s"levels: npc \(known.npc) \(TandemNames.Of(npc.GetRecordID())) said of rarity \(rarity), hit-shape armour x\(share), blast reduction \(blast)");
  }

  // Our modifier off an NPC (it is no longer shared, or the session is over).
  public func Release(known: ref<TandemNpcKnown>, id: EntityID) -> Void {
    if IsDefined(known.levelMod) {
      GameInstance.GetStatsSystem(this.m_game).RemoveModifier(Cast<StatsObjectID>(id), known.levelMod);
      this.m_on -= 1;
    }
    known.levelMod = null;
    known.levelShift = 0.0;
  }

  // A body changes hands (a hand-over, an owner lost): the level modifier
  // on it goes with it, from what we know of it to its proxy or back, so
  // its level is never shifted twice (Levels.Host and Proxy subtract the
  // shift they carry).
  public func ToProxy(known: ref<TandemNpcKnown>, proxy: ref<TandemNpcProxy>) -> Void {
    if IsDefined(known.levelMod) {
      this.m_on -= 1;
    }
    proxy.levelMod = known.levelMod;
    proxy.levelShift = known.levelShift;
    known.levelMod = null;
    known.levelShift = 0.0;
  }

  // (Its health multiplier comes off: ours now, it has its own again.)
  public func FromProxy(proxy: ref<TandemNpcProxy>, known: ref<TandemNpcKnown>) -> Void {
    this.Unfit(proxy, known.id);
    if IsDefined(proxy.levelMod) {
      this.m_on += 1;
    }
    known.levelMod = proxy.levelMod;
    known.levelShift = proxy.levelShift;
    proxy.levelMod = null;
    proxy.levelShift = 0.0;
  }

  // A proxy's modifier off its body (the session over: a body of our own
  // game's back to its own level).
  public func ReleaseProxy(proxy: ref<TandemNpcProxy>, id: EntityID) -> Void {
    if IsDefined(proxy.levelMod) {
      GameInstance.GetStatsSystem(this.m_game).RemoveModifier(Cast<StatsObjectID>(id), proxy.levelMod);
    }
    proxy.levelMod = null;
    proxy.levelShift = 0.0;
    this.Unfit(proxy, id);
  }

  // ---- our proxies ----

  // Its owner's level and maximum health for one of its NPCs
  // (TandemFightEvent kind 11).
  public func OnNpc(npc: Uint32, level: Float, health: Float) -> Void {
    let i = 0;
    while i < ArraySize(this.m_npcs) {
      if this.m_npcs[i] == npc {
        this.m_npcLevels[i] = level;
        this.m_npcHealths[i] = health;
        return;
      }
      i += 1;
    }
    this.Add(npc);
    let last = ArraySize(this.m_npcs) - 1;
    this.m_npcLevels[last] = level;
    this.m_npcHealths[last] = health;
  }

  // Its owner's rarity and defences for one of its NPCs (TandemFightEvent
  // kind 18): kept beside its level.
  public func OnRarity(npc: Uint32, rarity: Int32, armorShare: Float, blast: Float) -> Void {
    let i = this.IndexOf(npc);
    if i < 0 {
      this.Add(npc);
      i = ArraySize(this.m_npcs) - 1;
    }
    this.m_npcRarities[i] = rarity;
    this.m_npcArmorShares[i] = armorShare;
    this.m_npcBlasts[i] = blast;
  }

  // A row for an NPC: nothing said yet.
  private func Add(npc: Uint32) -> Void {
    ArrayPush(this.m_npcs, npc);
    ArrayPush(this.m_npcLevels, 0.0);
    ArrayPush(this.m_npcHealths, 0.0);
    ArrayPush(this.m_npcRarities, -1);
    ArrayPush(this.m_npcArmorShares, 0.0);
    ArrayPush(this.m_npcBlasts, 0.0);
  }

  private func IndexOf(npc: Uint32) -> Int32 {
    let i = 0;
    while i < ArraySize(this.m_npcs) {
      if this.m_npcs[i] == npc {
        return i;
      }
      i += 1;
    }
    return -1;
  }

  // A proxy's row: the one it had last while it still is its own, else
  // looked up (three walks of every row a proxy, each second: a third of the
  // once-a-second frame at 110 proxies, info-c 2026-12-26).
  private func RowOf(proxy: ref<TandemNpcProxy>) -> Int32 {
    let row = proxy.levelRow;
    if row < 0 || row >= ArraySize(this.m_npcs) || this.m_npcs[row] != proxy.npc {
      row = this.IndexOf(proxy.npc);
      proxy.levelRow = row;
    }
    return row;
  }

  public func Forget(npc: Uint32) -> Void {
    let i = 0;
    while i < ArraySize(this.m_npcs) {
      if this.m_npcs[i] == npc {
        ArrayErase(this.m_npcs, i);
        ArrayErase(this.m_npcLevels, i);
        ArrayErase(this.m_npcHealths, i);
        ArrayErase(this.m_npcRarities, i);
        ArrayErase(this.m_npcArmorShares, i);
        ArrayErase(this.m_npcBlasts, i);
        return;
      }
      i += 1;
    }
  }

  // A proxy, once its body exists, whenever its owner's word on it changes
  // and every second: the owner's NPC's rarity and the defences it scales,
  // then the same power level, then the same maximum health. scaled: enemy
  // scaling's Health multiplier on it now. True when it changed something
  // (its health share is put back).
  public func Proxy(proxy: ref<TandemNpcProxy>, body: ref<ScriptedPuppet>, scaled: Float) -> Bool {
    if proxy.dead {
      return false;
    }
    let row = this.RowOf(proxy);
    let rarity = this.ProxyRarity(proxy, body, row);
    let wanted = row < 0 ? 0.0 : this.m_npcLevels[row];
    if wanted <= 0.0 {
      return rarity;
    }
    let moved = this.ProxyLevel(proxy, body, wanted);
    let fitted = this.FitHealth(proxy, body, scaled, this.m_npcHealths[row]);
    return rarity || moved || fitted;
  }

  // Its owner's NPC's rarity on the proxy's body, then its two defences.
  private func ProxyRarity(proxy: ref<TandemNpcProxy>, body: ref<ScriptedPuppet>, i: Int32) -> Bool {
    if i < 0 || this.m_npcRarities[i] < 0 {
      return false;
    }
    let was = EnumInt(body.GetNPCRarity());
    let done = TandemNative.SetNpcRarity(body, this.m_npcRarities[i]);
    if done > 0 {
      TandemNative.LogDebug(s"levels: proxy \(proxy.npc) rarity \(was) -> \(this.m_npcRarities[i]) (its owner's)\(done == 2 ? ", its modifiers put on" : "")");
    }
    let armor = this.FitArmor(proxy, body, this.m_npcArmorShares[i]);
    let blast = this.FitBlast(proxy, body, this.m_npcBlasts[i]);
    return done > 0 || armor || blast;
  }

  // HitShapeArmor over Armor as its owner's NPC's: one combined modifier
  // (HitShapeArmor + Armor x fit), as the rarities' own.
  private func FitArmor(proxy: ref<TandemNpcProxy>, body: ref<ScriptedPuppet>, owner: Float) -> Bool {
    let stats = GameInstance.GetStatsSystem(this.m_game);
    let id = Cast<StatsObjectID>(body.GetEntityID());
    let armor = stats.GetStatValue(id, gamedataStatType.Armor);
    if armor <= 0.0 {
      return false; // nothing scales: none to fit
    }
    let total = stats.GetStatValue(id, gamedataStatType.HitShapeArmor) / armor;
    let wanted = TandemProgress.ProxyStatFit(owner, total, proxy.armorFit);
    if AbsF(wanted - proxy.armorFit) < 0.0001 {
      return false;
    }
    if IsDefined(proxy.armorMod) {
      stats.RemoveModifier(id, proxy.armorMod);
    }
    proxy.armorMod = null;
    proxy.armorFit = 0.0;
    let modifier = RPGManager.CreateCombinedStatModifier(gamedataStatType.HitShapeArmor, gameStatModifierType.Additive, gamedataStatType.Armor, gameCombinedStatOperation.Multiplication, wanted, gameStatObjectsRelation.Self);
    if AbsF(wanted) >= 0.0001 && stats.AddModifier(id, modifier) {
      proxy.armorMod = modifier;
      proxy.armorFit = wanted;
    }
    TandemNative.LogDebug(s"levels: proxy \(proxy.npc) hit-shape armour x\(total) here, +\(proxy.armorFit) (its owner's x\(owner))");
    return true;
  }

  // DamageReductionExplosion as its owner's NPC's: one additive modifier.
  private func FitBlast(proxy: ref<TandemNpcProxy>, body: ref<ScriptedPuppet>, owner: Float) -> Bool {
    let stats = GameInstance.GetStatsSystem(this.m_game);
    let id = Cast<StatsObjectID>(body.GetEntityID());
    let total = stats.GetStatValue(id, gamedataStatType.DamageReductionExplosion);
    let wanted = TandemProgress.ProxyStatFit(owner, total, proxy.blastFit);
    if AbsF(wanted - proxy.blastFit) < 0.0001 {
      return false;
    }
    if IsDefined(proxy.blastMod) {
      stats.RemoveModifier(id, proxy.blastMod);
    }
    proxy.blastMod = null;
    proxy.blastFit = 0.0;
    let modifier = RPGManager.CreateStatModifier(gamedataStatType.DamageReductionExplosion, gameStatModifierType.Additive, wanted);
    if AbsF(wanted) >= 0.0001 && stats.AddModifier(id, modifier) {
      proxy.blastMod = modifier;
      proxy.blastFit = wanted;
    }
    TandemNative.LogDebug(s"levels: proxy \(proxy.npc) blast reduction \(total) here, +\(proxy.blastFit) (its owner's \(owner))");
    return true;
  }

  private func ProxyLevel(proxy: ref<TandemNpcProxy>, body: ref<ScriptedPuppet>, wanted: Float) -> Bool {
    let stats = GameInstance.GetStatsSystem(this.m_game);
    let id = Cast<StatsObjectID>(body.GetEntityID());
    let level = stats.GetStatValue(id, gamedataStatType.PowerLevel);
    let shift = TandemProgress.ProxyLevelShift(level, proxy.levelShift, wanted);
    if AbsF(shift - proxy.levelShift) < 0.01 {
      return false;
    }
    if IsDefined(proxy.levelMod) {
      stats.RemoveModifier(id, proxy.levelMod);
    }
    proxy.levelMod = null;
    let own = level - proxy.levelShift;
    proxy.levelShift = 0.0;
    if shift != 0.0 {
      let modifier = RPGManager.CreateStatModifier(gamedataStatType.PowerLevel, gameStatModifierType.Additive, shift);
      if stats.AddModifier(id, modifier) {
        proxy.levelMod = modifier;
        proxy.levelShift = shift;
      }
    }
    TandemNative.Log(s"levels: proxy \(proxy.npc) level \(own) -> \(own + proxy.levelShift) (its owner's \(wanted))");
    return true;
  }

  // Its owner's NPC's maximum health on the proxy: one Health multiplier for
  // what its own body's rarity (or anything else of this game's) made
  // different at the same level.
  private func FitHealth(proxy: ref<TandemNpcProxy>, body: ref<ScriptedPuppet>, scaled: Float, owner: Float) -> Bool {
    let stats = GameInstance.GetStatsSystem(this.m_game);
    let id = Cast<StatsObjectID>(body.GetEntityID());
    let fit = proxy.healthFit > 0.0 ? proxy.healthFit : 1.0;
    let health = stats.GetStatValue(id, gamedataStatType.Health);
    let wanted = TandemProgress.ProxyHealthFit(owner, health, MaxF(scaled, 0.01), fit);
    if AbsF(wanted - fit) < 0.0001 {
      return false;
    }
    let pools = GameInstance.GetStatPoolsSystem(this.m_game);
    let share = pools.GetStatPoolValue(id, gamedataStatPoolType.Health, true);
    this.UnfitHealth(proxy, body.GetEntityID());
    if AbsF(wanted - 1.0) >= 0.0001 {
      let modifier = RPGManager.CreateStatModifier(gamedataStatType.Health, gameStatModifierType.Multiplier, wanted);
      if stats.AddModifier(id, modifier) {
        proxy.healthMod = modifier;
        proxy.healthFit = wanted;
      }
    }
    if share > 0.0 {
      pools.RequestSettingStatPoolValue(id, gamedataStatPoolType.Health, share, null, true);
    }
    TandemNative.LogDebug(s"levels: proxy \(proxy.npc) health x\(proxy.healthFit) (\(health / (MaxF(scaled, 0.01) * fit)) here, rarity \(EnumInt(body.GetNPCRarity())); its owner's \(owner))");
    return true;
  }

  // Our health and defence modifiers off a proxy's body (the body is ours
  // now, or the session is over), its share of health kept.
  public func Unfit(proxy: ref<TandemNpcProxy>, id: EntityID) -> Void {
    this.UnfitHealth(proxy, id);
    this.UnfitDefences(proxy, id);
  }

  // Our health multiplier alone (FitHealth swaps it).
  private func UnfitHealth(proxy: ref<TandemNpcProxy>, id: EntityID) -> Void {
    if IsDefined(proxy.healthMod) {
      let stats = Cast<StatsObjectID>(id);
      let pools = GameInstance.GetStatPoolsSystem(this.m_game);
      let share = pools.GetStatPoolValue(stats, gamedataStatPoolType.Health, true);
      GameInstance.GetStatsSystem(this.m_game).RemoveModifier(stats, proxy.healthMod);
      if share > 0.0 {
        pools.RequestSettingStatPoolValue(stats, gamedataStatPoolType.Health, share, null, true);
      }
    }
    proxy.healthMod = null;
    proxy.healthFit = 1.0;
  }

  // Our defence modifiers off a proxy's body (Unfit's cases).
  private func UnfitDefences(proxy: ref<TandemNpcProxy>, id: EntityID) -> Void {
    let stats = GameInstance.GetStatsSystem(this.m_game);
    if IsDefined(proxy.armorMod) {
      stats.RemoveModifier(Cast<StatsObjectID>(id), proxy.armorMod);
    }
    if IsDefined(proxy.blastMod) {
      stats.RemoveModifier(Cast<StatsObjectID>(id), proxy.blastMod);
    }
    proxy.armorMod = null;
    proxy.armorFit = 0.0;
    proxy.blastMod = null;
    proxy.blastFit = 0.0;
  }

  // ---- both ----

  // The session is over: nothing of it is told again, and the host's NPCs
  // are theirs again (TandemNpcs.End releases each one first).
  public func End() -> Void {
    this.m_sent = 0;
    this.m_session = 0;
    this.m_players = 0;
    this.m_gen += 1;
    ArrayClear(this.m_npcs);
    ArrayClear(this.m_npcLevels);
    ArrayClear(this.m_npcHealths);
    ArrayClear(this.m_npcRarities);
    ArrayClear(this.m_npcArmorShares);
    ArrayClear(this.m_npcBlasts);
  }

  // Modifiers on our own NPCs now (0 once a session is over).
  public func On() -> Int32 {
    return this.m_on;
  }

  public func Report() -> String {
    return s"levels: ours \(this.m_sent), session \(this.m_session) (\(this.m_players) players), \(this.m_on) NPCs moved; seen \(this.m_scaled) scaled by a curve, \(this.m_fixed) of a constant level, \(this.m_unassigned) with no content assignment; \(ArraySize(this.m_npcs)) owners' levels known";
  }
}
