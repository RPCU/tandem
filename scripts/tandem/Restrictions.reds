// Story restrictions (docs/architecture/story.md, "Restrictions"; engine
// facts: docs/research/engine/story.md §13.45). The quest runs on the host
// only, so the gameplay restrictions its story puts on the host's V (no
// weapons, no sprint, no jump, forced walk, no vehicle, no quickhacks...)
// are the host's alone. Here:
//   - the host reports the GameplayRestriction status effects of its V that
//     a guest beside it must share (TandemStory.SendRestrictions);
//   - a guest in the host's story moment (core/story.hpp Posture) wears the
//     same effects on its own V, by the same records, so the game holsters
//     and restricts it the game's way; it takes off only what it put on;
//   - the host refuses a guest's hits, takedowns and quickhacks on the
//     scene's actors while its V is in that moment (a backstop).
//   - a guest's V free to act wears nothing with no reason left (the user,
//     2027-01-02: "else a guest can be just locked of everything"): what its
//     own story, which waits, left on it goes as it arrives (LiftOwn), and
//     what slips through is looked for once a second (LiftStray; the rule:
//     core story::Locks). story.md, "A guest's locks".
// Names checked against the 2.50 scripts (final.reds lines in the comments).

public class TandemRestrictions {
  private let m_game: GameInstance;
  private let m_story: wref<TandemStorySystem>;
  // Host: when we last looked at our V, whether it has story restrictions on
  // (that last look) and its scene tier.
  private let m_lastScan: Float;
  private let m_restricted: Bool;
  private let m_tier: Int32;
  // Host: ... one of them is more than a quest keeps for hours; its fist fight.
  private let m_holds: Bool;
  private let m_duel: Bool;
  // Host: when a guest's act was last refused for our peace (AtPeace).
  private let m_peaceSaid: Float;
  // Guest: when we last checked the moment, whether its notice was shown,
  // and the effects we took off lately (their removal is not a loss).
  private let m_lastCheck: Float;
  private let m_noticed: Bool;
  private let m_removed: array<TweakDBID>;
  private let m_removedAt: array<Float>;
  private let m_lastStray: Float;
  private let m_straySaid: array<TweakDBID>;

  public func Start(game: GameInstance, story: ref<TandemStorySystem>) -> Void {
    this.m_game = game;
    this.m_story = story;
  }

  private func Now() -> Float {
    return EngineTime.ToFloat(GameInstance.GetSimTime(this.m_game));
  }

  // ---- which effects ----

  // A gameplay restriction: what PlayerPuppet.OnStatusEffectApplied hands
  // to PlayerGameplayRestrictions (final.reds:43931, the tag
  // GameplayRestriction; removed the same way, :44490).
  public static func IsRestriction(record: wref<StatusEffect_Record>) -> Bool {
    return IsDefined(record) && record.GameplayTagsContains(n"GameplayRestriction");
  }

  // One a guest beside the host shares: the story's rule on the place, not
  // what holds the host's own body or camera (NoMovement, NoCameraControl,
  // ForceCrouch, camera animations and breathing), its menus and fast
  // travel, nor what its own activity puts on (a body carried, a call, a
  // braindance, a time skip, focus mode, driving in combat, a locker), nor
  // a contest's (a fist fight, a shooting competition: its starter's alone,
  // the others watch with what they carry, Contests.reds), nor the phone: a
  // guest's keeps nothing from the host's story, and is how it joins and leaves
  // the host's calls.
  public static func IsShared(record: wref<StatusEffect_Record>) -> Bool {
    if !TandemRestrictions.IsRestriction(record) {
      return false;
    }
    if record.GameplayTagsContains(n"CameraAnimation") || record.GameplayTagsContains(n"Breathing") {
      return false;
    }
    // The body or camera held, the V's own activity, its seat in a quest's
    // ride (core's records::KindsOf, by id and tags: TweakDB keeps no
    // names; 1 kMode, 2 kActivity, 128 kRide).
    let kinds = TandemRestrictions.Kinds(record);
    return (kinds & 131) == 0 && kinds != 4;
  }

