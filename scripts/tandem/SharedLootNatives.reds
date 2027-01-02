// One loot for every player (plugin/src/shared_loot_natives.cpp,
// tandem/loot.hpp, its doctests). Keep the two in sync:
// tools/check-natives.py checks them with Natives.reds.
//
// A thing is known by its kind (TandemLootKind) and its id there. A look at
// our copy of one: Look, Item for each item in it (and its Stats when Item
// asks for them), See: how many things are to be done to it (WantAt), then
// the same Look and Items again and Settled.

// What to do to our copy of the thing just looked at.
public native struct TandemShelfWant {
  // 0 into our copy, 1 out of it, 2 its item takes the list's stats
  native let how: Int32;
  // None: not in our game (a mod of the others').
  native let record: TweakDBID;
  native let seed: Uint32;
  native let quantity: Int32;
  native let stats: Int32;
}

// Our V lost a race for it: out of its pack again.
public native struct TandemShelfBack {
  native let record: TweakDBID;
  native let seed: Uint32;
  native let quantity: Int32;
  native let winner: Uint32;
}

// proto::LootKind.
public abstract class TandemLootKind {
  // A container, a loose item, the body of a placed NPC (its entity id).
  public static func Placed() -> Int32 { return 0; }
  // The body of another NPC (its session id), and what fell from either.
  public static func Npc() -> Int32 { return 1; }
  public static func DropOfPlaced() -> Int32 { return 2; }
  public static func DropOfNpc() -> Int32 { return 3; }
}

public native class TandemShelf extends IScriptable {
  // False: the same session, in a new world (our game loaded a save).
  public static native func Begin(you: Uint32, host: Bool) -> Bool
  public static native func End() -> Void
  // Host: what guests took from while our world had it not, for our save.
  public static native func FarChanged() -> Bool
  public static native func Far() -> array<Uint64>
  public static native func SetFar(far_: array<Uint64>) -> Void
  public static native func Look(kind: Int32, id: Uint64, own: Bool, body: Bool, loose: Bool, inReach: Bool) -> Void
  public static native func Item(record: TweakDBID, seed: Uint32, quantity: Int32, everyones: Bool) -> Bool
  public static native func Stat(stat: Int32, value: Float) -> Void
  public static native func See() -> Int32
  public static native func Settled() -> Void
  public static native func WantAt(index: Int32) -> TandemShelfWant
  public static native func WantStat(index: Int32, stat: Int32) -> Int32
  public static native func WantValue(index: Int32, stat: Int32) -> Float
  public static native func TakeBacks() -> array<TandemShelfBack>
  // Host: the placed things guests ask about, and "our world has none now".
  public static native func TakeQuestions() -> array<EntityID>
  public static native func Absent(entity: EntityID) -> Void
  // 0 not asked about, 1 asked, 2 our copy holds the list, 3 no answer.
  public static native func StateOf(kind: Int32, id: Uint64) -> Int32
  // Whether to look at it, `metres` from our V: 0 no, 1 yes, 2 in its reach.
  public static native func LookAt(kind: Int32, id: Uint64, metres: Float) -> Int32
  // What it holds is not shown yet: its list is on its way. Any thread.
  public static native func Hides(kind: Int32, id: Uint64) -> Bool
  // The stacks left in its list (-1: none here).
  public static native func Left(kind: Int32, id: Uint64) -> Int32
  // How well a thing on the ground fits an NPC that fell there (below 0: not
  // its own; else the lower the better).
  public static native func FellFrom(held: Bool, ammo: Bool, metres: Float, sinceFall: Float) -> Float
}
