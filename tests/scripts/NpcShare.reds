
// Share: the NPCs our game runs, said to the others each round (npcs.md).
public abstract class VmStubsNpcShare {
  // core/src/npcs.cpp as is (kMaxShared 160, regions::kShare 100 m,
  // kCorpseRange 120 m, kHealthStep 0.01, kPoiseStep 0.05).
  public static func TandemNpcRules_LedgerOn(hides: Bool, you: Uint32, on: Bool, deathsNear: Int32) -> Bool {
    return hides && you != 0u && on && deathsNear > 0;
  }

  // core/src/combat.cpp as is (kPuppetSightRange 50 m, kPuppetSightStep 25 m).
  public static func TandemCombatRules_PuppetSightTick(alive: Bool, hostileToPuppet: Bool, puppetMetres: Float, ourVMetres: Float) -> Float {
    if !alive || (!hostileToPuppet && !(puppetMetres <= 50.0)) {
      return 0.0;
    }
    let from = ourVMetres >= 0.0 ? MinF(ourVMetres, 100000.0) : 0.0;
    return Cast<Float>(CeilF((from + 25.0) / 25.0)) * 25.0;
  }

  public static func TandemNpcRules_Candidate(count: Int32, riding: Bool, dead: Bool, puppet: Bool, proxy: Bool, body: Bool, hidden: Bool, distance: Float) -> Bool {
    return count < 160 && !riding && !dead && !puppet && !proxy && !body && !hidden && distance <= 100.0;
  }

  public static func TandemNpcRules_AdmitNew(unplaced: Bool, assumeTogether: Bool, covered: Bool, ridesUnshared: Bool, engaged: Bool, vendorBuried: Bool, hides: Bool, twin: Bool, seen: Bool, placed: Bool) -> Int32 {
    if unplaced && !assumeTogether {
      return 0;
    }
    if covered && ridesUnshared {
      return 1;
    }
    if covered && !engaged && !(seen && !placed) {
      return 2;
    }
    if vendorBuried {
      return 3;
    }
    if hides && twin {
      return 4;
    }
    return 5;
  }

  public static func TandemNpcRules_RideOf(mounted: Bool, shared: Bool, held: Bool, keep: Bool, known: Bool, waited: Float) -> Int32 {
    if !mounted || shared {
      return 0;
    }
    if held {
      return 1;
    }
    if keep {
      return 0;
    }
    return known && waited >= 2.0 ? 3 : 2;
  }

  public static func TandemNpcRules_Listed(ours: Bool, count: Int32, riding: Bool, dead: Bool) -> Int32 {
    if !ours || riding || dead {
      return 0;
    }
    return 1 + (count < 160 ? 2 : 0);
  }

  // npcs::Reborn (kRebornJump 200).
  public static func TandemNpcRules_Reborn(sameRecord: Bool, jumped: Float, fixed: Bool) -> Bool {
    return !sameRecord || (!fixed && jumped > 200.0);
  }

  // The budget (kMaxShared 125, kStickMetres 10): TandemVmSetInt("budget",
  // N) sets another.
  public static func TandemNpcRules_MaxShared() -> Int32 {
    let budget = TandemVmGetInt("budget");
    return budget > 0 ? budget : 125;
  }

  public static func TandemNpcRules_ShareKind(candidate: Bool, ours: Bool, dead: Bool, keeps: Bool) -> Int32 {
    if candidate {
      return keeps ? 4 : 1;
    }
    if !ours || dead {
      return 0;
    }
    return keeps ? 3 : 2;
  }

  // The nearer of our V's distance and the nearest other V's (negative:
  // none), one we share kStickMetres nearer.
  public static func BudgetKey(distances: array<Float>, kinds: array<Int32>, others: array<Float>, i: Int32) -> Float {
    let metres = distances[i];
    if i < ArraySize(others) && others[i] >= 0.0 && others[i] < metres {
      metres = others[i];
    }
    return kinds[i] == 2 ? metres - 10.0 : metres;
  }

  public static func TandemNpcRules_Shares(distances: array<Float>, kinds: array<Int32>, budget: Int32, others: array<Float>) -> array<Int32> {
    let out: array<Int32>;
    let room = budget;
    let i = 0;
    while i < ArraySize(kinds) {
      ArrayPush(out, kinds[i] == 4 ? 1 : 0);
      if kinds[i] == 3 || kinds[i] == 4 {
        room -= 1;
      }
      i += 1;
    }
    // Each counted one's place among them, nearest first (stable).
    i = 0;
    while i < ArraySize(kinds) {
      if kinds[i] == 1 || kinds[i] == 2 {
        let key = VmStubsNpcShare.BudgetKey(distances, kinds, others, i);
        let place = 0;
        let j = 0;
        while j < ArraySize(kinds) {
          if kinds[j] == 1 || kinds[j] == 2 {
            let other = VmStubsNpcShare.BudgetKey(distances, kinds, others, j);
            if other < key || (other == key && j < i) {
              place += 1;
            }
          }
          j += 1;
        }
        let fits = place < room;
        if kinds[i] == 1 {
          out[i] = fits ? 1 : 2;
        } else {
          out[i] = fits ? 0 : 3;
        }
      }
      i += 1;
    }
    return out;
  }

  public static func TandemNpcRules_CountOf(values: array<Int32>, value: Int32) -> Int32 {
    let n = 0;
    for v in values {
      if v == value {
        n += 1;
      }
    }
    return n;
  }

  // npcs::IndexIn as a walk: the first of equal entries, -1 none.
  public static func TandemNpcRules_IndexIn(keys: array<Uint64>, table: array<Uint64>) -> array<Int32> {
    let out: array<Int32>;
    for key in keys {
      let found = -1;
      let i = 0;
      while i < ArraySize(table) && found < 0 {
        if table[i] == key {
          found = i;
        }
        i += 1;
      }
      ArrayPush(out, found);
    }
    return out;
  }

  // npcs::ScaleDue and SampleDue with a plain turn ((round + npc) % period;
  // core's mixes the id): an event (new, engaged, hit, the first sample, a
  // settling one) on any round.
  // (Passes when `sliced`: scaled every second, sampled every one, read
  // whole every eighth.)
  public static func TandemNpcRules_ScaleDue(on: Bool, npc: Uint32, round: Int32, scaledAt: Float, hitAt: Float, ownHitAt: Float, detected: Int32, detectedBefore: Int32, sliced: Bool) -> Bool {
    let hit = (hitAt > 0.0 && hitAt >= scaledAt) || (ownHitAt > 0.0 && ownHitAt >= scaledAt);
    return on && (scaledAt <= 0.0 || (detected != 0 && detectedBefore == 0) || hit || (round + Cast<Int32>(npc)) % (sliced ? 2 : 5) == 0);
  }

  public static func TandemNpcRules_SampleDue(npc: Uint32, round: Int32, first: Bool, settling: Bool, sliced: Bool) -> Int32 {
    if !first && (round + Cast<Int32>(npc)) % (sliced ? 8 : 18) == 0 {
      return 2;
    }
    return first || settling || sliced || (round + Cast<Int32>(npc)) % 3 == 0 ? 1 : 0;
  }

  public static func TandemNpcRules_WakeDue(wokeAt: Float, now: Float) -> Bool {
    return wokeAt > 0.0 && now - wokeAt >= 1.5;
  }

  // npcs::SliceTakes, SliceNewPass, SliceUrgent as core has them
  // (kSlicePassS 0.25, kSliceBudgetUs 2500, kSliceFreshPerRound 12).
  public static func TandemNpcRules_SliceTakes(done: Int32, total: Int32, passS: Float, spentUs: Float, roundFrame: Bool) -> Bool {
    if done >= total {
      return false;
    }
    let pace = MinF(MaxF(passS / 0.25, 0.0), 1.0);
    if done < CeilF(Cast<Float>(total) * pace) {
      return true;
    }
    return !roundFrame && spentUs < 2500.0;
  }

  // npcs::RoundTakes (kRoundPassS 0.045, kRoundBudgetUs 2500).
  public static func TandemNpcRules_RoundTakes(done: Int32, total: Int32, sinceS: Float, spentUs: Float) -> Bool {
    if done >= total {
      return false;
    }
    let pace = MinF(MaxF(sinceS / 0.045, 0.0), 1.0);
    if done < CeilF(Cast<Float>(total) * pace) {
      return true;
    }
    return spentUs < 2500.0;
  }

  public static func TandemNpcRules_SliceNewPass(done: Int32, total: Int32, passS: Float) -> Bool {
    return total <= 0 || passS < 0.0 || (done >= total && !(passS < 0.25));
  }

  public static func TandemNpcRules_SliceUrgent(slicedAt: Float, lastHitAt: Float, lastOwnHitAt: Float, detectionChanged: Bool, fresh: Int32) -> Bool {
    let never = !(slicedAt > 0.0);
    let since = never ? 0.0 : slicedAt;
    return (lastHitAt > 0.0 && lastHitAt >= since) || (lastOwnHitAt > 0.0 && lastOwnHitAt >= since) || detectionChanged || (never && fresh < 12);
  }

  public static func TandemNpcRules_HealthSay(health: Float, sent: Float, protect: Int32, sentProtect: Int32) -> Bool {
    return AbsF(health - sent) >= 0.01 || protect != sentProtect;
  }

  public static func TandemNpcRules_PoiseSay(poise: Float, sent: Float) -> Bool {
    return AbsF(poise - sent) >= 0.05 || (poise <= 0.0 && sent > 0.0);
  }

  public static func TandemNpcRules_Kept(seen: Bool, pendingUntil: Float, now: Float) -> Bool {
    return seen || pendingUntil > now;
  }

  public static func TandemNpcRules_CorpseNear(dead: Bool, distance: Float) -> Bool {
    return dead && distance < 120.0;
  }

  // npcs::Unlisted (regions::kRadius 60, kUnlistedReach 12, kUnlistedFar 8).
  public static func TandemNpcRules_Unlisted(ours: Bool, candidate: Bool, distance: Float, nearestOther: Float, farTaken: Int32) -> Int32 {
    if ours {
      return distance <= 60.0 ? 1 : 0;
    }
    if !candidate {
      return 0;
    }
    let nearest = nearestOther >= 0.0 ? MinF(distance, nearestOther) : distance;
    if nearest <= 12.0 {
      return 1;
    }
    return nearest <= 60.0 && farTaken < 8 ? 2 : 0;
  }

  // npcs::KillerOf, as core has it.
  public static func TandemNpcRules_KillerOf(named: Uint32, namedOurV: Bool, you: Uint32, guestBy: Uint32, guestAgo: Float, ownAgo: Float) -> Uint32 {
    let own = ownAgo >= 0.0;
    let guestLast = guestBy != 0u && guestAgo < 8.0 && (!own || guestAgo < ownAgo);
    if namedOurV {
      return guestLast ? guestBy : you;
    }
    if named != 0u {
      return named;
    }
    if guestLast {
      return guestBy;
    }
    return own && ownAgo < 8.0 ? you : 0u;
  }