  // The host's own seat in a ride its quest runs (NoDriving,
  // VehicleBlockExit, VehicleNoInteraction, VehicleScene...: records::kRide):
  // a moment of the host's, never worn by a guest. On a guest that follows
  // in a car of its own (transit.md, "Follow": nothing is done to its V)
  // NoDriving took the wheel away and VehicleBlockExit locked it in
  // (story-audit.md, finding 1).
  public static func IsRide(record: wref<StatusEffect_Record>) -> Bool {
    return TandemRestrictions.IsRestriction(record) && (TandemRestrictions.Kinds(record) & 131) == 128;
  }

  // What the rules make of a status effect record (TandemRecords.Kinds).
  public static func Kinds(record: wref<StatusEffect_Record>) -> Int32 {
    if !IsDefined(record) {
      return 0;
    }
    let tags = record.GameplayTags();
    return TandemRecords.Kinds(record.GetID(), tags);
  }

  // The phone kept away (NoPhone, PhoneInterrupted: a save can hold them for
  // hours of free roam): no moment by itself (a host driving off was "a
  // moment's ride" its guest was made to watch: 2026-11-22).
  public static func PhoneOnly(record: wref<StatusEffect_Record>) -> Bool {
    return (TandemRestrictions.Kinds(record) & 4) != 0;
  }

  // Weapons away: the restrictions the game answers by holstering or
  // blocking the weapon wheel (NoCombat, final.reds:246203 and 540443;
  // NoWeapons, :540826; fists or melee only, :246185).
  public static func KeepsWeaponsAway(effect: TweakDBID) -> Bool {
    let record = TweakDBInterface.GetStatusEffectRecord(effect);
    return (TandemRestrictions.Kinds(record) & 8) != 0;
  }

  // Kept for hours, wherever V goes: the phone, the clock, the summons
  // (records::kPhone, kLoose).
  public static func Loose(record: wref<StatusEffect_Record>) -> Bool {
    return (TandemRestrictions.Kinds(record) & 260) != 0;
  }

  // ---- host ----

  // Our story keeps something from our V; `Holds`: more than what is kept for hours.
  public func Kept() -> Bool {
    return this.m_restricted;
  }

  public func Holds() -> Bool {
    return this.m_holds;
  }

  // Four times a second (TandemStorySystem.HostTick): the restrictions on
  // our V that a guest beside it shares, sent when they change.
  public func HostTick(now: Float, tier: Int32) -> Void {
    if now - this.m_lastScan < 0.25 {
      return;
    }
    this.m_lastScan = now;
    this.m_tier = tier;
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    let effects: array<ref<StatusEffect>>;
    GameInstance.GetStatusEffectSystem(this.m_game).GetAppliedEffects(player.GetEntityID(), effects);
    let ids: array<TweakDBID>;
    let sources = "";
    // Our seat in a quest's ride is held (not sent: IsRide).
    let ride = false;
    let holds = false;
    let duel = false;
    for effect in effects {
      let record = effect.GetRecord();
      let ours = TandemRestrictions.IsRide(record) || TandemRestrictions.IsShared(record);
      holds = holds || ours && !TandemRestrictions.Loose(record);
      duel = duel || record.GameplayTagsContains(n"FistFight");
      if TandemRestrictions.IsRide(record) {
        ride = true;
      } else if TandemRestrictions.IsShared(record) && !ArrayContains(ids, record.GetID()) {
        ArrayPush(ids, record.GetID());
        // Not Codeware's StatusEffect.sourcesData: its elements are class
        // values without a ref, and indexing one in script overwrites the
        // VM's native frame (the game crashed in the first car ride,
        // engine/story.md).
        sources += s" \(TandemNames.Of(record.GetID()))";
      }
    }
    // Hands kept empty by our scene or our quest (the upper body state
    // machine in ForceEmptyHands, final.reds:540449; a safe zone's is not
    // ours to share: the guest's world has its own, :46240): for a guest
    // the game's way is NoCombat, which holsters it (:540443).
    let psm = player.GetPlayerStateMachineBlackboard();
    let emptyHands = psm.GetInt(GetAllBlackboardDefs().PlayerStateMachine.UpperBody) == 5
      && psm.GetInt(GetAllBlackboardDefs().PlayerStateMachine.Zones) != 2
      && (tier >= 2 || GameInstance.GetQuestsSystem(this.m_game).GetFact(n"ForceEmptyHands") > 0);
    if emptyHands && !ArrayContains(ids, t"GameplayRestriction.NoCombat") {
      ArrayPush(ids, t"GameplayRestriction.NoCombat");
      sources += " GameplayRestriction.NoCombat (hands forced empty)";
    }
    this.m_restricted = ArraySize(ids) > 0 || ride;
    this.m_holds = holds;
    this.m_duel = duel;
    if TandemStory.SendRestrictions(ids) {
      if ArraySize(ids) > 0 {
        TandemNative.Log(s"story: our restrictions for the guests (tier \(tier)):\(sources)");
      } else {
        TandemNative.Log("story: our restrictions lifted");
      }
    }
  }

