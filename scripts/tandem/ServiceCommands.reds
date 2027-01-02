// The test commands of the world's services and of the harness's own
// probes, in or out of a session (tried by TandemSystem.RunCommand before
// the session's): the proof-* scenarios', garage, paint, prompts, vendor,
// trade, phone, pilot, perf, threads, engine, degraded, time, exit,
// checkpoint, progress, observer, recorder. Out of System.reds, so that a
// change here re-runs only the scenarios that send them
// (tools/scenario-inputs.py).
public abstract class TandemServiceCommands {
  public static func Command(system: ref<TandemSystem>, command: String) -> Bool {
    if TandemServiceCommands.ProofCommand(system, command) {
      return true;
    }
    if StrBeginsWith(command, "garage") {
      if StrBeginsWith(command, "garage cars") {
        if IsDefined(system.m_summons) {
          system.m_summons.Command(command, system);
        }
        return true;
      }
      system.LogLends();
      let story = TandemStorySystem.Get(system.GetGameInstance());
      if IsDefined(story) {
        story.GarageCommand(command);
      }
      return true;
    }
    if StrBeginsWith(command, "paint") {
      if IsDefined(system.m_paint) {
        system.m_paint.Command(command, system);
      }
      return true;
    }
    if Equals(command, "prompts") || StrBeginsWith(command, "prompts ") {
      if IsDefined(system.m_prompts) {
        system.m_prompts.Command(command);
      } else {
        TandemNative.Log("prompts: no world");
      }
      return true;
    }
    if StrBeginsWith(command, "vendor") {
      if IsDefined(system.m_vendors) {
        system.m_vendors.Command(command);
      } else {
        TandemNative.Log("vendor: not in a session");
      }
      return true;
    }
    if StrBeginsWith(command, "trade") {
      if IsDefined(system.m_trade) {
        system.m_trade.Command(command);
      } else {
        TandemNative.Log("trade: not in a session");
      }
      return true;
    }
    // The players in the phone (PhoneContacts.reds): phone [open | close |
    // pick TEXT | call|trade|join|invite NAME].
    if Equals(command, "phone") || StrBeginsWith(command, "phone ") {
      if IsDefined(system.m_phoneContacts) {
        system.m_phoneContacts.Command(command);
      } else {
        TandemNative.Log("phone: not in a session");
      }
      return true;
    }
    // The test pilot (Pilot.reds): pilot on | off | beat | probe | N ACTION.
    if StrBeginsWith(command, "pilot") {
      if !IsDefined(system.m_pilot) {
        system.m_pilot = new TandemPilot();
        system.m_pilot.Init(system.GetGameInstance(), system);
      }
      system.m_pilot.Command(command);
      return true;
    }
    // The frame cost, queues and traffic now (tools/game.sh cmd perf), solo too.
    if Equals(command, "perf") {
      TandemNative.PerfReport();
      return true;
    }
    // The thread probe (tools/game.sh cmd threads): the hooks seen so far,
    // beside the script tick, inside it, between ticks (testing.md), solo too.
    if Equals(command, "threads") {
      TandemNative.ThreadsReport();
      return true;
    }
    // Engine access (tools/game.sh cmd engine): each feature that goes by an
    // address or a measured layout, on or off in this game, solo too.
    if Equals(command, "engine") {
      TandemNative.Log(TandemNative.EngineReport());
      return true;
    }
    // What the game runs without (tools/game.sh degraded): every state that
    // holds and every fallback taken, solo too; "degraded reset" forgets the
    // fallbacks counted so far (test reset does).
    if Equals(command, "degraded") {
      TandemDegraded.LogRegistry();
      return true;
    }
    // (test) Three said at once that must be read: each gets its turn
    // (TandemNoticeLine; scenario notices-line), a technical one none.
    if Equals(command, "notices line") {
      TandemNoticeLine.Clear();
      TandemCoop.Notice(system.GetGameInstance(), "Saves-Failed");
      TandemCoop.Notice(system.GetGameInstance(), "Story-NotRestored");
      TandemCoop.Notice(system.GetGameInstance(), "HostWorld-Held");
      TandemCoop.Notice(system.GetGameInstance(), "Scaling-On");
      return true;
    }
    if Equals(command, "degraded reset") {
      TandemDegraded.ResetFallbacks();
      TandemNative.Log("degraded: fallbacks forgotten");
      return true;
    }
    if StrBeginsWith(command, "time ") {
      if IsDefined(system.m_time) {
        system.m_time.Command(command);
      } else if IsDefined(system.m_recordTime) {
        // Solo, the recorder's own sender (recorder_full).
        system.m_recordTime.Command(command);
      }
      return true;
    }
    if StrBeginsWith(command, "exit ") || StrBeginsWith(command, "checkpoint") || Equals(command, "save") || Equals(command, "save dry") {
      system.SavesCommand(command);
      return true;
    }
    if Equals(command, "progress") {
      // Levels and saves, as they stand (docs/architecture/progression.md).
      let player = GetPlayer(system.GetGameInstance());
      TandemNative.Log(IsDefined(system.m_saves) ? system.m_saves.Report() : "saves: no world");
      if IsDefined(system.m_npcs) {
        TandemNative.Log(system.m_npcs.Levels().Report());
      } else if IsDefined(player) {
        TandemNative.Log(s"levels: ours \(RoundF(TandemLevels.LevelOf(system.GetGameInstance(), player.GetEntityID()))), not in a session");
      }
      return true;
    }
    if StrBeginsWith(command, "observer") {
      // observer [status] | observer capture [REASON] | observer summary
      TandemNative.ObserverCommand(command);
      return true;
    }
    if StrBeginsWith(command, "recorder") {
      // recorder status | recorder cut | recorder on | recorder off
      if Equals(command, "recorder cut") {
        TandemNative.RecorderCut();
      } else if Equals(command, "recorder on") || Equals(command, "recorder off") {
        TandemNative.RecorderSet(Equals(command, "recorder on"));
      }
      TandemNative.Log(s"recorder: \(TandemNative.RecorderStatus()), solo senders \(system.m_recordReady)");
      return true;
    }
    return false;
  }