  public static func TandemNpcRules_NearRange() -> Float {
    return 35.0;
  }

  // TandemVmSetInt("covered", P): player P's region covers every place; its
  // V is "cover far" metres off (0: beside it).
  public static func TandemRegions_CoveredBy(x: Float, y: Float, z: Float, radius: Float) -> Uint32 {
    return radius <= Cast<Float>(TandemVmGetInt("cover far")) ? 0u : Cast<Uint32>(TandemVmGetInt("covered"));
  }

  public static func TandemRegions_DeathsNear(x: Float, y: Float, z: Float, radius: Float) -> Int32 {
    return 0;
  }

  // The plugin's counter (TandemRegions.NewNpcId): TandemVmSetInt("npc
  // counter", N), the last one given (0: none yet).
  public static func TandemRegions_NewNpcId(you: Uint32) -> Uint32 {
    let counter = TandemVmGetInt("npc counter") + 1;
    TandemVmSetInt("npc counter", counter);
    let slot = you > 1u ? you - 1u : 0u;
    return slot * 16777216u + Cast<Uint32>(counter);
  }

  public static func TandemNative_SendNpcSpawn(npc: Uint32, record: TweakDBID, appearance: CName, position: Vector4, orientation: Quaternion, hint: TandemRecordHint, entity: EntityID) -> Void {
    TandemVmSetStr("spawn", TandemVmGetStr("spawn") + s"\(npc) \(TDBID.ToStringDEBUG(record)) at \(position.X) \(position.Y) \(position.Z);");
  }

  public static func TandemNative_SendNpcStates(ids: array<Uint32>, positions: array<Vector4>, orientations: array<Quaternion>, detected: array<Int32>) -> Void {
    let said = "";
    let i = 0;
    while i < ArraySize(ids) {
      said += s"\(ids[i]) at \(positions[i].X) detected \(detected[i]);";
      i += 1;
    }
    TandemVmSetStr("states", said);
  }

  public static func TandemProgress_ClearScales() -> Void {}

  public static func TandemStreet_SpawnersOff(off: Bool) -> Void {}

  // npcs::kNearInterval.
  public static func TandemNpcRules_NearInterval() -> Float {
    return 0.03;
  }

  public static func TandemNative_SendNearNpcStates(ids: array<Uint32>, positions: array<Vector4>, orientations: array<Quaternion>, detected: array<Int32>) -> Void {
    let said = "";
    let i = 0;
    while i < ArraySize(ids) {
      said += s"\(ids[i]);";
      i += 1;
    }
    TandemVmSetStr("near", said);
  }

  public static func TandemNative_SendNpcHealth(npc: Uint32, health: Float, protect: Int32) -> Void {
    TandemVmSetStr("health", TandemVmGetStr("health") + s"\(npc) \(health) \(protect);");
  }

  public static func TandemNative_SendNpcGone(npc: Uint32, kind: Int32, by: Uint32, flags: Int32) -> Void {
    let pool = flags == 0 ? "" : s" flags \(flags)";
    TandemVmSetStr("gone", TandemVmGetStr("gone") + s"\(npc) \(kind) by \(by)\(pool);");
  }

  public static func TandemNative_SendNpcAnim(npc: Uint32, highLevel: Int32, upperBody: Int32, stance: Int32, flags: Int32, weapon: TweakDBID, target: Uint32, workspot: Uint64, workspotEntry: Int32, workspotAnim: CName, aiEvent: CName, aiSeq: Int32) -> Void {
    TandemVmSetStr("anim", TandemVmGetStr("anim") + s"\(npc);");
  }

  // progress::NpcShift: none alone or untold (no session level), none for a
  // constant level; otherwise the test sets "levelShift" (x100).
  public static func TandemProgress_NpcLevelShift(level: Float, applied: Float, hostLevel: Float, sessionLevel: Float, curveAtHost: Float, curveAtSession: Float, fixed: Bool, maxLevel: Float) -> Float {
    if sessionLevel <= 0.0 || hostLevel <= 0.0 || fixed {
      return 0.0;
    }
    return Cast<Float>(TandemVmGetInt("levelShift")) / 100.0;
  }

  // TandemVmSetInt("scaling", 1): the host's enemy scaling on.
  public static func TandemProgress_EnemyScaling() -> Bool {
    return TandemVmGetInt("scaling") != 0;
  }

  public static func TandemProgress_EnemyScalingHealth() -> Float {
    return 0.5;
  }

  // progress::ScaleHealth and the others for one player: 1 (unscaled).
  public static func TandemProgress_ScaleHealth(players: Int32) -> Float {
    return 1.0 + 0.5 * Cast<Float>(players - 1);
  }

  public static func TandemProgress_ScalePoise(players: Int32) -> Float {
    return 1.0;
  }

  public static func TandemProgress_ScaleArmor(players: Int32) -> Float {
    return 1.0;
  }

  public static func TandemFight_SendNpcDefeat(npc: Uint32, by: Uint32) -> Void {
    TandemVmSetStr("defeat", TandemVmGetStr("defeat") + s"\(npc) \(by);");
  }

  public static func TandemFight_SendPoise(npc: Uint32, poise: Float) -> Void {
    TandemVmSetStr("poise", TandemVmGetStr("poise") + s"\(npc) \(poise);");
  }

  // npcs::AttitudeMask as is: two bits per V, 3 unknown.
  public static func TandemNpcRules_AttitudeMask(attitudes: array<Int32>) -> Int32 {
    let mask = 65535;
    let shift = 1;
    let i = 0;
    while i < ArraySize(attitudes) && i < 8 {
      let attitude = attitudes[i];
      if attitude >= 0 && attitude <= 2 {
        mask -= (3 - attitude) * shift;
      }
      shift *= 4;
      i += 1;
    }
    return mask;
  }

  public static func TandemFight_SendNpcAttitude(npc: Uint32, towards: Int32) -> Void {
    TandemVmSetStr("attitude", TandemVmGetStr("attitude") + s"\(npc) \(towards);");
  }

  public static func TandemProgress_SendNpcLevel(npc: Uint32, level: Float, health: Float) -> Void {
    TandemVmSetStr("level", TandemVmGetStr("level") + s"\(npc) \(level);");
  }

  // progress::ProxyHealthFit: the one it carries (no owner's word in these tests).
  public static func TandemProgress_ProxyHealthFit(ownerHealth: Float, health: Float, scaled: Float, fit: Float) -> Float {
    return fit;
  }

  public static func TandemProgress_SendNpcRarity(npc: Uint32, rarity: Int32, hitShapeArmor: Float, blastReduction: Float) -> Void {
    TandemVmSetStr("rarity", TandemVmGetStr("rarity") + s"\(npc) \(rarity);");
  }

  // progress::ProxyStatFit: the one it carries (no owner's word in these tests).
  public static func TandemProgress_ProxyStatFit(owner: Float, total: Float, applied: Float) -> Float {
    return applied;
  }

  public static func TandemNative_SetNpcRarity(entity: ref<Entity>, rarity: Int32) -> Int32 {
    return 0;
  }

  public static func TandemNative_SendNpcAwareness(npcs: array<Uint32>, players: array<Uint32>, levels: array<Float>) -> Void {
    TandemVmSetInt("awareness", TandemVmGetInt("awareness") + 1);
  }
}

// A round, then the whole slower part as a pass of its own on that frame
// (the slices' timing apart: VmTestRound, VmTestSlice).
@addMethod(TandemNpcs)
public func VmTestKnown(npc: Uint32, id: EntityID) -> Void {
  let known = new TandemNpcKnown();
  known.npc = npc;
  known.id = id;
  ArrayPush(this.m_known, known);
}

@addMethod(TandemNpcs)
public func VmTestHideId(id: EntityID) -> Void {
  ArrayPush(this.m_hiddenIds, id);
}

// Each NPC of `list` as the walks answer: the NPC we run (0 none), puppet,
// proxy, held back.
@addMethod(TandemNpcs)
public func VmTestWalk(list: array<ref<NPCPuppet>>) -> String {
  let out = "";
  for npc in list {
    let id = npc.GetEntityID();
    let known = this.Find(id);
    out += s"\(IsDefined(known) ? known.npc : 0u) \(this.IsPuppet(id) ? "puppet" : "-") \(this.IsProxyEntity(id) ? "proxy" : "-") \(ArrayContains(this.m_hiddenIds, id) ? "held" : "-");";
  }
  return out;
}

// The same from the round's lookup (LookUp).
@addMethod(TandemNpcs)
public func VmTestLookUp(list: array<ref<NPCPuppet>>) -> String {
  this.LookUp(list);
  let out = "";
  let i = 0;
  while i < ArraySize(list) {
    let known = this.m_lookKnown[i];
    out += s"\(IsDefined(known) ? known.npc : 0u) \(this.m_lookPuppet[i] ? "puppet" : "-") \(this.m_lookProxy[i] ? "proxy" : "-") \(this.m_lookHidden[i] ? "held" : "-");";
    i += 1;
  }
  return out;
}

@addMethod(TandemNpcs)
public func VmTestScaledAt(npc: Uint32) -> String {
  let known = this.FindNpc(npc);
  return IsDefined(known) ? s"\(known.scaledAt)" : "none";
}

// Held back faded (TandemVisibility.Absent, as an armed one is), by HoldBack.
@addMethod(TandemNpcs)
public func VmTestHoldBackFaded(npc: ref<ScriptedPuppet>) -> Void {
  this.m_fadeAll = true;
  this.HoldBack(npc, false);
  this.m_fadeAll = false;
}

// In the faded list, in the held-back list.
@addMethod(TandemNpcs)
public func VmTestHeldAs(id: EntityID) -> String {
  return s"\(ArrayContains(this.m_fadedIds, id) ? "faded" : "-") \(ArrayContains(this.m_hiddenIds, id) ? "held" : "-")";
}

@addMethod(TandemNpcs)
public func VmTestShare(now: Float) -> Void {
  this.m_you = 1u;
  this.m_now = now;
  this.Share();
  this.m_sliceDone = ArraySize(this.m_slice);
  this.m_slicePassAt = now - 1.0;
  this.Slice(false);
}

// A round alone, and a frame's slices.
@addMethod(TandemNpcs)
public func VmTestRound(now: Float) -> Void {
  this.m_you = 1u;
  this.m_now = now;
  this.Share();
}

