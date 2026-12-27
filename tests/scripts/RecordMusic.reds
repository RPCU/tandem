// A partner's record player heard in our game too (RecordMusic.reds).
public class VmAudioEvents extends AudioSystem {
  public let vmPlayed: array<CName>;

  public func Play(eventName: CName, opt entityID: EntityID, opt emitterName: CName) -> Void {
    ArrayPush(this.vmPlayed, eventName);
  }
}

public class TandemVmTestRecordMusic {
  private static func Room(audio: ref<VmAudioEvents>, out system: ref<VmTandemSystem>) -> ref<TandemRecordMusic> {
    VmScene.Reset();
    TandemVmSet("GetAudioSystem", audio);
    TandemVmSetInt("loading", 0);
    system = VmTandemSystem.Register();
    VmScene.Player(1ul, new Vector4(3.0, 0.0, 0.0, 1.0));
    let body = new VmMeshedPuppet();
    let partner: ref<GameObject> = body;
    TandemVmPlace(body, EntityID.FromHash(71ul), new Vector4(0.0, 0.0, 0.0, 1.0), 0.0);
    system.vmPlayers = [2u];
    system.vmPuppets = [partner];
    let records = new TandemRecordMusic();
    records.Start(GetGameInstance());
    return records;
  }

  // Heard once as it starts, stopped once as it ends.
  public static func TestAPartnersRecordIsHeard() -> Void {
    let audio = new VmAudioEvents();
    let system: ref<VmTandemSystem>;
    let records = TandemVmTestRecordMusic.Room(audio, system);
    records.Tick(1.0, system);
    TandemVmEqualInt(ArraySize(audio.vmPlayed), 0, "none plays");
    TandemVmSetInt("loading", 64); // (every player's flags: TakenAlong.reds)
    records.Tick(2.0, system);
    records.Tick(3.0, system);
    TandemVmEqualInt(ArraySize(audio.vmPlayed), 1, "its music, once");
    TandemVmEqualStr(NameToString(audio.vmPlayed[0]), "mus_q204_js_apartment_vinyl_01_START", "the signpost's own event");
    TandemVmSetInt("loading", 0);
    records.Tick(4.0, system);
    TandemVmEqualStr(NameToString(audio.vmPlayed[1]), "mus_q204_js_apartment_vinyl_02_STOP", "over");
    TandemVmEqualInt(records.Flag(), 0, "ours never played");
  }

  // The session ended as it played: silent here.
  public static func TestItEndsWithTheSession() -> Void {
    let audio = new VmAudioEvents();
    let system: ref<VmTandemSystem>;
    let records = TandemVmTestRecordMusic.Room(audio, system);
    TandemVmSetInt("loading", 64);
    records.Tick(1.0, system);
    records.End();
    TandemVmEqualInt(ArraySize(audio.vmPlayed), 2, "started, stopped");
    records.End();
    TandemVmEqualInt(ArraySize(audio.vmPlayed), 2, "stopped once");
    TandemVmSetInt("loading", 0);
  }

  // Our V's own, its scene's fact on: said, and its music left to the scene,
  // a partner's stopped with it and not begun again over our silence.
  public static func TestOursIsSaidAndLeftToItsScene() -> Void {
    let audio = new VmAudioEvents();
    let system: ref<VmTandemSystem>;
    let records = TandemVmTestRecordMusic.Room(audio, system);
    TandemVmSetInt("loading", 64);
    records.Tick(1.0, system);
    let quests = GameInstance.GetQuestsSystem(GetGameInstance());
    quests.SetFact(n"dlc6_apart_ch_vinyl_start_active", 1);
    records.Tick(2.0, system);
    TandemVmEqualInt(records.Flag(), 64, "said to the others");
    quests.SetFact(n"dlc6_apart_ch_vinyl_start_active", 0);
    records.Tick(3.0, system);
    records.Tick(4.0, system);
    TandemVmEqualInt(records.Flag(), 0, "silent again");
    TandemVmEqualInt(ArraySize(audio.vmPlayed), 1, "the partner's start alone: our scene did the rest");
    TandemVmSetInt("loading", 0);
  }
}

// core/src/presence.cpp PlaysRecord (in a home), RecordNear, RecordStep.
public abstract class VmStubsRecordMusic {
  public static func TandemPresence_PlaysRecord(fact: Int32, at: Vector4) -> Bool {
    return fact > 0;
  }

  public static func TandemPresence_RecordNear(was: Bool, plays: Bool, metres: Float) -> Bool {
    return plays && metres >= 0.0 && metres <= (was ? 40.0 : 30.0);
  }

  public static func TandemPresence_RecordStep(was: Int32, ours: Bool, near: Bool) -> Int32 {
    if !near {
      return 0;
    }
    return was == 2 || ours ? 2 : 1;
  }
}