  // Our V is in a restricted story moment: in a scene, or with story
  // restrictions on.
  public func HostMoment() -> Bool {
    return this.m_restricted || this.m_tier >= 2;
  }

  // The host's backstop (Outcomes.reds, Takedowns.reds, Hacks.reds, Npcs.reds;
  // the rule: core/story.hpp Backstop): while our V is in a restricted
  // moment, a guest's strike, takedown or quickhack on one of the scene's
  // actors (scene replay's cast, or an NPC in a scene that the quest marks
  // or keeps alive) is refused, and said in the log once a second for each
  // kind. A guest outside the moment fighting elsewhere is the combat
  // path's, as always.
  public func RefusesHit(body: ref<ScriptedPuppet>, npc: Uint32, player: Uint32, what: String) -> Bool {
    return this.Refuses(body, npc, player, 0, "hit", what);
  }

  public func RefusesTakedown(body: ref<ScriptedPuppet>, npc: Uint32, player: Uint32, what: String) -> Bool {
    return this.Refuses(body, npc, player, 1, "hit", what);
  }

  // A quickhack: its upload (NpcHack) and every effect it lands (NpcEffect
  // tagged Quickhack); its damage ticks come as strikes.
  public func RefusesHack(body: ref<ScriptedPuppet>, npc: Uint32, player: Uint32, what: String) -> Bool {
    return this.Refuses(body, npc, player, 2, "quickhack", what);
  }

  // act: story::GuestAct (0 strike, 1 takedown, 2 quickhack).
  private func Refuses(body: ref<ScriptedPuppet>, npc: Uint32, player: Uint32, act: Int32, kind: String, what: String) -> Bool {
    if !IsDefined(body) || !TandemNative.IsHost() {
      return false;
    }
    let moment = this.HostMoment();
    let cast = moment && TandemStory.SceneCasts(npc);
    let questNpc = false;
    let kept = false;
    let inScene = false;
    if moment && !cast {
      let id = body.GetEntityID();
      let scenes = GameInstance.GetSceneSystem(this.m_game).GetScriptInterface();
      let gods = GameInstance.GetGodModeSystem(this.m_game);
      // GameObject.IsQuest (final.reds:13517), GodModeSystem (:87673),
      // IsEntityInScene (:193151).
      questNpc = body.IsQuest();
      kept = gods.HasGodMode(id, gameGodModeType.Immortal) || gods.HasGodMode(id, gameGodModeType.Invulnerable);
      inScene = IsDefined(scenes) && scenes.IsEntityInScene(id);
    }
    let verdict = TandemStory.BackstopRefuses(moment, cast, questNpc, kept, inScene, act);
    if verdict == 2 {
      TandemNative.Log(s"story: refused a guest's \(kind) during the host's scene (player \(player), NPC \(npc), \(what))");
    }
    return verdict != 0 || this.AtPeace(body, npc, player, kind);
  }

  // Nobody but our own enemies, while we are at peace in our quest: a guest's
  // shot in a lobby made it a fight of ours (the user, 2027-01-02). Our quest's
  // people never, nor our opponent in a fist fight.
  private func AtPeace(body: ref<ScriptedPuppet>, npc: Uint32, player: Uint32, kind: String) -> Bool {
    let ours = GetPlayer(this.m_game);
    let hostile = !IsDefined(ours) || Equals(GameObject.GetAttitudeBetween(body, ours), EAIAttitude.AIA_Hostile);
    let refused = TandemStory.PeaceRefuses(this.m_story.OurQuest(), IsDefined(ours) && ours.IsInCombat(), this.m_tier, this.m_duel, hostile, body.IsQuest());
    if refused && this.Now() - this.m_peaceSaid >= 1.0 {
      this.m_peaceSaid = this.Now();
      TandemNative.Log(s"story: refused a guest's \(kind) on one our quest keeps (player \(player), NPC \(npc))");
    }
    return refused;
  }