@addMethod(TandemNpcs)
public func VmTestSlice(now: Float, roundFrame: Bool) -> Void {
  this.m_you = 1u;
  this.m_now = now;
  this.Slice(roundFrame);
}

// One frame of Tick's round as the game runs it (RoundDue, TickRound, its
// slices), the quiet check left out.
@addMethod(TandemNpcs)
public func VmTestFrame(now: Float) -> Void {
  this.m_you = 1u;
  this.m_now = now;
  let begins = this.RoundDue(now);
  if begins {
    this.m_last = now;
  }
  let begun = this.TickRound(now, begins);
  this.Slice(begun);
}

// Handed to us (TakeOwn's JoinCrowd): ours, seen this round.
@addMethod(TandemNpcs)
public func VmTestHandedIn(npc: Uint32, id: EntityID, record: TweakDBID) -> Void {
  let known = new TandemNpcKnown();
  known.npc = npc;
  known.id = id;
  known.record = record;
  known.seen = true;
  ArrayPush(this.m_known, known);
}

// The round in progress: running, how many of its NPCs are done.
@addMethod(TandemNpcs)
public func VmTestRoundOn() -> String {
  return s"\(this.m_roundOn) \(this.m_roundNext) of \(ArraySize(this.m_roundAround))";
}

// Whether it is one we announced.
@addMethod(TandemNpcs)
public func VmTestShares(id: EntityID) -> Bool {
  return IsDefined(this.Find(id));
}

// Handed over (Give, TakeOwn): no longer ours.
@addMethod(TandemNpcs)
public func VmTestForget(npc: Uint32) -> Void {
  this.ForgetKnown(npc);
}

// One the targeting system does not list, held between refreshes as
// RefreshUnlisted holds it (its refresh ran this round).
@addMethod(TandemNpcs)
public func VmTestHoldUnlisted(npc: ref<NPCPuppet>) -> Void {
  ArrayPush(this.m_unlisted, npc);
  ArrayPush(this.m_unlistedIds, npc.GetEntityID());
}

// A rider of one of our shared cars, held as RefreshSeated holds it.
@addMethod(TandemNpcs)
public func VmTestHoldRider(npc: ref<NPCPuppet>) -> Void {
  ArrayPush(this.m_seatedRiders, npc);
  ArrayPush(this.m_seatedIds, npc.GetEntityID());
}

// The round's NPCs (Around) with what its look-up found for each: entity
// hash, x, our npc number (0: not ours).
@addMethod(TandemNpcs)
public func VmTestAround(player: ref<PlayerPuppet>) -> String {
  let others: array<Vector4>;
  let around = this.Around(player, others);
  let out = "";
  let i = 0;
  while i < ArraySize(around) {
    let npc = around[i];
    let id = npc.GetEntityID();
    let at = npc.GetWorldPosition();
    let known = this.m_lookKnown[i];
    out += s"\(EntityID.ToHash(id)) at \(Cast<Int32>(at.X)): \(IsDefined(known) ? known.npc : 0u);";
    i += 1;
  }
  return out;
}

