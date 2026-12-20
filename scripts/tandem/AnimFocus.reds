// An NPC we run whose combat target is another V's puppet animates as one
// our V sees, wherever our camera is (research §13.228). The engine updates
// an NPC's animation graph only while the local camera sees it: the crowd out
// of sight ran no update in 5 s, and the Defender droid, fighting the
// partner's puppet behind a wall from our V, 72 in a whole fight. Its graph
// frozen, its right arm's look-at never reported Active, and vanilla's
// shooting pause (in our camera's frustum, the arm not yet aimed) held
// Placide's and the droid's fire for whole fights (§13.218). Our V never
// meets that: an NPC hidden from its camera is hidden from it.
//
// Forced the game's own way, through the AnimationSystemForcedVisibilityManager
// (GameObject.ToggleForcedVisibilityInAnimSystemEvent, final.reds:14229, as a
// continuous attack does for its NPC), under our own source name, and
// released when the NPC turns to another target, is no longer ours, dies or
// the session ends (a body detached clears its own, :11999).

public class TandemAnimFocus {
  private let m_game: GameInstance;
  // The NPCs forced, and those noted in the round under way.
  private let m_forced: array<EntityID>;
  private let m_seen: array<EntityID>;
  private let m_said: Bool;

  public static func Source() -> CName {
    return n"tandem_puppet_target";
  }

  public func Start(game: GameInstance) -> Void {
    this.m_game = game;
  }

  // Each NPC around our V, each sharing round (TandemNpcs.Share, game
  // thread): `ours`, one we run; `you`, our player id (0: the recorder,
  // solo, no puppet).
  public func Note(npc: ref<NPCPuppet>, ours: Bool, you: Uint32) -> Void {
    if !ours || you == 0u || !IsDefined(npc) || npc.IsDead() || !TandemAnimFocus.FightsPuppet(npc) {
      return;
    }
    let id = npc.GetEntityID();
    ArrayPush(this.m_seen, id);
    if !ArrayContains(this.m_forced, id) {
      ArrayPush(this.m_forced, id);
      GameObject.ToggleForcedVisibilityInAnimSystemEvent(npc, TandemAnimFocus.Source(), true);
      if !this.m_said {
        this.m_said = true;
        TandemNative.Log(s"anim focus: npc \(EntityID.ToDebugStringDecimal(id)) fights a puppet: animated as one our V sees (the first this session)");
      } else {
        TandemNative.LogDebug(s"anim focus: npc \(EntityID.ToDebugStringDecimal(id)) fights a puppet: animated as one our V sees");
      }
    }
  }

  // The round's end: a forced NPC not noted in it is released.
  public func Round() -> Void {
    let kept: array<EntityID>;
    for id in this.m_forced {
      if ArrayContains(this.m_seen, id) {
        ArrayPush(kept, id);
      } else {
        this.Release(id);
      }
    }
    this.m_forced = kept;
    ArrayClear(this.m_seen);
  }

  public func End() -> Void {
    for id in this.m_forced {
      this.Release(id);
    }
    ArrayClear(this.m_forced);
    ArrayClear(this.m_seen);
    this.m_said = false;
  }

  private func Release(id: EntityID) -> Void {
    let npc = GameInstance.FindEntityByID(this.m_game, id) as GameObject;
    if IsDefined(npc) {
      GameObject.ToggleForcedVisibilityInAnimSystemEvent(npc, TandemAnimFocus.Source(), false);
      TandemNative.LogDebug(s"anim focus: npc \(EntityID.ToDebugStringDecimal(id)) released");
    }
  }

  private static func FightsPuppet(npc: ref<NPCPuppet>) -> Bool {
    let ai = npc.GetAIControllerComponent();
    let target: wref<GameObject> = null;
    if IsDefined(ai) {
      target = FromVariant<wref<GameObject>>(ai.GetBehaviorArgument(n"CombatTarget"));
    }
    return TandemThreats.IsPuppet(target);
  }
}