  // ---- guest ----

  // Four times a second (TandemStorySystem.UpdateHolds): in the host's
  // moment or not, what to put on our V and take off. `holds`: what the
  // host's scene tier asks for (weapons lowered, invulnerable).
  public func GuestTick(now: Float, holds: array<TweakDBID>) -> Void {
    if now - this.m_lastCheck < 0.25 {
      return;
    }
    this.m_lastCheck = now;
    let player = GetPlayer(this.m_game);
    let story = this.m_story;
    if !IsDefined(player) || !IsDefined(story) {
      return;
    }
    let host = story.HostPlayer();
    // In the host's moment or not: the posture's word (core story::Posture,
    // asked by Spectate.reds just before: grouped, in this world, within the
    // moment's area, not watching it).
    let before = this.Wearing(story);
    this.CheckHeld(player, holds);
    let apply = TandemStory.RestrictUpdate(holds);
    let weapons = false;
    for effect in apply {
      if this.PutOn(player, effect) && TandemRestrictions.KeepsWeaponsAway(effect) {
        weapons = true;
      }
    }
    this.TakeOffRemoved(player);
    this.LiftStray(player, story, now);
    // A short notice when the moment first restricts us (once per moment).
    if !TandemStory.RestrictInMoment() && !this.Wearing(story) {
      this.m_noticed = false;
    } else if !this.m_noticed && !before && this.Wearing(story) {
      this.m_noticed = true;
      let name = story.NameOf(host);
      story.Notice(weapons ? "Story-RestrictHolstered" : "Story-RestrictSlow", name);
    }
  }

  // What the ledger holds and our V no longer wears (a fast travel's sweep, a
  // cleanse, whatever no callback of ours said): put on again below.
  private func CheckHeld(player: ref<PlayerPuppet>, holds: array<TweakDBID>) -> Void {
    let wanted = TandemStory.RestrictHostSet();
    for hold in holds {
      ArrayPush(wanted, hold);
    }
    for effect in wanted {
      if TandemStory.RestrictHolds(effect) && !StatusEffectSystem.ObjectHasStatusEffect(player, effect) {
        TandemStory.RestrictGone(effect);
      }
    }
  }

  // ---- guest: nothing without a reason ----

  // Our V does something the game's own restrictions come and go with, or is
  // not ours to move now: they are judged once it is free.
  // script logic: gathers one answer for core (LockFacts.busy), no rule.
  private func Busy(player: ref<PlayerPuppet>) -> Bool {
    let psm = player.GetPlayerStateMachineBlackboard();
    let defs = GetAllBlackboardDefs().PlayerStateMachine;
    let doing = psm.GetBool(defs.Carrying) || psm.GetBool(defs.IsControllingDevice) || psm.GetBool(defs.IsUIZoomDevice) || psm.GetInt(defs.Swimming) != 0 || psm.GetInt(defs.Takedown) != 0;
    let held = PlayerPuppet.GetSceneTier(player) > 1 || VehicleComponent.IsMountedToVehicle(this.m_game, player) || GameInstance.GetWorkspotSystem(this.m_game).IsActorInWorkspot(player);
    let revive = TandemRevive.Of(this.m_game);
    let down = player.IsDead() || (IsDefined(revive) && revive.IsDown());
    let away = TandemElsewhere.Inside(this.m_game) || TandemTravel.OnTheWay(this.m_game) || TandemOptics.Looking(this.m_game) != 0u || this.m_story.WatchesHost();
    return doing || held || down || away || TandemScreens.Up(this.m_game);
  }

  // What the rule is asked about (core story::LockFacts).
  private func Facts(player: ref<PlayerPuppet>, story: ref<TandemStorySystem>) -> Int32 {
    let facts = story.Mirroring() ? 1 : 0;
    facts += story.Apart() ? 2 : 0;
    facts += this.Busy(player) ? 4 : 0;
    let phone = TandemPhone.Phone(this.m_game);
    facts += story.InHostCall() || IsDefined(phone) && phone.TandemOwnCallUp() ? 8 : 0;
    facts += TandemContests.InFight(player) || StatusEffectSystem.ObjectHasStatusEffectWithTag(player, n"ShootingRangeCompetition") ? 16 : 0;
    return facts;
  }