public class TandemVmTestNpcShare {
  // A new NPC in our region: announced (Candidate, AdmitNew: Announce), in
  // this round's states, its health said; the next round says nothing again.
  // Its first animation sample does not wait for its turn (npcs::SampleDue:
  // round 0 is not npc 1's turn of 3 here), nor does its first scaling.
  public static func TestFirstSampleOnItsFirstRound() -> Void {
    VmScene.Reset();
    TandemVmSetInt("host", 1);
    TandemVmSetInt("you", 1);
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmScene.Npc(9101ul, t"Character.Test", new Vector4(5.0, 0.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    npcs.VmTestShare(1.0);
    TandemVmEqualStr(TandemVmGetStr("anim"), "1;", "sampled on its first round");
    TandemVmEqualStr(npcs.VmTestScaledAt(1u), "1", "scaled on its first round");
  }

  // Photo mode's double of our V is never announced, during it or after; one that
  // comes while it is on waits for its end.
  public static func TestPhotoModesPeople() -> Void {
    VmScene.Reset();
    TandemVmSetInt("host", 1);
    TandemVmSetInt("you", 1);
    let photo = new VmPhotoMode();
    photo.vmOn = true;
    TandemVmSet("GetPhotoModeSystem", photo);
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let double = VmScene.Npc(9101ul, t"Character.Player_Puppet_Photomode", new Vector4(1.0, 0.0, 0.0, 1.0));
    let guest = VmScene.Npc(9102ul, t"Character.Test", new Vector4(5.0, 0.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    npcs.VmTestShare(1.0);
    TandemVmAssert(!npcs.VmTestShares(double.GetEntityID()) && !npcs.VmTestShares(guest.GetEntityID()), "none while it is on");
    photo.vmOn = false;
    npcs.VmTestShare(2.0);
    TandemVmAssert(!npcs.VmTestShares(double.GetEntityID()), "its double never");
    TandemVmAssert(npcs.VmTestShares(guest.GetEntityID()), "another once it is over");
  }

  // The round's lookup answers as Find, IsPuppet, IsProxyEntity and the
  // held-back list did, on a mixed list: ours (twice: the first known of an
  // entity, as Find), one of ours dead, one whose body is gone, a remote
  // V's puppet, a proxy, one held back, a stranger.
  public static func TestLookUp() -> Void {
    VmScene.Reset();
    TandemVmSetInt("host", 1);
    TandemVmSetInt("you", 1);
    let system = VmTandemSystem.Register();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let ours = VmScene.Npc(9101ul, t"Character.Test", new Vector4(5.0, 0.0, 0.0, 1.0));
    let dead = VmScene.Npc(9102ul, t"Character.Test", new Vector4(6.0, 0.0, 0.0, 1.0));
    let gone = VmScene.Npc(9103ul, t"Character.Test", new Vector4(7.0, 0.0, 0.0, 1.0));
    let puppet = VmScene.Npc(9104ul, t"Character.Test", new Vector4(8.0, 0.0, 0.0, 1.0));
    let proxy = VmScene.Npc(9105ul, t"Character.Test", new Vector4(9.0, 0.0, 0.0, 1.0));
    let held = VmScene.Npc(9106ul, t"Character.Test", new Vector4(10.0, 0.0, 0.0, 1.0));
    let stranger = VmScene.Npc(9107ul, t"Character.Test", new Vector4(11.0, 0.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    npcs.VmTestKnown(1u, ours.GetEntityID());
    npcs.VmTestKnown(2u, dead.GetEntityID());
    npcs.VmTestKnown(3u, gone.GetEntityID());
    npcs.VmTestKnown(4u, ours.GetEntityID());
    system.VmTestPuppet(2u, puppet);
    npcs.VmTestProxy(77u, proxy.GetEntityID());
    npcs.VmTestHideId(held.GetEntityID());
    VmScene.Pools().Set(dead.GetEntityID(), gamedataStatPoolType.Health, 0.0);
    TandemVmRemove(gone);
    let list: array<ref<NPCPuppet>>;
    ArrayPush(list, ours);
    ArrayPush(list, dead);
    ArrayPush(list, gone);
    ArrayPush(list, puppet);
    ArrayPush(list, proxy);
    ArrayPush(list, held);
    ArrayPush(list, stranger);
    ArrayPush(list, ours);
    let walked = npcs.VmTestWalk(list);
    TandemVmEqualStr(walked, "1 - - -;2 - - -;3 - - -;0 puppet - -;0 - proxy -;0 - - held;0 - - -;1 - - -;", "the walks");
    TandemVmEqualStr(npcs.VmTestLookUp(list), walked, "the lookup answers as the walks");
  }

  // One of ours held back faded (Absent: armed, or in our V's sight) is
  // held back by id as one hidden for good is: every path that fades one of
  // ours puts it in m_hiddenIds too (HoldBack, Dispose, Suppress; TakeBack
  // for one already there), which the share round's look-up, Candidate and
  // RefreshUnlisted read. Absent also takes it out of the targeting query,
  // so only its id says it is held (a8f633, 2026-12-24).
  public static func TestFadedIsHeld() -> Void {
    VmScene.Reset();
    TandemVmSetInt("host", 1);
    TandemVmSetInt("you", 1);
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let held = VmScene.Npc(9108ul, t"Character.Test", new Vector4(5.0, 0.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    npcs.VmTestHoldBackFaded(held);
    TandemVmEqualStr(npcs.VmTestHeldAs(held.GetEntityID()), "faded held", "faded and held back");
    npcs.VmTestShare(1.0);
    npcs.VmTestShare(1.1);
    TandemVmEqualStr(TandemVmGetStr("spawn"), "", "never announced as a newcomer");
    TandemVmEqualStr(npcs.VmTestCounts(), "known 0 proxies 0", "nor known");
  }

  public static func TestAnnounced() -> Void {
    VmScene.Reset();
    TandemVmSetInt("host", 1);
    TandemVmSetInt("you", 1);
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmScene.Npc(9101ul, t"Character.Test", new Vector4(5.0, 0.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    npcs.VmTestShare(1.0);
    TandemVmEqualStr(TandemVmGetStr("spawn"), "1 Character.Test at 5 0 0;", "announced");
    TandemVmEqualStr(TandemVmGetStr("states"), "1 at 5 detected 0;", "in this round's states");
    TandemVmEqualStr(TandemVmGetStr("health"), "1 1 0;", "its health said");
    TandemVmEqualStr(npcs.VmTestCounts(), "known 1 proxies 0", "ours");
    npcs.VmTestShare(1.1);
    TandemVmEqualStr(TandemVmGetStr("spawn"), "1 Character.Test at 5 0 0;", "announced once");
    TandemVmEqualStr(TandemVmGetStr("health"), "1 1 0;", "its health said once");
    TandemVmEqualStr(TandemVmGetStr("gone"), "", "still here");
    TandemVmEqualStr(StrBeforeFirst(TandemVmGetStr("attitude"), " "), "1", "its attitudes said");
    TandemVmEqualStr(StrAfterFirst(TandemVmGetStr("attitude"), ";"), "", "its attitudes said once");
    TandemVmEqualStr(TandemVmGetStr("rarity"), "1 0;", "its rarity said, once");
  }

  // New scripts after a save loaded inside the session (research §13.349):
  // the first NPC they announce takes the plugin's counter, never an id
  // said before the load (1 again: someone else's in the session).
  public static func TestIdsAfterLoad() -> Void {
    VmScene.Reset();
    TandemVmSetInt("host", 1);
    TandemVmSetInt("you", 1);
    TandemVmSetInt("npc counter", 39);
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmScene.Npc(9101ul, t"Character.Test", new Vector4(5.0, 0.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    npcs.VmTestShare(1.0);
    TandemVmSetInt("npc counter", 0);
    TandemVmEqualStr(TandemVmGetStr("spawn"), "40 Character.Test at 5 0 0;", "announced with the plugin's counter");
  }

  // A corpse of ours near us: reported dead once (kind 1, its killer), kept
  // known until it goes; then gone (kind 0) and forgotten.
  public static func TestTakedownDeathSaysNoPool() -> Void {
    VmScene.Reset();
    TandemVmSetInt("host", 1);
    TandemVmSetInt("you", 1);
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let npc = VmScene.Npc(9103ul, t"Character.Test", new Vector4(5.0, 0.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    npcs.VmTestShare(1.0);
    // A takedown turned its pool off (vanilla's DefeatTarget, or ours for a
    // guest's: Takedowns.reds Apply): its death says so.
    npc.VmBloodPool(false);
    VmScene.Pools().Set(npc.GetEntityID(), gamedataStatPoolType.Health, 0.0);
    npc.VmSetKiller(player);
    npcs.VmTestShare(1.1);
    TandemVmEqualStr(TandemVmGetStr("gone"), "1 1 by 1 flags 1;", "died, no pool (kGoneNoPool)");
    TandemVmEqualStr(TandemVmGetStr("log"), "npcs: 1 died (killer: player 1); no blood pool", "said");
  }

  public static func TestDiedThenGone() -> Void {
    VmScene.Reset();
    TandemVmSetInt("host", 1);
    TandemVmSetInt("you", 1);
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let npc = VmScene.Npc(9102ul, t"Character.Test", new Vector4(5.0, 0.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    npcs.VmTestShare(1.0);
    VmScene.Pools().Set(npc.GetEntityID(), gamedataStatPoolType.Health, 0.0);
    npc.VmSetKiller(player);
    npcs.VmTestShare(1.1);
    TandemVmEqualStr(TandemVmGetStr("gone"), "1 1 by 1;", "died, by our V");
    TandemVmEqualStr(TandemVmGetStr("log"), "npcs: 1 died (killer: player 1)", "said");
    TandemVmEqualStr(TandemVmGetStr("states"), "", "not in the states");
    npcs.VmTestShare(1.2);
    TandemVmEqualStr(TandemVmGetStr("gone"), "1 1 by 1;", "reported dead once");
    TandemVmEqualStr(npcs.VmTestCounts(), "known 1 proxies 0", "the corpse stays known");
    TandemVmRemove(npc);
    npcs.VmTestShare(1.3);
    TandemVmEqualStr(TandemVmGetStr("gone"), "1 1 by 1;1 0 by 0;", "then gone");
    TandemVmEqualStr(npcs.VmTestCounts(), "known 0 proxies 0", "forgotten");
  }

  // A guest's hit after our V's last one is the kill the game named our V
  // for (KillerOf).
  public static func TestDiedByGuest() -> Void {
    VmScene.Reset();
    TandemVmSetInt("host", 1);
    TandemVmSetInt("you", 1);
    TandemVmSet("system:PlayerDevelopmentSystem", new PlayerDevelopmentSystem());
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let npc = VmScene.Npc(9103ul, t"Character.Test", new Vector4(5.0, 0.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    npcs.VmTestShare(1.0);
    let known = npcs.VmTestFind(npc.GetEntityID());
    known.lastHitBy = 2u;
    known.lastHitAt = 1.05;
    VmScene.Pools().Set(npc.GetEntityID(), gamedataStatPoolType.Health, 0.0);
    npc.VmSetKiller(player);
    npcs.VmTestShare(1.1);
    TandemVmEqualStr(TandemVmGetStr("gone"), "1 1 by 2;", "the guest's kill");
  }

  // Knocked out: said once (kind 3), still shared.
  public static func TestKnockedOut() -> Void {
    VmScene.Reset();
    TandemVmSetInt("host", 1);
    TandemVmSetInt("you", 1);
    TandemVmSet("system:PlayerDevelopmentSystem", new PlayerDevelopmentSystem());
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let npc = VmScene.Npc(9104ul, t"Character.Test", new Vector4(5.0, 0.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    npcs.VmTestShare(1.0);
    let out = VmScene.Record(t"BaseStatusEffect.Unconscious", gamedataStatusEffectType.Unconscious, []);
    VmScene.Effects().Add(npc.GetEntityID(), out, EntityID.FromHash(0ul));
    npcs.VmTestShare(1.1);
    TandemVmEqualStr(TandemVmGetStr("gone"), "1 3 by 0;", "knocked out, by nobody known");
    TandemVmEqualStr(TandemVmGetStr("log"), "npcs: 1 knocked out (by player 0)", "said");
    npcs.VmTestShare(1.2);
    TandemVmEqualStr(TandemVmGetStr("gone"), "1 3 by 0;", "said once");
    TandemVmEqualStr(TandemVmGetStr("states"), "1 at 5 detected 0;", "still shared");
  }

  // Covered by a higher-ranked player's region and doing nothing a player
  // would miss: held back, never announced; out of the share: not looked at.
  public static func TestCoveredAndFar() -> Void {
    VmScene.Reset();
    TandemVmSetInt("host", 1);
    TandemVmSetInt("you", 1);
    TandemVmSetInt("covered", 2);
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let near = VmScene.Npc(9105ul, t"Character.Test", new Vector4(5.0, 0.0, 0.0, 1.0));
    near.vmHighLevel = gamedataNPCHighLevelState.Relaxed;
    VmScene.Npc(9106ul, t"Character.Test", new Vector4(110.0, 0.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    npcs.VmTestShare(1.0);
    TandemVmEqualStr(TandemVmGetStr("spawn"), "", "none announced");
    TandemVmEqualStr(npcs.VmTestCounts(), "known 0 proxies 0", "none ours");
    TandemVmSetInt("covered", 0);
    npcs.VmTestShare(1.1);
    TandemVmEqualStr(TandemVmGetStr("spawn"), "1 Character.Test at 5 0 0;", "uncovered: the near one, not the one 110 m away");
  }

  // Our NPC's entity id on another body (npcs::Reborn): gone, and the body
  // a candidate again, announced under a new id. Another record; then the
  // same record 300 m off in one round (pair-crowd-crossings).
  public static func TestReborn() -> Void {
    VmScene.Reset();
    TandemVmSetInt("host", 1);
    TandemVmSetInt("you", 1);
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let npc = VmScene.Npc(9107ul, t"Character.Test", new Vector4(5.0, 0.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    npcs.VmTestShare(1.0);
    TandemVmEqualStr(TandemVmGetStr("spawn"), "1 Character.Test at 5 0 0;", "announced");
    VmScene.Character(t"Character.Other");
    npc.vmRecord = t"Character.Other";
    npcs.VmTestShare(1.1);
    TandemVmEqualStr(TandemVmGetStr("gone"), "1 0 by 0;", "another record: gone");
    TandemVmEqualStr(TandemVmGetStr("spawn"), "1 Character.Test at 5 0 0;2 Character.Other at 5 0 0;", "announced again as another");
    TandemVmPlace(player, EntityID.FromHash(1ul), new Vector4(300.0, 0.0, 0.0, 1.0), 0.0);
    TandemVmPlace(npc, EntityID.FromHash(9107ul), new Vector4(305.0, 0.0, 0.0, 1.0), 0.0);
    npcs.VmTestShare(1.2);
    TandemVmEqualStr(TandemVmGetStr("gone"), "1 0 by 0;2 0 by 0;", "300 m in a round: gone");
    TandemVmEqualStr(TandemVmGetStr("spawn"), "1 Character.Test at 5 0 0;2 Character.Other at 5 0 0;3 Character.Other at 305 0 0;", "announced again");
    npcs.VmTestShare(1.3);
    TandemVmEqualStr(TandemVmGetStr("gone"), "1 0 by 0;2 0 by 0;", "kept once it stays");
  }

  // An unlisted NPC the street spawns again under its entity id between two
  // refreshes: the round sees its new body once, never the detached one
  // beside it (optics-46: npc 260 sampled on both, its phone flickering).
  public static func TestUnlistedRespawned() -> Void {
    VmScene.Reset();
    TandemVmSetInt("host", 1);
    TandemVmSetInt("you", 1);
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let old = VmScene.Npc(9121ul, t"Character.Test", new Vector4(5.0, 0.0, 0.0, 1.0));
    old.vmUnlisted = true;
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    npcs.VmTestShare(1.0);
    TandemVmEqualStr(TandemVmGetStr("spawn"), "", "unlisted, not held yet");
    npcs.VmTestHoldUnlisted(old);
    npcs.VmTestShare(1.1);
    TandemVmEqualStr(TandemVmGetStr("spawn"), "1 Character.Test at 5 0 0;", "held: announced");
    let again = VmScene.Npc(9121ul, t"Character.Test", new Vector4(6.0, 0.0, 0.0, 1.0));
    TandemVmAssert(!old.IsAttached() && again.IsAttached(), "spawned again under its id");
    npcs.VmTestShare(1.2);
    TandemVmEqualStr(TandemVmGetStr("states"), "1 at 6 detected 0;", "listed now: its new body once");
    again.vmUnlisted = true;
    npcs.VmTestShare(1.3);
    TandemVmEqualStr(TandemVmGetStr("states"), "1 at 6 detected 0;", "unlisted too: its new body, not the old");
    TandemVmEqualStr(TandemVmGetStr("spawn"), "1 Character.Test at 5 0 0;", "the same NPC: announced once");
    TandemVmRemove(again);
    npcs.VmTestShare(1.4);
    TandemVmEqualStr(TandemVmGetStr("states"), "", "gone: neither body");
  }

  // One of ours the targeting system stops listing between two refreshes
  // (RefreshUnlisted, once a second): kept under its number until the
  // refresh holds it, its death said under it (boss-220905: Sasquatch,
  // killed by the test and unlisted at its phase's floor, dropped as npc
  // 323 and announced again as 331). Out of our region: gone.
  public static func TestUnlistedKeptBetweenRefreshes() -> Void {
    VmScene.Reset();
    TandemVmSetInt("host", 1);
    TandemVmSetInt("you", 1);
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let npc = VmScene.Npc(9123ul, t"Character.Test", new Vector4(5.0, 0.0, 0.0, 1.0));
    let far = VmScene.Npc(9124ul, t"Character.Test", new Vector4(8.0, 0.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    npcs.VmTestShare(1.0);
    TandemVmEqualStr(TandemVmGetStr("spawn"), "1 Character.Test at 5 0 0;2 Character.Test at 8 0 0;", "both announced");
    npc.vmUnlisted = true;
    far.vmUnlisted = true;
    TandemVmPlace(far, EntityID.FromHash(9124ul), new Vector4(70.0, 0.0, 0.0, 1.0), 0.0);
    npcs.VmTestShare(1.1);
    TandemVmEqualStr(TandemVmGetStr("gone"), "2 0 by 0;", "the near one kept, the one 70 m off gone");
    npcs.VmTestHoldUnlisted(npc);
    npcs.VmTestShare(1.2);
    TandemVmEqualStr(TandemVmGetStr("states"), "1 at 5 detected 0;", "held by the refresh: shared again under its number");
    TandemVmEqualStr(TandemVmGetStr("spawn"), "1 Character.Test at 5 0 0;2 Character.Test at 8 0 0;", "never announced again");
    VmScene.Pools().Set(npc.GetEntityID(), gamedataStatPoolType.Health, 0.0);
    npc.VmSetKiller(player);
    npcs.VmTestShare(1.3);
    TandemVmEqualStr(TandemVmGetStr("gone"), "2 0 by 0;1 1 by 1;", "its death under its number");
  }

  // A held NPC the street spawned again under its id, and the round's
  // look-up, in one round (#1109's Live with share-even's LookUpMore): the
  // look-up keys the attached body, found ours, so it is neither admitted
  // as new nor held twice.
  public static func TestLookUpRespawned() -> Void {
    VmScene.Reset();
    TandemVmSetInt("host", 1);
    TandemVmSetInt("you", 1);
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmScene.Npc(9131ul, t"Character.Test", new Vector4(5.0, 0.0, 0.0, 1.0));
    let old = VmScene.Npc(9132ul, t"Character.Test", new Vector4(6.0, 0.0, 0.0, 1.0));
    old.vmUnlisted = true;
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    npcs.VmTestShare(1.0);
    npcs.VmTestHoldUnlisted(old);
    npcs.VmTestShare(1.1);
    TandemVmEqualStr(TandemVmGetStr("spawn"), "1 Character.Test at 5 0 0;2 Character.Test at 6 0 0;", "both announced");
    let again = VmScene.Npc(9132ul, t"Character.Test", new Vector4(7.0, 0.0, 0.0, 1.0));
    again.vmUnlisted = true;
    TandemVmEqualStr(npcs.VmTestAround(player), "9131 at 5: 1;9132 at 7: 2;", "the look-up: the new body, found ours");
    npcs.VmTestShare(1.2);
    TandemVmEqualStr(TandemVmGetStr("spawn"), "1 Character.Test at 5 0 0;2 Character.Test at 6 0 0;", "not admitted again");
    TandemVmEqualStr(TandemVmGetStr("states"), "1 at 5 detected 0;2 at 7 detected 0;", "each once, the respawned one at its new body");
  }

  // The same for a rider of one of our shared cars (RefreshSeated holds it
  // for half a second).
  public static func TestRiderRespawned() -> Void {
    VmScene.Reset();
    TandemVmSetInt("host", 1);
    TandemVmSetInt("you", 1);
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let old = VmScene.Npc(9122ul, t"Character.Test", new Vector4(5.0, 0.0, 0.0, 1.0));
    old.vmUnlisted = true;
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    npcs.VmTestShare(1.0);
    npcs.VmTestHoldRider(old);
    npcs.VmTestShare(1.1);
    TandemVmEqualStr(TandemVmGetStr("spawn"), "1 Character.Test at 5 0 0;", "held: announced");
    let again = VmScene.Npc(9122ul, t"Character.Test", new Vector4(6.0, 0.0, 0.0, 1.0));
    npcs.VmTestShare(1.2);
    TandemVmEqualStr(TandemVmGetStr("states"), "1 at 6 detected 0;", "listed now: its new body once");
    again.vmUnlisted = true;
    npcs.VmTestShare(1.3);
    TandemVmEqualStr(TandemVmGetStr("states"), "1 at 6 detected 0;", "unlisted too: its new body, not the old");
  }

  // No more than a receiver's puppet slots hold (npcs::Shares): the farther
  // one waits; a new one far nearer takes the place of the one we share.
  public static func TestBudget() -> Void {
    VmScene.Reset();
    TandemVmSetInt("host", 1);
    TandemVmSetInt("you", 1);
    TandemVmSetInt("budget", 1);
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmScene.Npc(9111ul, t"Character.Test", new Vector4(50.0, 0.0, 0.0, 1.0));
    VmScene.Npc(9112ul, t"Character.Test", new Vector4(80.0, 0.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    npcs.VmTestShare(1.0);
    TandemVmEqualStr(TandemVmGetStr("spawn"), "1 Character.Test at 50 0 0;", "the nearer one only");
    TandemVmEqualStr(TandemVmGetStr("log"), "npcs: the budget of 1 a game can show: 0 we shared went, 1 farther wait (on our screen only)", "said");
    VmScene.Npc(9113ul, t"Character.Test", new Vector4(5.0, 0.0, 0.0, 1.0));
    npcs.VmTestShare(1.1);
    TandemVmEqualStr(TandemVmGetStr("spawn"), "1 Character.Test at 50 0 0;2 Character.Test at 5 0 0;", "the near one in");
    TandemVmEqualStr(TandemVmGetStr("gone"), "1 0 by 0;", "the one 50 m away out");
    TandemVmEqualStr(npcs.VmTestCounts(), "known 1 proxies 0", "one shared");
    TandemVmAssert(npcs.WaitsForBudget(EntityID.FromHash(9111ul)) && !npcs.WaitsForBudget(EntityID.FromHash(9113ul)), "the one out is on our screen only");
    TandemVmSetInt("budget", 0);
  }

  // The slower part in slices (npcs.md, "The round in slices"): each new
  // one's in its first round; then a frame's budget (2.5 ms; each clock
  // reading here 1 ms on), none on the round's frame while the pass keeps
  // its pace, every one left by the pass's end whatever the budget.
  public static func TestSlicesTakeTheBudget() -> Void {
    VmScene.Reset();
    TandemVmSetInt("host", 1);
    TandemVmSetInt("you", 1);
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let bodies: array<ref<VmNpc>>;
    let i = 0;
    while i < 5 {
      ArrayPush(bodies, VmScene.Npc(9201ul + Cast<Uint64>(i), t"Character.Test", new Vector4(5.0 + Cast<Float>(i), 0.0, 0.0, 1.0)));
      i += 1;
    }
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    npcs.VmTestRound(1.0);
    TandemVmEqualStr(TandemVmGetStr("health"), "1 1 0;2 1 0;3 1 0;4 1 0;5 1 0;", "the new ones' health said in their round");
    for body in bodies {
      VmScene.Pools().Set(body.GetEntityID(), gamedataStatPoolType.Health, 50.0);
    }
    TandemVmSetStr("health", "");
    TandemVmSetInt("tick step", 1000);
    npcs.VmTestSlice(1.01, false);
    TandemVmEqualStr(TandemVmGetStr("health"), "1 0.5 0;2 0.5 0;", "two in the frame's budget");
    npcs.VmTestSlice(1.02, false);
    TandemVmEqualStr(TandemVmGetStr("health"), "1 0.5 0;2 0.5 0;3 0.5 0;4 0.5 0;", "two more the next frame");
    npcs.VmTestSlice(1.03, true);
    TandemVmEqualStr(TandemVmGetStr("health"), "1 0.5 0;2 0.5 0;3 0.5 0;4 0.5 0;", "none on the round's frame");
    TandemVmSetInt("tick step", 9000);
    npcs.VmTestSlice(1.25, true);
    TandemVmEqualStr(TandemVmGetStr("health"), "1 0.5 0;2 0.5 0;3 0.5 0;4 0.5 0;5 0.5 0;", "the last by the pass's end, past the budget");
    TandemVmSetInt("tick step", 0);
  }

  // One gone since its pass began is skipped; one hit never waits for its
  // slice (in the next round); a change without a hit waits for it.
  public static func TestSlicesSkipTheGoneNotTheHit() -> Void {
    VmScene.Reset();
    TandemVmSetInt("host", 1);
    TandemVmSetInt("you", 1);
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let gone = VmScene.Npc(9211ul, t"Character.Test", new Vector4(5.0, 0.0, 0.0, 1.0));
    let npc = VmScene.Npc(9212ul, t"Character.Test", new Vector4(6.0, 0.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    npcs.VmTestRound(1.0);
    npcs.VmTestSlice(1.01, false);
    TandemVmSetStr("health", "");
    VmScene.Pools().Set(npc.GetEntityID(), gamedataStatPoolType.Health, 40.0);
    npcs.VmTestRound(1.1);
    TandemVmEqualStr(TandemVmGetStr("health"), "", "no hit: it waits for its slice");
    TandemVmRemove(gone);
    npcs.VmTestSlice(1.26, false);
    TandemVmEqualStr(TandemVmGetStr("health"), "2 0.4 0;", "said in its slice, the gone one skipped");
    VmScene.Pools().Set(npc.GetEntityID(), gamedataStatPoolType.Health, 20.0);
    npcs.VmTestFind(npc.GetEntityID()).lastHitAt = 1.3;
    npcs.VmTestRound(1.3);
    TandemVmEqualStr(TandemVmGetStr("health"), "2 0.4 0;2 0.2 0;", "hit: said in the round");
  }

  // Its id on another NPC's body between the round and its slice (the round's
  // DropReborn has not seen it yet): the slice says nothing of the stranger.
  public static func TestSlicesSkipAnotherBody() -> Void {
    VmScene.Reset();
    TandemVmSetInt("host", 1);
    TandemVmSetInt("you", 1);
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let npc = VmScene.Npc(9231ul, t"Character.Test", new Vector4(5.0, 0.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    npcs.VmTestRound(1.0);
    npcs.VmTestSlice(1.01, false);
    TandemVmSetStr("health", "");
    TandemVmSetStr("spawn", "");
    TandemVmSetStr("level", "");
    VmScene.Character(t"Character.Other");
    npc.vmRecord = t"Character.Other";
    VmScene.Pools().Set(npc.GetEntityID(), gamedataStatPoolType.Health, 30.0);
    npcs.VmTestSlice(1.26, false);
    TandemVmEqualStr(TandemVmGetStr("health"), "", "no health for the stranger");
    TandemVmEqualStr(TandemVmGetStr("spawn"), "", "nor its look under our number");
    TandemVmEqualStr(TandemVmGetStr("level"), "", "nor its level");
  }

  // Five NPCs we run, a round over frames at 60 fps (each reading of the
  // clock 3 ms on: past the budget at once, the pace alone): Around and
  // Budget on its first frame, its NPCs by the pace on the next ones, one
  // whole list at its end, every NPC in it.
  public static func TestRoundOverFrames() -> Void {
    let npcs = TandemVmTestNpcShare.FiveKnown(9301ul);
    TandemVmSetStr("states", "-");
    TandemVmSetStr("near", "-");
    TandemVmSetInt("tick step", 3000);
    npcs.VmTestFrame(1.1);
    TandemVmEqualStr(npcs.VmTestRoundOn(), "true 0 of 5", "its first frame: who is around");
    npcs.VmTestFrame(1.1167);
    TandemVmEqualStr(npcs.VmTestRoundOn(), "true 2 of 5", "two by the pace");
    npcs.VmTestFrame(1.1333);
    TandemVmEqualStr(npcs.VmTestRoundOn(), "true 4 of 5", "two more");
    TandemVmEqualStr(TandemVmGetStr("states"), "-", "nothing said before its end");
    TandemVmSetStr("near", "-");
    npcs.VmTestFrame(1.15);
    TandemVmEqualStr(npcs.VmTestRoundOn(), "false 0 of 0", "all by 0.045 s: over");
    TandemVmEqualStr(TandemVmGetStr("near"), "-", "no near list on the frame that said the whole one");
    TandemVmEqualStr(TandemVmGetStr("states"), "1 at 5 detected 0;2 at 6 detected 0;3 at 7 detected 0;4 at 8 detected 0;5 at 9 detected 0;", "one whole list");
    TandemVmSetInt("tick step", 0);
  }

  // At 20 fps (and below) the pace has every NPC due on the round's second
  // frame: the next round begins on the third, 0.1 s after this one.
  public static func TestRoundAtLowFrameRates() -> Void {
    let npcs = TandemVmTestNpcShare.FiveKnown(9311ul);
    TandemVmSetInt("tick step", 3000);
    npcs.VmTestFrame(1.1);
    npcs.VmTestFrame(1.15);
    TandemVmEqualStr(npcs.VmTestRoundOn(), "false 0 of 0", "over on its second frame");
    TandemVmEqualStr(TandemVmGetStr("states"), "1 at 5 detected 0;2 at 6 detected 0;3 at 7 detected 0;4 at 8 detected 0;5 at 9 detected 0;", "every NPC");
    TandemVmSetInt("tick step", 0);
  }

  // Between its first frame and its last: one streamed out (deleted), one
  // dead, one handed over, one whose id another NPC wears now. None is
  // touched through the old body, none said alive; the near list between
  // drops them at once.
  public static func TestRoundLosesThoseGoneMidway() -> Void {
    let npcs = TandemVmTestNpcShare.FiveKnown(9321ul);
    TandemVmSetInt("tick step", 3000);
    npcs.VmTestFrame(1.1);
    npcs.VmTestFrame(1.1167);
    TandemVmEqualStr(npcs.VmTestRoundOn(), "true 2 of 5", "two done");
    // The first two done already, the next two not yet.
    TandemVmRemove(TandemVmTestNpcShare.Placed(0));
    VmScene.Pools().Set(EntityID.FromHash(9322ul), gamedataStatPoolType.Health, 0.0);
    npcs.VmTestForget(3u);
    VmScene.Character(t"Character.Other");
    let reborn = TandemVmTestNpcShare.Placed(3);
    reborn.vmRecord = t"Character.Other";
    TandemVmSetStr("health", "");
    TandemVmSetStr("level", "");
    npcs.VmTestFrame(1.1333);
    TandemVmEqualStr(TandemVmGetStr("near"), "5;", "the near list: the live one only, not the stranger under npc 4");
    npcs.VmTestFrame(1.15);
    TandemVmEqualStr(npcs.VmTestRoundOn(), "false 0 of 0", "over");
    TandemVmEqualStr(TandemVmGetStr("states"), "5 at 9 detected 0;", "the live one alone said");
    TandemVmEqualStr(TandemVmGetStr("health"), "", "no health for the stranger nor the handed");
    TandemVmEqualStr(TandemVmGetStr("level"), "", "nor a level");
    TandemVmSetInt("tick step", 0);
  }

  // A candidate when the round began, ours since (handed to us): not
  // admitted again by the round's later frame.
  public static func TestRoundAdmitsNoneTwice() -> Void {
    VmScene.Reset();
    TandemVmSetInt("host", 1);
    TandemVmSetInt("you", 1);
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmScene.Npc(9331ul, t"Character.Test", new Vector4(5.0, 0.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    TandemVmSetInt("tick step", 3000);
    npcs.VmTestFrame(1.0);
    npcs.VmTestHandedIn(77u, EntityID.FromHash(9331ul), t"Character.Test");
    npcs.VmTestFrame(1.1);
    TandemVmEqualStr(TandemVmGetStr("spawn"), "", "not announced as ours a second time");
    TandemVmEqualStr(npcs.VmTestCounts(), "known 1 proxies 0", "known once");
    TandemVmSetInt("tick step", 0);
  }

  // A round that cannot finish: the clock gone back (a load), a frame of
  // over a second (a pause), the session's end. Dropped, nothing of it
  // said; the next begins afresh and says a whole list.
  public static func TestRoundDropped() -> Void {
    let npcs = TandemVmTestNpcShare.FiveKnown(9341ul);
    TandemVmSetInt("tick step", 3000);
    TandemVmSetStr("states", "-");
    npcs.VmTestFrame(1.1);
    npcs.VmTestFrame(1.1167);
    npcs.VmTestFrame(0.5);
    TandemVmEqualStr(TandemVmGetStr("log"), "npcs: a share round of 1.1 s dropped at 0.5 s, 2 of 5 done", "the clock went back: dropped");
    TandemVmEqualStr(npcs.VmTestRoundOn(), "true 0 of 5", "a new one begun");
    TandemVmEqualStr(TandemVmGetStr("states"), "-", "nothing of the old one said");
    npcs.VmTestFrame(2.0);
    TandemVmEqualStr(TandemVmGetStr("log"), "npcs: a share round of 0.5 s dropped at 2 s, 0 of 5 done", "a frame of 1.5 s: dropped");
    npcs.VmTestFrame(2.0167);
    npcs.End();
    TandemVmEqualStr(npcs.VmTestRoundOn(), "false 0 of 0", "the session's end: dropped");
    TandemVmEqualStr(TandemVmGetStr("states"), "-", "still nothing said");
    npcs.VmTestFrame(2.2);
    npcs.VmTestFrame(2.3);
    TandemVmEqualStr(TandemVmGetStr("states"), "6 at 5 detected 0;7 at 6 detected 0;8 at 7 detected 0;9 at 8 detected 0;10 at 9 detected 0;", "the next: a whole list (ours anew after the session's end)");
    TandemVmSetInt("tick step", 0);
  }

  // The scene's `i`th NPC body.
  private static func Placed(i: Int32) -> ref<VmNpc> {
    let placed = TandemVmGet("npcs") as VmNpcList;
    return placed.npcs[i];
  }

  // Five NPCs we run, 5 to 9 m off (npc 1 to 5), from bodies `first` on.
  private static func FiveKnown(first: Uint64) -> ref<TandemNpcs> {
    VmScene.Reset();
    TandemVmSetInt("host", 1);
    TandemVmSetInt("you", 1);
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let i = 0;
    while i < 5 {
      VmScene.Npc(first + Cast<Uint64>(i), t"Character.Test", new Vector4(5.0 + Cast<Float>(i), 0.0, 0.0, 1.0));
      i += 1;
    }
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    npcs.VmTestRound(1.0);
    return npcs;
  }

  // A partner joins: every NPC is new at once. Twelve go first in a round,
  // the rest in their slices.
  public static func TestSlicesTakeTwelveNewARound() -> Void {
    VmScene.Reset();
    TandemVmSetInt("host", 1);
    TandemVmSetInt("you", 1);
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let i = 0;
    while i < 14 {
      VmScene.Npc(9221ul + Cast<Uint64>(i), t"Character.Test", new Vector4(5.0 + Cast<Float>(i), 0.0, 0.0, 1.0));
      i += 1;
    }
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    npcs.VmTestRound(1.0);
    TandemVmEqualStr(StrAfterFirst(TandemVmGetStr("health"), "12 1 0;"), "", "twelve said in the round, no more");
    npcs.VmTestSlice(1.01, false);
    TandemVmEqualStr(StrAfterFirst(TandemVmGetStr("health"), "12 1 0;"), "13 1 0;14 1 0;", "the other two in their slices");
  }

  // Health said again on a change of a hundredth, poise on its own steps.
  public static func TestPoolsSaid() -> Void {
    VmScene.Reset();
    TandemVmSetInt("host", 1);
    TandemVmSetInt("you", 1);
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let npc = VmScene.Npc(9107ul, t"Character.Test", new Vector4(5.0, 0.0, 0.0, 1.0));
    VmScene.Pools().Set(npc.GetEntityID(), gamedataStatPoolType.Poise, 100.0);
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    npcs.VmTestShare(1.0);
    VmScene.Pools().Set(npc.GetEntityID(), gamedataStatPoolType.Health, 99.5);
    VmScene.Pools().Set(npc.GetEntityID(), gamedataStatPoolType.Poise, 97.0);
    npcs.VmTestShare(1.1);
    TandemVmEqualStr(TandemVmGetStr("health"), "1 1 0;", "half a hundredth: not said");
    TandemVmEqualStr(TandemVmGetStr("poise"), "1 1;", "3 %: not said");
    VmScene.Pools().Set(npc.GetEntityID(), gamedataStatPoolType.Health, 80.0);
    VmScene.Pools().Set(npc.GetEntityID(), gamedataStatPoolType.Poise, 0.0);
    npcs.VmTestShare(1.2);
    TandemVmEqualStr(TandemVmGetStr("health"), "1 1 0;1 0.8 0;", "its health said again");
    TandemVmEqualStr(TandemVmGetStr("poise"), "1 1;1 0;", "its guard broken: said");
  }
}

@addMethod(TandemNpcs)
public func VmTestFind(id: EntityID) -> ref<TandemNpcKnown> {
  return this.Find(id);
}

@addMethod(TandemNpcs)
public func VmTestProxy(npc: Uint32, id: EntityID) -> ref<TandemNpcProxy> {
  let proxy = new TandemNpcProxy();
  proxy.npc = npc;
  proxy.id = id;
  proxy.health = -1.0;
  proxy.poise = -1.0;
  ArrayPush(this.m_proxies, proxy);
  return proxy;
}

// The session moved one of ours to `owner` (TakeRegionEvents' kind 3).
@addMethod(TandemNpcs)
public func VmTestLost(npc: Uint32, owner: Uint32, now: Float) -> Void {
  this.m_now = now;
  this.Lost(npc, owner);
}

// Its owner says where it sits (kind 6; player 0: out of its seat).
@addMethod(TandemNpcs)
public func VmTestSeatEvent(npc: Uint32, player: Uint32, slot: CName) -> Void {
  let event: TandemNpcEvent;
  event.kind = 6;
  event.npc = npc;
  event.player = player;
  event.appearance = slot;
  this.FollowEvent(event, this.m_now);
}

// A street seat's owner and car, as the plugin answers (proto::
// TrafficSeatOwner, IsTrafficSeat, TrafficOfSeat).
public abstract class VmStubsStreetSeats {
  public static func TandemStreet_IsStreetSeat(owner: Uint32) -> Bool {
    return (owner & 2147483648u) != 0u;
  }

  public static func TandemStreet_CarOfSeat(owner: Uint32) -> Uint32 {
    return owner & 2147483647u;
  }
}

// A proxy's seat to take: its owner, slot, and whether it is to be seated.
@addMethod(TandemNpcs)
public func VmTestSeatOf(npc: Uint32) -> String {
  let proxy = this.FindProxy(npc);
  return IsDefined(proxy) ? s"\(proxy.seatOwner) \(NameToString(proxy.seatSlot)) \(proxy.seatChanged)" : "none";
}

@addMethod(TandemNpcs)
public func VmTestCheck(now: Float) -> Void {
  this.m_you = 2u;
  this.Check(now);
}

// The session's record of what the players linked with us share
// (TandemSync), as a test sets it.
public class VmShared {
  public let npcs: array<TandemSyncNpc>;

  public static func Get() -> ref<VmShared> {
    let shared = TandemVmGet("shared") as VmShared;
    if !IsDefined(shared) {
      shared = new VmShared();
      TandemVmSet("shared", shared);
    }
    return shared;
  }

  public static func Add(npc: Uint32, x: Float) -> Void {
    let one: TandemSyncNpc;
    one.npc = npc;
    one.record = t"Character.Test";
    one.appearance = n"default";
    one.x = x;
    one.y = 0.0;
    one.z = 0.0;
    one.yaw = 0.0;
    ArrayPush(VmShared.Get().npcs, one);
  }
}

public abstract class VmStubsNpcCheck {
  public static func TandemSync_SharedNpcs() -> array<TandemSyncNpc> {
    return VmShared.Get().npcs;
  }

  public static func TandemSync_IsNpcShared(npc: Uint32) -> Bool {
    for one in VmShared.Get().npcs {
      if one.npc == npc {
        return true;
      }
    }
    return false;
  }

  public static func TandemNpcRules_Jumped(checkedAt: Float, now: Float, rebuilt: Bool, placed: Bool, moved: Float, clockAt: Float, clock: Float) -> Bool {
    if checkedAt > 0.0 && now - checkedAt > 3.0 {
      return true;
    }
    if checkedAt > 0.0 && rebuilt {
      return true;
    }
    if placed && moved > 150.0 {
      return true;
    }
    return clockAt > 0.0 && clock - clockAt > 600.0;
  }

  public static func TandemNpcRules_Streamed(jumpedAt: Float, now: Float) -> Bool {
    return jumpedAt > 0.0 && now - jumpedAt < 60.0;
  }

  public static func TandemNpcRules_Orphan(dead: Bool, down: Bool, shared: Bool, since: Float, now: Float) -> TandemNpcSince {
    let answer: TandemNpcSince;
    answer.since = 0.0;
    answer.due = false;
    if dead || down || shared {
      return answer;
    }
    if since <= 0.0 {
      answer.since = now;
      return answer;
    }
    answer.since = since;
    answer.due = now - since >= 2.0;
    return answer;
  }

  public static func TandemNpcRules_BodyGone(kept: Bool, seenAt: Float, body: Bool, since: Float, now: Float) -> TandemNpcSince {
    let answer: TandemNpcSince;
    answer.since = 0.0;
    answer.due = false;
    if !kept || !(seenAt > 0.0) || body {
      return answer;
    }
    if since <= 0.0 {
      answer.since = now;
      return answer;
    }
    answer.since = since;
    answer.due = now - since >= 3.0;
    return answer;
  }

  public static func TandemNpcRules_DownHere(ready: Bool, dead: Bool, down: Bool, limp: Bool, here: Int32, held: Bool, since: Float, now: Float) -> TandemNpcSince {
    let answer: TandemNpcSince;
    answer.since = 0.0;
    answer.due = false;
    if !ready || dead || down || limp || here <= 0 {
      return answer;
    }
    if since <= 0.0 {
      answer.since = now;
      return answer;
    }
    answer.since = since;
    answer.due = !held && now - since >= 5.0;
    return answer;
  }

  // npcs::MissingFor (kSpawnRange 250 m, kMissing 2 s): 0 wait, 1 far,
  // 2 spawn, 3 spawn as a fallback (2 while streamed).
  public static func TandemNpcRules_MissingFor(lost: Bool, streamed: Bool, placed: Bool, distance: Float, first: Float, now: Float) -> Int32 {
    if lost {
      return 2;
    }
    if placed && distance > 250.0 {
      return 1;
    }
    if first < 0.0 {
      return 2;
    }
    if now - first < 2.0 {
      return 0;
    }
    return streamed ? 2 : 3;
  }

  public static func TandemNpcRules_Movable(ready: Bool, dead: Bool, down: Bool, seatWaits: Bool, seated: Bool) -> Bool {
    return ready && !dead && !down && !seatWaits && !seated;
  }

  public static func TandemNpcRules_OwnBody(gameBody: Bool, placed: Bool, movable: Bool, seen: Bool) -> Bool {
    return gameBody && !placed && movable && !seen;
  }

  public static func TandemNative_UnregisterPuppet(player: Uint32) -> Void {
    TandemVmSetStr("unregistered", TandemVmGetStr("unregistered") + s"\(player);");
  }

  public static func DynamicEntitySystem_CreateEntity(spec: ref<DynamicEntitySpec>) -> EntityID {
    TandemVmSetStr("created", TandemVmGetStr("created") + s"\(TDBID.ToStringDEBUG(spec.recordID)) at \(spec.position.X);");
    return EntityID.FromHash(77000ul + Cast<Uint64>(TandemVmGetInt("creates")));
  }
}

public class TandemVmTestNpcCheck {
  // A live proxy whose NPC the session no longer shares goes after 2 s; a
  // corpse stays where it fell.
  public static func TestOrphan() -> Void {
    VmScene.Reset();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    npcs.VmTestProxy(7u, EntityID.FromHash(0ul));
    let corpse = npcs.VmTestProxy(8u, EntityID.FromHash(0ul));
    corpse.dead = true;
    TandemVmSetInt("puppet:7", 30);
    npcs.VmTestCheck(1.0);
    TandemVmEqualStr(npcs.VmTestCounts(), "known 0 proxies 2", "not yet");
    npcs.VmTestCheck(3.0);
    TandemVmEqualStr(TandemVmGetStr("log"), "consistency: proxy 7 has no NPC on the host, removed", "said");
    TandemVmEqualStr(TandemVmGetStr("unregistered"), "30;", "its puppet's id let go");
    TandemVmEqualStr(npcs.VmTestCounts(), "known 0 proxies 1", "the corpse stays");
  }

  // What the session shares and we lack is spawned after 2 s, a fallback;
  // not before.
  public static func TestMissing() -> Void {
    VmScene.Reset();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    VmShared.Add(9u, 12.0);
    npcs.VmTestCheck(1.0);
    TandemVmEqualStr(TandemVmGetStr("created"), "", "not yet");
    npcs.VmTestCheck(2.0);
    TandemVmEqualStr(TandemVmGetStr("created"), "", "1 s: not yet");
    npcs.VmTestCheck(3.0);
    TandemVmEqualStr(TandemVmGetStr("created"), "Character.Test at 12;", "spawned where the record says");
    // (Said with what took its last proxy, none here, and where our V is.)
    let log = TandemVmGetStr("log");
    TandemVmAssert(StrBeginsWith(log, "consistency: proxy 9 was missing, spawned from the session's record (no proxy of it went before; our V "), s"said: \(log)");
    let fallback = TandemVmGetStr("fallback");
    TandemVmAssert(StrBeginsWith(fallback, "proxy respawned: proxy 9 was missing: spawned from the session's record (no proxy of it went before; our V "), s"a fallback: \(fallback)");
    TandemVmEqualStr(npcs.VmTestCounts(), "known 0 proxies 1", "a proxy now");
    npcs.VmTestCheck(4.0);
    TandemVmEqualStr(TandemVmGetStr("created"), "Character.Test at 12;", "once");
  }

  // A driver of ours handed over with its street car, both bodies gone
  // from our world (the traffic took them): no proxy and no fallback while
  // the car is away, the session's record a tick behind too; it comes with
  // the car's body, to be seated at its wheel (crossings 2026-12-24:
  // spawned beside the car's place, a fallback).
  public static func TestDriverGoneWithItsCar() -> Void {
    let npcs = TandemVmTestNpcCheck.Carried(578u);
    npcs.VmTestCheck(1.0);
    TandemVmEqualStr(TandemVmGetStr("created"), "", "not yet in the record: still waits");
    VmShared.Add(5u, 12.0);
    npcs.VmTestCheck(3.0);
    npcs.VmTestCheck(10.0);
    TandemVmEqualStr(TandemVmGetStr("created"), "", "its car away: waits");
    TandemVmEqualStr(TandemVmGetStr("fallback"), "", "expected: no fallback");
    VmScene.Car(9300ul, t"Vehicle.Test", new Vector4(12.0, 0.0, 0.0, 1.0));
    npcs.VmTestCheck(11.0);
    TandemVmEqualStr(TandemVmGetStr("created"), "Character.Test at 12;", "with its car's body");
    TandemVmEqualStr(npcs.VmTestSeatOf(5u), s"\(2147483648u | 578u) seat_front_left true", "to be seated at its wheel");
    TandemVmEqualStr(TandemVmGetStr("fallback"), "", "still no fallback");
  }

  // Out of its seat on its owner's game meanwhile (or its car dropped):
  // on foot, spawned by the next check, no fallback; never waiting for a
  // car it left.
  public static func TestCarriedGetsOut() -> Void {
    let npcs = TandemVmTestNpcCheck.Carried(579u);
    VmShared.Add(5u, 12.0);
    npcs.VmTestCheck(1.0);
    npcs.VmTestCheck(3.0);
    TandemVmEqualStr(TandemVmGetStr("created"), "", "in its car, away: waits");
    npcs.VmTestSeatEvent(5u, 0u, n"None");
    npcs.VmTestCheck(4.0);
    TandemVmEqualStr(TandemVmGetStr("created"), "Character.Test at 12;", "out of it: on foot");
    TandemVmEqualStr(npcs.VmTestSeatOf(5u), "0 None false", "no seat to take");
    TandemVmEqualStr(TandemVmGetStr("fallback"), "", "no fallback");
  }

  // Ours, handed over with no body here (our V jumped 97 m, below a long
  // move: pair-shared-anger-handover, 2026-12-26: 7 absent for 2.4 s, then
  // 7 fallbacks): its proxy comes with the next check that has it in the
  // session's record, once, no fallback.
  public static func TestHandedOverBlind() -> Void {
    let npcs = TandemVmTestNpcCheck.Blind();
    npcs.VmTestCheck(1.0);
    TandemVmEqualStr(TandemVmGetStr("created"), "", "not in the record yet: waits");
    VmShared.Add(5u, 88.0);
    npcs.VmTestCheck(2.0);
    TandemVmEqualStr(TandemVmGetStr("created"), "Character.Test at 88;", "the next check: its proxy");
    npcs.VmTestCheck(3.0);
    npcs.VmTestCheck(6.0);
    TandemVmEqualStr(TandemVmGetStr("created"), "Character.Test at 88;", "once");
    TandemVmEqualStr(TandemVmGetStr("fallback"), "", "no fallback");
  }

  // Out of our range: none, until our V is within it; no fallback.
  public static func TestHandedOverBlindFar() -> Void {
    let npcs = TandemVmTestNpcCheck.Blind();
    VmShared.Add(5u, 256.5);
    npcs.VmTestCheck(1.0);
    npcs.VmTestCheck(9.0);
    TandemVmEqualStr(TandemVmGetStr("created"), "", "far: none");
    VmScene.Player(1ul, new Vector4(20.0, 0.0, 0.0, 1.0));
    npcs.VmTestCheck(10.0);
    TandemVmEqualStr(TandemVmGetStr("created"), "Character.Test at 256.5;", "within range: at once");
    TandemVmEqualStr(TandemVmGetStr("fallback"), "", "no fallback");
  }

  // Its proxy spawned by the session's own word first: no second one. That
  // one lost later is a fallback again.
  public static func TestHandedOverBlindOwedOnce() -> Void {
    let npcs = TandemVmTestNpcCheck.Blind();
    let proxy = npcs.VmTestProxy(5u, EntityID.FromHash(9501ul));
    proxy.seenAt = 0.6;
    VmShared.Add(5u, 88.0);
    npcs.VmTestCheck(1.0);
    TandemVmEqualStr(TandemVmGetStr("created"), "", "it has one: none made");
    npcs.VmTestCheck(3.0);
    npcs.VmTestCheck(5.0);
    TandemVmEqualStr(TandemVmGetStr("created"), "Character.Test at 88;", "its body lost: spawned again");
    TandemVmEqualStr(TandemVmGetStr("fallback"), "proxy respawned: proxy 5 lost its body (ours)", "a fallback: it was really lost");
  }

  // Nobody shares it for 5 s (its taker refused it): owed no more.
  public static func TestHandedOverBlindForgotten() -> Void {
    let npcs = TandemVmTestNpcCheck.Blind();
    npcs.VmTestCheck(7.0);
    VmShared.Add(5u, 88.0);
    npcs.VmTestCheck(8.0);
    TandemVmEqualStr(TandemVmGetStr("created"), "", "as any other missing: 2 s first");
  }

  // Handed over in place, its body the game's own: the engine takes it back
  // once our V is gone (pair-input-check, 2026-12-26). One of ours follows,
  // no fallback.
  public static func TestTheGamesOwnBodyTakenBack() -> Void {
    let npcs = TandemVmTestNpcCheck.Blind();
    let proxy = npcs.VmTestProxy(5u, EntityID.FromHash(9501ul));
    proxy.native = true;
    proxy.seenAt = 0.6;
    VmShared.Add(5u, 88.0);
    npcs.VmTestCheck(1.0);
    npcs.VmTestCheck(3.0);
    npcs.VmTestCheck(5.0);
    TandemVmEqualStr(TandemVmGetStr("created"), "Character.Test at 88;", "one of ours");
    TandemVmEqualStr(TandemVmGetStr("fallback"), "", "no fallback");
  }

  // Ours, npc 5, its body gone from our world, handed to player 4.
  private static func Blind() -> ref<TandemNpcs> {
    VmScene.Reset();
    VmTandemSystem.Register();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    npcs.VmTestHandedIn(5u, EntityID.FromHash(9500ul), t"Character.Test");
    npcs.VmTestGive(5u, 4u);
    TandemVmEqualStr(npcs.VmTestCounts(), "known 0 proxies 0", "no body: no proxy yet");
    return npcs;
  }

  // Ours, npc 5 at the wheel of street car `car` (body 9300, gone with
  // it), handed to player 2 at 0.5 s.
  private static func Carried(car: Uint32) -> ref<TandemNpcs> {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    system.m_traffic = traffic;
    let shared = new TandemCar();
    shared.id = car;
    shared.body = EntityID.FromHash(9300ul);
    traffic.VmTestAdd(shared);
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    npcs.VmTestHandedIn(5u, EntityID.FromHash(9500ul), t"Character.Test");
    let known = npcs.VmTestFind(EntityID.FromHash(9500ul));
    known.seatVehicle = EntityID.FromHash(9300ul);
    known.seat = n"seat_front_left";
    known.seatOwner = 2147483648u | car;
    npcs.VmTestLost(5u, 2u, 0.5);
    TandemVmEqualStr(npcs.VmTestCounts(), "known 0 proxies 0", "no body: no proxy yet");
    return npcs;
  }

  // One beyond 250 m of our V waits, unshown and no fallback, however long
  // (pair-car-hack 2026-12-06: six at 253-257 m respawned as fallbacks);
  // our V within range of it, it is spawned at once, still no fallback.
  public static func TestMissingFar() -> Void {
    VmScene.Reset();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    VmShared.Add(9u, 256.5);
    npcs.VmTestCheck(1.0);
    npcs.VmTestCheck(3.0);
    npcs.VmTestCheck(10.0);
    TandemVmEqualStr(TandemVmGetStr("created"), "", "far: waits");
    TandemVmEqualStr(TandemVmGetStr("fallback"), "", "far: no fallback");
    VmScene.Player(1ul, new Vector4(20.0, 0.0, 0.0, 1.0));
    npcs.VmTestCheck(11.0);
    TandemVmEqualStr(TandemVmGetStr("created"), "Character.Test at 256.5;", "within range: at once");
    TandemVmEqualStr(TandemVmGetStr("fallback"), "", "within range: no fallback");
  }
}

// Follow: the events of the NPCs another game runs, on our proxies.
public abstract class VmStubsNpcFollow {
  // npcs::SpawnFor (kSpawnRange 250 m): 0 exists, 1 ours, 2 far, 3 show.
  public static func TandemNpcRules_SpawnFor(proxy: Bool, ours: Bool, placed: Bool, distance: Float) -> Int32 {
    if proxy {
      return 0;
    }
    if ours {
      return 1;
    }
    if placed && distance > 250.0 {
      return 2;
    }
    return 3;
  }

  // TandemVmSetInt("npcOwner", PLAYER) or ("npc owner", P): who runs a
  // proxy's NPC (0: nobody).
  public static func TandemRegions_OwnerOf(npc: Uint32) -> Uint32 {
    let owner = TandemVmGetInt("npcOwner");
    return Cast<Uint32>(owner != 0 ? owner : TandemVmGetInt("npc owner"));
  }

  // regions::Announcer: the top 8 bits, plus one.
  public static func TandemNpcRules_OwnerOr(owner: Uint32, npc: Uint32) -> Uint32 {
    return owner != 0u ? owner : npc / 16777216u + 1u;
  }

  public static func TandemNpcRules_WatchTwin(outranks: Bool, pending: Int32) -> Bool {
    return outranks && pending < 64;
  }
}

@addMethod(TandemNpcs)
public func VmTestEvent(kind: Int32, npc: Uint32, x: Float, amount: Float, flags: Int32, now: Float) -> Void {
  this.m_you = 2u;
  let event: TandemNpcEvent;
  event.kind = kind;
  event.npc = npc;
  event.record = t"Character.Test";
  event.appearance = n"default";
  event.x = x;
  event.y = 0.0;
  event.z = 0.0;
  event.i = 0.0;
  event.j = 0.0;
  event.k = 0.0;
  event.r = 1.0;
  event.reason = 0;
  event.player = 1u;
  event.amount = amount;
  event.flags = flags;
  this.FollowEvent(event, now);
}

@addMethod(TandemNpcs)
public func VmTestProxyHealth(npc: Uint32) -> String {
  let proxy = this.FindProxy(npc);
  return IsDefined(proxy) ? s"health \(proxy.health) protect \(proxy.protect) dead \(proxy.dead)" : "none";
}

public class TandemVmTestNpcFollow {
  // A spawn: its proxy where it was said; never two proxies of one NPC.
  public static func TestSpawnOnce() -> Void {
    VmScene.Reset();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    npcs.VmTestEvent(1, 9u, 12.0, 0.0, 0, 1.0);
    TandemVmEqualStr(TandemVmGetStr("created"), "Character.Test at 12;", "spawned where it was said");
    TandemVmEqualStr(npcs.VmTestCounts(), "known 0 proxies 1", "a proxy");
    npcs.VmTestEvent(1, 9u, 12.0, 0.0, 0, 1.1);
    TandemVmEqualStr(TandemVmGetStr("log"), "consistency: spawn of npc 9 ignored, its proxy exists", "said");
    TandemVmEqualStr(npcs.VmTestCounts(), "known 0 proxies 1", "one proxy");
  }

  // A spawn said beyond 250 m of our V is put off; within range by the
  // next check (it walked closer), it is spawned at once, no fallback.
  public static func TestSpawnPutOff() -> Void {
    VmScene.Reset();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    npcs.VmTestEvent(1, 9u, 260.0, 0.0, 0, 1.0);
    TandemVmEqualStr(TandemVmGetStr("created"), "", "put off");
    VmShared.Add(9u, 240.0);
    npcs.VmTestCheck(1.2);
    TandemVmEqualStr(TandemVmGetStr("created"), "Character.Test at 240;", "spawned at once where the record says");
    TandemVmEqualStr(TandemVmGetStr("fallback"), "", "no fallback");
  }

  // Its owner's health on the proxy, and whether its owner's game may kill
  // it (flag 1); its health at nothing is no death here: only its owner's
  // word kills a proxy (npcs.md, "Outcomes").
  public static func TestHealth() -> Void {
    VmScene.Reset();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    npcs.VmTestProxy(9u, EntityID.FromHash(0ul));
    npcs.VmTestEvent(4, 9u, 0.0, 0.4, 1, 2.0);
    TandemVmEqualStr(npcs.VmTestProxyHealth(9u), "health 0.4 protect true dead false", "its owner's health");
    npcs.VmTestEvent(4, 9u, 0.0, 0.0, 0, 2.5);
    TandemVmEqualStr(npcs.VmTestProxyHealth(9u), "health 0 protect false dead false", "no health, not dead");
  }
}
