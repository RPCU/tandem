// The id of a body or an item as another game is told it: its entity's hash.
// Taken from a call's result it was one value for all (research re.md
// §13.453; #1110, 0.4.0): two props of a scene one, a device's hit nobody's.
// (HostWorld.reds had it too: GlobalHash, which HostWorld.reds' tests replace.)

public abstract class VmStubsEntityKeys {
  public static func TandemStory_SceneProp(key: Uint64, record: TweakDBID, holderNpc: Uint32, holderPlayer: Uint32, leftHand: Bool) -> Void {
    TandemVmSetStr("props", TandemVmGetStr("props") + s"\(key) npc \(holderNpc) \(leftHand ? "left" : "right"); ");
  }

  public static func TandemStory_ScenePlaced(key: Uint64, entity: Uint64, appearance: CName, x: Float, y: Float, z: Float, i: Float, j: Float, k: Float, r: Float) -> Void {
    TandemVmSetStr("placed", TandemVmGetStr("placed") + s"\(key) at \(x); ");
  }

  public static func TandemStory_PathHash(path: ResRef) -> Uint64 {
    return 77ul;
  }

  public static func Entity_GetTemplatePath() -> ResRef {
    let path: ResRef;
    return path;
  }

  public static func IAttack_Create(context: AttackInitContext) -> ref<IAttack> {
    return new VmAttack();
  }

  public static func gameAttackComputed_SetAttackValue(newValue: Float, opt damageType: gamedataDamageType) -> Void {}

  // (Outcomes.reds PoolsOnly: a strike of nobody this game knows.)
  public static func TandemFight_StrikeLoss(health: Float, maxHealth: Float, damage: Float, flags: Int32, minHealth: Float, immortal: Bool) -> Float {
    TandemVmSetStr("queued", TandemVmGetStr("queued") + "health alone, nobody's hit; ");
    return 0.0;
  }

  public static func TandemFight_StrikeKills(flags: Int32, loss: Float, health: Float, immortal: Bool, defeatFirst: Bool) -> Bool {
    return false;
  }

  // A hit queued: who struck, and from what.
  public static func DamageSystem_QueueHitEvent(evt: ref<gameHitEvent>, receiver: wref<GameObject>) -> Void {
    let by = evt.attackData.GetInstigator().GetEntityID();
    let from = evt.attackData.GetSource().GetEntityID();
    let on = receiver.GetEntityID();
    TandemVmSetStr("queued", TandemVmGetStr("queued") + s"\(EntityID.ToHash(on)) by \(EntityID.ToHash(by)) from \(EntityID.ToHash(from)); ");
  }
}

// What each body holds in its right hand slot ("held <hash>").
public class VmHeldHands extends TransactionSystem {
  public func GetItemInSlot(obj: ref<GameObject>, slotID: TweakDBID) -> ref<ItemObject> {
    let id = obj.GetEntityID();
    return slotID == t"AttachmentSlots.WeaponRight" ? TandemVmGet(s"held \(EntityID.ToHash(id))") as ItemObject : null;
  }
}

public class VmSceneNow extends SceneSystemInterface {
  public func IsEntityInScene(entityID: EntityID) -> Bool {
    return true;
  }
}

@addMethod(TandemScenes)
public func VmTestProps(actors: array<Uint32>, bodies: array<ref<GameObject>>, items: array<EntityID>) -> Void {
  this.m_propSeen = items;
  this.HostProps(actors, bodies, new VmSceneNow(), GetPlayer(this.m_game));
}

@addMethod(TandemOutcomes)
public func VmTestTakeNpcStrike(event: TandemFightEvent, body: ref<ScriptedPuppet>, npcs: ref<TandemNpcs>) -> Void {
  this.TakeNpcStrike(event, body, npcs);
}