  // (test) the proof-* scenarios' commands: "street blow [M]" (an
  // ordinary car we run within M m, 40 by default, one standing first, set
  // to no health: the game's own burn and blast; none: why), "street park
  // M X Y Z" (a parked car of ours within M m, never a lane car, put at
  // X Y Z: beside a mine whose blast dents it, by hand since proof-dents
  // went, 2026-12-22: the blast dented trucks not at all), "text probe
  // KEY" (a text as this game shows
  // it, in its on-screen language, and the English beside it).
  public static func ProofCommand(system: ref<TandemSystem>, command: String) -> Bool {
    if StrBeginsWith(command, "street blow") || StrBeginsWith(command, "street park ") {
      let blow = StrBeginsWith(command, "street blow");
      let words = StrSplit(command, " ");
      let within = ArraySize(words) > 2 ? StringToFloat(words[2], 40.0) : 40.0;
      if !IsDefined(system.m_traffic) {
        TandemNative.Log("street: no traffic");
      } else if blow {
        system.m_traffic.BlowNearest(within);
      } else if ArraySize(words) < 6 {
        TandemNative.Log("street park: M X Y Z");
      } else {
        system.m_traffic.ParkAt(within, Vector4(StringToFloat(words[3]), StringToFloat(words[4]), StringToFloat(words[5]), 1.0));
      }
      return true;
    }
    if StrBeginsWith(command, "text probe ") {
      let key = StrAfterFirst(command, "probe ");
      let language = n"";
      let setting = GameInstance.GetSettingsSystem(system.GetGameInstance()).GetVar(n"/language", n"OnScreen") as ConfigVarListName;
      if IsDefined(setting) {
        language = setting.GetValue();
      }
      let shown = TandemText.Get(key);
      let english = TandemText.English(key);
      TandemNative.Log(s"text probe: \(key) = \"\(shown)\"; english \"\(english)\"; language \(NameToString(language)); \(Equals(shown, english) ? "the English" : "translated")");
      TandemText.Notice(system.GetGameInstance(), key);
      return true;
    }
    return false;
  }
}