  // The net under every other rule, once a second: a restriction on a V free to
  // act with no reason left (or a quest's own lock on its fast travel) is
  // lifted, and registered: something else should have.
  private func LiftStray(player: ref<PlayerPuppet>, story: ref<TandemStorySystem>, now: Float) -> Void {
    if !story.Mirroring() || now - this.m_lastStray < 1.0 && now >= this.m_lastStray {
      return;
    }
    this.m_lastStray = now;
    let worn = this.Worn(player);
    let lock = this.TravelLock(player);
    if ArraySize(worn) == 0 && !IsNameValid(lock) {
      return;
    }
    let stray = TandemStory.LocksStray(worn, lock, this.Facts(player, story), now);
    for index in stray {
      if index < ArraySize(worn) {
        StatusEffectHelper.RemoveStatusEffect(player, worn[index]);
        this.SayStray(worn[index], TandemNames.Of(worn[index]));
      } else {
        FastTravelSystem.ManageFastTravelLock(true, lock, this.m_game);
        this.SayStray(TDBID.None(), s"lock on fast travel \(NameToString(lock))");
      }
    }
  }

  // The restrictions our V wears, each once.
  private func Worn(player: ref<PlayerPuppet>) -> array<TweakDBID> {
    let effects: array<ref<StatusEffect>>;
    GameInstance.GetStatusEffectSystem(this.m_game).GetAppliedEffects(player.GetEntityID(), effects);
    let worn: array<TweakDBID>;
    for effect in effects {
      let record = effect.GetRecord();
      // (No car to call: the game's own, by the place our V stands in; it put it
      // back at once, nine times in 45 s in Konpeki's room, 2027-01-02.)
      if TandemRestrictions.IsRestriction(record) && record.GetID() != t"GameplayRestriction.VehicleNoSummoning" && !ArrayContains(worn, record.GetID()) {
        ArrayPush(worn, record.GetID());
      }
    }
    return worn;
  }

