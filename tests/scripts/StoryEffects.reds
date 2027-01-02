// scripts/tandem/StoryEffects.reds outside the game: which effects the host
// tells, and which of them a guest plays on its own copy.
public abstract class VmStubsStoryEffects {
  public static func TandemNative_ReportDevice(entity: EntityID, cls: CName, status: Int32, flags: Int32, value: Int32, by: Uint32) -> Void {
    TandemVmSetStr("fxTold", TandemVmGetStr("fxTold") + s"\(NameToString(cls)) \(status) \(TandemStoryEffects.IsOurs(value)); ");
  }
}

@replaceMethod(TandemStoryEffects)
private func NameOf(entity: EntityID) -> EntityID {
  return entity;
}

@replaceMethod(TandemStoryEffects)
private func Here(named: EntityID) -> EntityID {
  return named;
}

// (A body of its own, no entity of the VM's: none, not in our world.)
@replaceMethod(TandemStoryEffects)
private func Copy(entity: EntityID) -> ref<GameObject> {
  return TandemVmGet("fxBody") as GameObject;
}

@replaceMethod(TandemStoryEffects)
private func Put(entity: EntityID, name: CName, status: Int32) -> Bool {
  TandemVmSetStr("fxPut", TandemVmGetStr("fxPut") + s"\(NameToString(name)) \(status); ");
  return true;
}

public abstract class TandemVmTestStoryEffects {
  public static func TestTheHostTells() -> Void {
    let effects = TandemStoryEffects.New(GetGameInstance());
    let lights = EntityID.FromHash(5ul);
    effects.Session(1u);
    effects.Seen(lights, n"alarm", 0, true, 9.0);
    TandemVmEqualStr(TandemVmGetStr("fxTold"), "", "the end of one never told: nothing");
    effects.Seen(lights, n"alarm", 1, true, 10.0);
    effects.Seen(lights, n"alarm", 1, true, 10.1);
    TandemVmEqualStr(TandemVmGetStr("fxTold"), "alarm 1 true; ", "told once in a burst");
    effects.Seen(lights, n"alarm", 1, true, 11.0);
    effects.Seen(lights, n"alarm", 0, true, 11.05);
    effects.Seen(lights, n"alarm", 0, true, 12.0);
    TandemVmEqualStr(TandemVmGetStr("fxTold"), "alarm 1 true; alarm 1 true; alarm 0 true; ", "again later, and its end at once, once");
  }

  public static func TestAGuestPlaysTheHosts() -> Void {
    let effects = TandemStoryEffects.New(GetGameInstance());
    let lights = EntityID.FromHash(5ul);
    effects.Session(2u);
    effects.Tick(10.0);
    effects.OnDevice(lights, n"explosion", 1, true, true);
    effects.OnDevice(lights, n"alarm", 1, false, false);
    effects.Tick(10.5);
    effects.Tick(20.0);
    TandemVmEqualStr(TandemVmGetStr("fxPut"), "", "a record's blast: over since, not played; no word of the host's");
    effects.Tick(10.5);
    effects.OnDevice(lights, n"alarm", 1, true, false);
    effects.Tick(10.6);
    TandemVmEqualStr(TandemVmGetStr("fxPut"), "", "a moment late");
    effects.Tick(10.8);
    TandemVmEqualStr(TandemVmGetStr("fxPut"), "alarm 1; ", "played here");
    // Its echo is not our copy's own: the host's next one plays.
    effects.Seen(lights, n"alarm", 1, false, 10.85);
    effects.OnDevice(lights, n"alarm", 1, true, false);
    effects.Tick(11.2);
    TandemVmEqualStr(TandemVmGetStr("fxPut"), "alarm 1; alarm 1; ", "the next one too");
  }

  // A loop of the host's from before we joined, or before our copy came into
  // our world: on it once it is here, again when it comes back, no more once
  // the host's story ended it.
  public static func TestALoopIsKeptOn() -> Void {
    let effects = TandemStoryEffects.New(GetGameInstance());
    let lights = EntityID.FromHash(5ul);
    effects.OnDevice(lights, n"alarm", 1, true, true); // (the record, a tick before the session)
    effects.Session(2u);
    effects.Tick(10.0);
    effects.Tick(12.0);
    TandemVmEqualStr(TandemVmGetStr("fxPut"), "", "our copy is not in our world yet");
    let body = new VmPlayer();
    TandemVmSet("fxBody", body);
    effects.Tick(13.0);
    effects.Tick(14.0);
    TandemVmEqualStr(TandemVmGetStr("fxPut"), "alarm 1; ", "played as it comes, once");
    effects.OnDevice(lights, n"alarm", 1, true, true);
    effects.Tick(15.0);
    TandemVmEqualStr(TandemVmGetStr("fxPut"), "alarm 1; ", "the record said again: it plays already");
    effects.OnDevice(lights, n"alarm", 0, true, false);
    effects.Tick(16.0);
    effects.Tick(20.0);
    TandemVmEqualStr(TandemVmGetStr("fxPut"), "alarm 1; alarm 0; ", "ended by the host's story: no more");
    effects.Session(0u);
    TandemVmAssert(!TandemStoryEffects.Lasts(n"explosion") && TandemStoryEffects.Lasts(n"light_off"), "a blast is no loop");
  }

  public static func TestOurCopysOwnIsNotPlayedTwice() -> Void {
    let effects = TandemStoryEffects.New(GetGameInstance());
    let device = EntityID.FromHash(6ul);
    effects.Session(2u);
    effects.Tick(10.0);
    effects.OnDevice(device, n"sparks", 1, true, false);
    effects.Seen(device, n"sparks", 1, false, 10.1);
    effects.Tick(10.3);
    TandemVmEqualStr(TandemVmGetStr("fxPut"), "", "our copy played it of itself");
    effects.OnDevice(device, n"sparks", -1, true, false);
    effects.Tick(10.6);
    TandemVmEqualStr(TandemVmGetStr("fxPut"), "sparks -1; ", "its end is the host's");
    effects.Tick(14.0);
    effects.OnDevice(device, n"sparks", 1, true, false);
    effects.Tick(14.3);
    TandemVmEqualStr(TandemVmGetStr("fxPut"), "sparks -1; sparks 1; ", "a later one of the host's");
  }

  public static func TestWhoseValue() -> Void {
    TandemVmAssert(!TandemStoryEffects.IsOurs(-1) && !TandemStoryEffects.IsOurs(4095) && TandemStoryEffects.IsOurs(TandemStoryEffects.ValueMark() + 65535), "a device's value is never an effect's");
    TandemVmAssert(TandemStoryEffects.IsState(n"DoorControllerPS") && !TandemStoryEffects.IsState(n"alarm"), "asked by name alone: a state's class or an effect");
    TandemVmAssert(TandemStoryEffects.OnNpc(n"eye_glow_blue") && !TandemStoryEffects.OnNpc(n"explosion"), "an NPC's eyes, not its fight");
  }
}
