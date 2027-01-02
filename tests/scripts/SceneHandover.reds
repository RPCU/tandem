// scripts/tandem/Scenes.reds as one scene of the host's hands over to the next
// in one batch of events: who and what is in both stays as it is.

public abstract class VmStubsSceneHandover {
  public static func TandemStory_ActorBind(npc: Uint32, entity: ref<Entity>) -> Void {
    TandemVmSetStr("binds", TandemVmGetStr("binds") + s"\(npc) \(IsDefined(entity) ? "on" : "off");");
  }
}

@addMethod(TandemScenes)
public func VmTestStart() -> Void {
  this.m_game = GetGameInstance();
  this.m_mode = 2;
}

// Each actor bound and each prop in its hand, as a tick before did it.
@addMethod(TandemScenes)
public func VmTestBound() -> Void {
  for actor in this.m_actors {
    actor.bound = true;
  }
  for held in this.m_held {
    held.placed = true;
  }
}

@addMethod(TandemScenes)
public func VmTestLetGo() -> String {
  this.LetGo();
  let said = "";
  for actor in this.m_actors {
    said += s"\(actor.npc) \(actor.bound);";
  }
  for held in this.m_held {
    said += s"prop \(held.prop) of \(held.npc) \(held.placed);";
  }
  return said;
}

public class TandemVmTestSceneHandover {
  private static func Event(kind: Int32, npc: Uint32) -> TandemStoryEvent {
    let event: TandemStoryEvent;
    event.kind = kind;
    event.npc = npc;
    event.flags = 4;
    event.state = 2;
    return event;
  }

  private static func Prop(kind: Int32, prop: Uint32, npc: Uint32, record: TweakDBID) -> TandemStoryEvent {
    let event = TandemVmTestSceneHandover.Event(kind, npc);
    event.flags = 2;
    event.hash = prop;
    event.reward = record;
    return event;
  }

  // Two at a table, one with a glass; the next play has the first, the glass
  // under another number, and a third. Only the one left out is let go of.
  public static func TestTheSamePeopleStayInTheirPose() -> Void {
    TandemVmSetStr("binds", "");
    let scenes = new TandemScenes();
    scenes.VmTestStart();
    scenes.OnEvent(TandemVmTestSceneHandover.Event(50, 0u));
    scenes.OnEvent(TandemVmTestSceneHandover.Event(53, 11u));
    scenes.OnEvent(TandemVmTestSceneHandover.Event(53, 12u));
    scenes.OnEvent(TandemVmTestSceneHandover.Prop(57, 1u, 11u, t"Items.Glass"));
    scenes.VmTestBound();

    scenes.OnEvent(TandemVmTestSceneHandover.Prop(58, 1u, 0u, TDBID.None()));
    scenes.OnEvent(TandemVmTestSceneHandover.Event(54, 11u));
    scenes.OnEvent(TandemVmTestSceneHandover.Event(54, 12u));
    scenes.OnEvent(TandemVmTestSceneHandover.Event(52, 0u));
    scenes.OnEvent(TandemVmTestSceneHandover.Event(50, 0u));
    scenes.OnEvent(TandemVmTestSceneHandover.Event(53, 11u));
    scenes.OnEvent(TandemVmTestSceneHandover.Event(53, 13u));
    scenes.OnEvent(TandemVmTestSceneHandover.Prop(57, 4u, 11u, t"Items.Glass"));
    TandemVmEqualStr(scenes.VmTestLetGo(), "11 true;13 false;prop 4 of 11 true;", "the one in both stays bound, its glass in its hand");
    TandemVmEqualStr(TandemVmGetStr("binds"), "12 off;", "the other alone is its own again");

    // Another glass in that hand is another thing.
    scenes.OnEvent(TandemVmTestSceneHandover.Prop(58, 4u, 0u, TDBID.None()));
    scenes.OnEvent(TandemVmTestSceneHandover.Prop(57, 4u, 11u, t"Items.Bottle"));
    TandemVmEqualStr(scenes.VmTestLetGo(), "11 true;13 false;prop 4 of 11 false;", "to be put in its hand");
  }

  // No next scene: everyone is let go of on the tick, and at once as the
  // session ends.
  public static func TestTheEndLetsGo() -> Void {
    TandemVmSetStr("binds", "");
    let scenes = new TandemScenes();
    scenes.VmTestStart();
    scenes.OnEvent(TandemVmTestSceneHandover.Event(50, 0u));
    scenes.OnEvent(TandemVmTestSceneHandover.Event(53, 11u));
    scenes.VmTestBound();
    scenes.OnEvent(TandemVmTestSceneHandover.Event(52, 0u));
    TandemVmEqualStr(scenes.VmTestLetGo(), "", "nobody left");
    TandemVmEqualStr(TandemVmGetStr("binds"), "11 off;", "let go of once");
    scenes.OnEvent(TandemVmTestSceneHandover.Event(50, 0u));
    scenes.OnEvent(TandemVmTestSceneHandover.Event(53, 12u));
    scenes.VmTestBound();
    scenes.End();
    TandemVmEqualStr(TandemVmGetStr("binds"), "11 off;12 off;", "at once");
  }
}
