// The party's test commands (tried by TandemSystem.RunCommand last): the
// activities (skip, busy, apartment, contest, poses), elsewhere, device,
// story, quest; the pose probes, components, inspect, respawn, despawn,
// travel, regroup, puppet limbs, comms, optics, markers, presence, throws report,
// revive. Out of System.reds, so that a change here re-runs only the
// scenarios that send them (tools/scenario-inputs.py).
public abstract class TandemPartyCommands {
  public static func Command(system: ref<TandemSystem>, command: String) -> Bool {
    if (StrBeginsWith(command, "skip ") || StrBeginsWith(command, "busy") || StrBeginsWith(command, "apartment") || StrBeginsWith(command, "contest") || StrBeginsWith(command, "poses")) && IsDefined(system.m_activities) {
      // Activities.reds: skip ask HOURS | skip accept | skip decline | busy KIND|off | busy report
      // | apartment report | contest duel|race|range|off|report|races|join|leave; poses report
      // (Poses.reds).
      system.m_activities.Command(command);
    } else if StrBeginsWith(command, "elsewhere") && IsDefined(system.m_elsewhere) {
      // Elsewhere.reds: elsewhere test PLACE|off, elsewhere state.
      system.m_elsewhere.Command(command);
    } else if StrBeginsWith(command, "device") {
      // Devices.reds: device, device near [KIND], device open|close|... [KIND].
      TandemDevices.Get(system.GetGameInstance()).Command(command);
    } else if StrBeginsWith(command, "story") || StrBeginsWith(command, "quest") {
      // Story.reds: story …, quest freeze on|off, quest report.
      TandemStorySystem.Get(system.GetGameInstance()).Command(command);
    } else if Equals(command, "pose stream") {
      TandemNative.PoseStreamReport();
    } else if Equals(command, "look variants") {
      TandemNative.LookVariantsReport();
    } else if Equals(command, "pose loop") {
      // (test) our own pose on the first puppet, with no network.
      if ArraySize(system.m_puppets) > 0 {
        TandemNative.PoseLoop(system.m_puppets[0].player);
      } else {
        TandemNative.Log("pose loop: no puppet");
      }
    } else if Equals(command, "pose loop off") {
      TandemNative.PoseLoop(0u);
    } else if Equals(command, "pose report") {
      TandemNative.PoseReport();
    } else if StrBeginsWith(command, "pose watch") {
      // Which argument of the output node's sample call leads to an entity:
      // "pose watch" (two pointers deep) or "pose watch 3".
      let depth = StrLen(command) > 11 ? StringToInt(StrAfterFirst(StrAfterFirst(command, " "), " ")) : 2;
      TandemNative.PoseWatch(GetPlayer(system.GetGameInstance()), "V", depth);
      for puppet in system.m_puppets {
        TandemNative.PoseWatch(GameInstance.GetDynamicEntitySystem().GetEntity(puppet.id), "puppet", depth);
      }
    } else if Equals(command, "pose copy") {
      // (experiment) our V's final pose on every body of the first puppet's rig.
      if ArraySize(system.m_puppets) > 0 {
        TandemNative.PoseCopy(GetPlayer(system.GetGameInstance()), GameInstance.GetDynamicEntitySystem().GetEntity(system.m_puppets[0].id));
      } else {
        TandemNative.Log("pose copy: no puppet");
      }
    } else if Equals(command, "pose copy off") {
      TandemNative.PoseCopy(null, null);
    } else if Equals(command, "pose mark") {
      TandemNative.PoseMark(GetPlayer(system.GetGameInstance()), false);
    } else if Equals(command, "pose diff") {
      TandemNative.PoseMark(GetPlayer(system.GetGameInstance()), true);
    } else if Equals(command, "pose bones") {
      TandemNative.PoseBones(GetPlayer(system.GetGameInstance()));
      for puppet in system.m_puppets {
        TandemNative.PoseBones(GameInstance.GetDynamicEntitySystem().GetEntity(puppet.id));
      }
    } else if Equals(command, "pose tree") {
      TandemNative.PoseTree(GetPlayer(system.GetGameInstance()));
      for puppet in system.m_puppets {
        TandemNative.PoseTree(GameInstance.GetDynamicEntitySystem().GetEntity(puppet.id));
      }
    } else if Equals(command, "pose scan") {
      TandemNative.PoseScan(GetPlayer(system.GetGameInstance()));
      for puppet in system.m_puppets {
        TandemNative.PoseScan(GameInstance.GetDynamicEntitySystem().GetEntity(puppet.id));
      }
    } else if Equals(command, "pose") {
      // The pose probe on our V and on every puppet.
      TandemNative.PoseProbe(GetPlayer(system.GetGameInstance()));
      for puppet in system.m_puppets {
        TandemNative.PoseProbe(GameInstance.GetDynamicEntitySystem().GetEntity(puppet.id));
      }
    } else if Equals(command, "components") {
      // (measure) the component classes an NPC has and a puppet lacks, and
      // the other way round: what NPC senses and hits need (milestone 5).
      let player = GetPlayer(system.GetGameInstance());
      let npc: ref<ScriptedPuppet>;
      for candidate in player.GetNPCsAroundObject(60.0) {
        if !IsDefined(npc) && system.PlayerOfPuppet(candidate.GetEntityID()) == 0u {
          npc = candidate;
        }
      }
      let body = ArraySize(system.m_puppets) > 0 ? GameInstance.GetDynamicEntitySystem().GetEntity(system.m_puppets[0].id) : null;
      if !IsDefined(npc) || !IsDefined(body) {
        TandemNative.Log("components: need an NPC near V and a puppet");
      } else {
        let npcClasses: array<CName>;
        let puppetClasses: array<CName>;
        for c in npc.GetComponents() {
          if !ArrayContains(npcClasses, c.GetClassName()) {
            ArrayPush(npcClasses, c.GetClassName());
          }
        }
        for c in body.GetComponents() {
          if !ArrayContains(puppetClasses, c.GetClassName()) {
            ArrayPush(puppetClasses, c.GetClassName());
          }
        }
        let missing = "";
        for name in npcClasses {
          if !ArrayContains(puppetClasses, name) {
            missing += s" \(NameToString(name))";
          }
        }
        let extra = "";
        for name in puppetClasses {
          if !ArrayContains(npcClasses, name) {
            extra += s" \(NameToString(name))";
          }
        }
        TandemNative.Log(s"components: NPC \(TandemNames.Of(npc.GetRecordID())) (\(NameToString(npc.GetClassName()))) \(ArraySize(npcClasses)) classes, puppet (\(NameToString(body.GetClassName()))) \(ArraySize(puppetClasses))");
        TandemNative.Log(s"components: the puppet lacks\(missing)");
        TandemNative.Log(s"components: only the puppet has\(extra)");
        // What hits and senses use, by name and state, on both.
        TandemNative.Log(s"components: NPC hit/sense parts\(TandemSystem.HitParts(npc))");
        TandemNative.Log(s"components: puppet hit/sense parts\(TandemSystem.HitParts(body))");
      }
    } else if Equals(command, "inspect") {
      system.Inspect();
    } else if Equals(command, "respawn") {
      // Build every puppet again (after a hot reload), same players.
      for puppet in system.m_puppets {
        let join = new TandemJoin();
        join.player = puppet.player;
        join.name = puppet.name;
        join.body = puppet.body;
        ArrayPush(system.m_joins, join);
      }
      system.RemoveAllPuppets();
    } else if StrBeginsWith(command, "glitch") && IsDefined(system.m_travel) {
      // Glitch.reds: glitch ours|partner [EFFECT], glitch off EFFECT.
      system.m_travel.Glitch().Command(system, command);
    } else if Equals(command, "travel") || StrBeginsWith(command, "regroup") {
      if IsDefined(system.m_travel) {
        system.m_travel.Command(command);
      } else if IsDefined(system.m_recordTravel) {
        // Solo, the recorder's own follower (recorder_full).
        system.m_recordTravel.Command(command);
      }
    } else if StrBeginsWith(command, "puppet limbs") {
      // (test, Outcomes.reds) puppet limbs [NAME]: every way to cut or
      // cripple a V, on NAME's puppet (the newest one without a name: the
      // first may be a partner left from an earlier scenario, its body
      // streamed out 1 km away, whose components hear no event): all refused.
      let name = StrLen(command) > 13 ? StrAfterFirst(command, "puppet limbs ") : "";
      let target: ref<GameObject>;
      let i = ArraySize(system.m_puppets) - 1;
      while i >= 0 && !IsDefined(target) {
        let entry = system.m_puppets[i];
        if StrLen(name) == 0 || Equals(entry.name, name) {
          target = GameInstance.GetDynamicEntitySystem().GetEntity(entry.id) as GameObject;
        }
        i -= 1;
      }
      TandemOutcomes.TestLimbs(system.GetGameInstance(), target);
    } else if StrBeginsWith(command, "puppet hands") {
      // (test, GunProbe.reds) puppet hands [N]: the puppet's hands, its gun.
      TandemGunProbe.Run(system, command);
    } else if StrBeginsWith(command, "comms") {
      // Comms.reds: comms report | ping | link [NAME] | unlink [NAME] | accept | tag.
      if IsDefined(system.m_comms) {
        system.m_comms.Command(command);
      } else {
        TandemNative.Log("comms: not in a session");
      }
    } else if StrBeginsWith(command, "optics") {
      // Optics.reds: optics look [NAME] | off | report | turn YAW PITCH.
      if IsDefined(system.m_optics) {
        system.m_optics.Command(command);
      } else {
        TandemNative.Log("optics: not in a session");
      }
    } else if Equals(command, "markers") {
      TandemMarkers.Get(system.GetGameInstance()).Report();
    } else if Equals(command, "markers distance") {
      TandemMarkers.Get(system.GetGameInstance()).DistanceReport();
    } else if Equals(command, "despawn") {
      system.RemoveAllPuppets();
    } else if StrBeginsWith(command, "presence") {
      // Presence.reds: presence report | steps auto|on|off | vo NAME |
      // sound NAME | fx NAME | flinch | bullet | hud ... | react TYPE.
      if IsDefined(system.m_presence) {
        system.m_presence.Command(StrAfterFirst(command, "presence "), system);
      }
    } else if Equals(command, "throws report") {
      // Throws.reds: ours in flight, path samples said, copies put back.
      let throws = TandemThrows.Of(system.GetGameInstance());
      if IsDefined(throws) {
        throws.Report();
      }
    } else if StrBeginsWith(command, "revive") {
      // Revive.reds: revive down | out | hold | fresh | water N | wreck |
      // unseat | report.
      if IsDefined(system.m_revive) {
        system.m_revive.Command(command);
      }
    } else {
      return false;
    }
    return true;
  }
}