public class TandemVmTestEntityKeys {
  private static func Item(hash: Uint64, at: Vector4) -> EntityID {
    let item = new ItemObject();
    TandemVmSetNative(item, "item", ToVariant(ItemID.FromTDBID(t"Items.Test")));
    TandemVmPlace(item, EntityID.FromHash(hash), at, 0.0);
    return EntityID.FromHash(hash);
  }

  // Two people of a scene, each with an object of it (the second's right hand
  // holds a gun already), and two more set down: four things, each its own.
  public static func TestTwoPropsOfAScene() -> Void {
    VmScene.Reset();
    TandemVmSet("GetTransactionSystem", new VmHeldHands());
    VmScene.Player(1ul, new Vector4(50.0, 0.0, 0.0, 1.0));
    let actors: array<Uint32> = [11u, 12u];
    let bodies: array<ref<GameObject>>;
    ArrayPush(bodies, VmScene.Npc(501ul, t"Character.Test", new Vector4(0.0, 0.0, 0.0, 1.0)));
    ArrayPush(bodies, VmScene.Npc(502ul, t"Character.Test", new Vector4(6.0, 0.0, 0.0, 1.0)));
    TandemVmSet("held 502", new ItemObject());
    let items: array<EntityID>;
    ArrayPush(items, TandemVmTestEntityKeys.Item(601ul, new Vector4(0.5, 0.0, 1.0, 1.0)));
    ArrayPush(items, TandemVmTestEntityKeys.Item(602ul, new Vector4(6.5, 0.0, 1.0, 1.0)));
    ArrayPush(items, TandemVmTestEntityKeys.Item(603ul, new Vector4(20.0, 0.0, 1.0, 1.0)));
    ArrayPush(items, TandemVmTestEntityKeys.Item(604ul, new Vector4(24.0, 0.0, 1.0, 1.0)));
    let scenes = new TandemScenes();
    scenes.VmTestProps(actors, bodies, items);
    TandemVmEqualStr(TandemVmGetStr("props"), "601 npc 11 right; 602 npc 12 left; ", "each in its own hand, by its own key");
    TandemVmEqualStr(TandemVmGetStr("placed"), "603 at 20; 604 at 24; ", "each where it stands, by its own key");
  }

  // Two turrets of ours, each hit someone another game runs: its owner's game
  // finds its own copy of the one that did, and the hit goes through its
  // pipeline as any other (else it knew none: health taken, no reaction, and
  // nobody the killer). Nobody's V struck: none is paid for it (NoteHitBy 0).
  public static func TestADevicesHitNamesIt() -> Void {
    VmScene.Reset();
    let game = GetGameInstance();
    VmScene.Player(1ul, new Vector4(50.0, 0.0, 0.0, 1.0));
    let one = new VmDevice();
    let other = new VmDevice();
    TandemVmPlace(one, EntityID.FromHash(701ul), new Vector4(5.0, 0.0, 0.0, 1.0), 0.0);
    TandemVmPlace(other, EntityID.FromHash(702ul), new Vector4(9.0, 0.0, 0.0, 1.0), 0.0);
    let struck = VmScene.Npc(501ul, t"Character.Test", new Vector4(0.0, 0.0, 0.0, 1.0));
    // What we send.
    let first = TandemCombat.SourceOf(game, 3, one, null);
    let second = TandemCombat.SourceOf(game, 3, other, null);
    // What the owner's game makes of it.
    let outcomes = new TandemOutcomes();
    let npcs = new TandemNpcs();
    npcs.Start(game);
    let event: TandemFightEvent;
    event.kind = 1;
    event.npc = 11u;
    event.player = 2u;
    event.damage = 20.0;
    event.flags = 2048;
    event.zone = 255;
    event.source = first;
    outcomes.VmTestTakeNpcStrike(event, struck, npcs);
    event.source = second;
    outcomes.VmTestTakeNpcStrike(event, struck, npcs);
    TandemVmEqualStr(TandemVmGetStr("queued"), "501 by 701 from 701; 501 by 702 from 702; ", "each a hit of the device that struck");
  }
}