  // A quest's own lock on our fast travel (None: none). A restriction's goes
  // with the restriction.
  private func TravelLock(player: ref<PlayerPuppet>) -> CName {
    let travel = GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"FastTravelSystem") as FastTravelSystem;
    return IsDefined(travel) && !StatusEffectSystem.ObjectHasStatusEffectWithTag(player, n"BlockFastTravel") ? travel.TandemQuestLock() : n"None";
  }

  // Registered once each: one that keeps coming back is one fault.
  private func SayStray(id: TweakDBID, name: String) -> Void {
    TandemNative.Log(s"story: \(name) lifted: nothing had it on our V any more");
    if !ArrayContains(this.m_straySaid, id) {
      ArrayPush(this.m_straySaid, id);
      TandemDegraded.Fallback("stray lock", s"\(name) on our V with no reason left: lifted");
    }
  }

  // We wear something of the host's moment now (its set, while in it).
  private func Wearing(story: ref<TandemStorySystem>) -> Bool {
    if !TandemStory.RestrictInMoment() {
      return false;
    }
    for effect in TandemStory.RestrictHostSet() {
      if TandemStory.RestrictOurs(effect) {
        return true;
      }
    }
    return false;
  }

  // One effect on our V, by its record: never over one our own game put on
  // (that one stays theirs). True when we applied it.
  private func PutOn(player: ref<PlayerPuppet>, effect: TweakDBID) -> Bool {
    if StatusEffectSystem.ObjectHasStatusEffect(player, effect) {
      TandemStory.RestrictTheirs(effect);
      TandemNative.Log(s"story: \(TandemNames.Of(effect)) is already our own: left to our game");
      return false;
    }
    // One stack, no instigator (StatusEffectHelper.ApplyStatusEffect,
    // final.reds:168952): what the game's own restrictions do.
    StatusEffectHelper.ApplyStatusEffect(player, effect);
    TandemNative.Log(s"story: \(TandemNames.Of(effect)) on, with the host's moment");
    return true;
  }

  // The restrictions our own game left on our V, off; the host's moment's
  // stay. `weapons`: NoCombat alone, as for a V that does something of its own
  // (`arrived`: whatever it did, it did elsewhere). How many went.
  public func LiftOwn(player: ref<PlayerPuppet>, weapons: Bool, arrived: Bool) -> Int32 {
    let alone = weapons || !arrived && this.Busy(player);
    let effects: array<ref<StatusEffect>>;
    GameInstance.GetStatusEffectSystem(this.m_game).GetAppliedEffects(player.GetEntityID(), effects);
    let lifted = 0;
    for effect in effects {
      let record = effect.GetRecord();
      if TandemRestrictions.IsRestriction(record) && !TandemStory.RestrictOurs(record.GetID()) && (!alone || record.GetID() == t"GameplayRestriction.NoCombat") {
        StatusEffectHelper.RemoveStatusEffect(player, record.GetID());
        TandemNative.Log(s"story: \(TandemNames.Of(record.GetID())) off, our own story's, which waits");
        lifted += 1;
      }
    }
    return lifted;
  }

  // What we put on and no longer want: one stack off (the game's own
  // counted removals do the same, final.reds:282700), so a stack our game
  // added meanwhile stays.
  private func TakeOffRemoved(player: ref<PlayerPuppet>) -> Void {
    let now = this.Now();
    for effect in TandemStory.RestrictRemovals() {
      if IsDefined(player) && StatusEffectSystem.ObjectHasStatusEffect(player, effect) {
        GameInstance.GetStatusEffectSystem(this.m_game).RemoveStatusEffect(player.GetEntityID(), effect, 1u);
      }
      ArrayPush(this.m_removed, effect);
      ArrayPush(this.m_removedAt, now);
      TandemNative.Log(s"story: \(TandemNames.Of(effect)) off");
    }
    // Our own removals are forgotten after a second.
    let i = ArraySize(this.m_removedAt) - 1;
    while i >= 0 {
      if now - this.m_removedAt[i] > 1.0 {
        ArrayErase(this.m_removed, i);
        ArrayErase(this.m_removedAt, i);
      }
      i -= 1;
    }
  }

  // The session is over, or the host is gone: everything we put on goes.
  public func Leave() -> Void {
    TandemStory.RestrictLift();
    this.TakeOffRemoved(GetPlayer(this.m_game));
    this.m_noticed = false;
    ArrayClear(this.m_straySaid);
  }

  // Our V got a restriction (PlayerPuppet.OnStatusEffectApplied, Story.reds'
  // wrap). One we put on, applied again by someone else: if it did not
  // stack (one stack: our own game refreshed it), it is theirs now and stays
  // when we go.
  public func OnApplied(record: wref<StatusEffect_Record>, isNew: Bool) -> Void {
    if isNew || !IsDefined(record) || !TandemStory.RestrictOurs(record.GetID()) {
      return;
    }
    let player = GetPlayer(this.m_game);
    let effect = IsDefined(player) ? StatusEffectHelper.GetStatusEffectByID(player, record.GetID()) : null;
    if IsDefined(effect) && effect.GetStackCount() <= 1u {
      TandemStory.RestrictTheirs(record.GetID());
      TandemNative.Log(s"story: \(TandemNames.Of(record.GetID())) put on again by our game: left to it");
    }
  }

  // Our V lost a restriction we hold (its own quest, a cleanse, the game's
  // RemoveAllGameplayRestrictions on a fast travel, final.reds:50417): put
  // on again at the next check if the moment still wants it.
  public func OnRemoved(record: wref<StatusEffect_Record>, isFinal: Bool) -> Void {
    if !isFinal || !IsDefined(record) || !TandemStory.RestrictHolds(record.GetID())
      || ArrayContains(this.m_removed, record.GetID()) {
      return;
    }
    TandemStory.RestrictGone(record.GetID());
    TandemNative.Log(s"story: \(TandemNames.Of(record.GetID())) went (not by us)");
  }

  // tools/game.sh cmd story restrict: what is on, ours and the host's.
  public func Report() -> Void {
    let host = "";
    for effect in TandemStory.RestrictHostSet() {
      host += s" \(TandemNames.Of(effect))\(TandemStory.RestrictOurs(effect) ? "*" : "")";
    }
    TandemNative.Log(s"story: restrictions: host moment \(this.HostMoment()), in the host's moment \(TandemStory.RestrictInMoment()), the host's set (* ours):\(host)");
  }
}
