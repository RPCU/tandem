// The ride, vehicle and traffic light test commands (vehicles.md, "Ride
// tests"; traffic.md, "Traffic lights"), tried by TandemSystem.RunCommand
// first (Command) and after the world's (MoreCommand): out of RunCommand,
// where a branch more broke the script VM (the game died on its next
// command), and out of System.reds, so that a change here re-runs only the
// scenarios that send them (tools/scenario-inputs.py).
public abstract class TandemRideCommands {
  public static func Command(system: ref<TandemSystem>, command: String) -> Bool {
    if Equals(command, "remote") || StrBeginsWith(command, "remote ") {
      // (test, RemoteView.reds) our V's remote view: a camera, a turret, a car.
      let remote = IsDefined(system.m_activities) ? system.m_activities.Remote() : null;
      if IsDefined(remote) {
        remote.Command(command);
      }
      return true;
    }
    if Equals(command, "leftovers") {
      // (test, Leftovers.reds) the bodies someone sat in a session left
      // over, and why each stays.
      TandemNative.Log(system.Leftovers().Report());
      return true;
    }
    if Equals(command, "vehicle seats") {
      // (test) each seat of every car copy of the others: its slot read or
      // not, and who sits in it.
      for puppet in system.m_puppets {
        let copy = TandemTraffic.Body(system.GetGameInstance(), puppet.car);
        if IsDefined(copy) {
          let seats: array<wref<VehicleSeat_Record>>;
          VehicleComponent.GetSeats(system.GetGameInstance(), copy, seats);
          let line = "";
          for seat in seats {
            let name = seat.SeatName();
            let at = TandemVehicles.SeatInCar(copy, name);
            let who = GameInstance.GetMountingFacility(system.GetGameInstance()).GetMountingInfoSingleWithIds(EntityID.FromHash(0ul), copy.GetEntityID(), MountingSlotId(name));
            line += s" \(NameToString(name)) (slot \(at.W > 0.0), child \(EntityID.ToDebugStringDecimal(who.childId)))";
          }
          TandemNative.Log(s"vehicle seats: player \(puppet.player)'s car \(EntityID.ToDebugStringDecimal(copy.GetEntityID())):\(line); our V \(EntityID.ToDebugStringDecimal(GetPlayer(system.GetGameInstance()).GetEntityID()))");
        }
      }
      return true;
    }
    if StrBeginsWith(command, "vehicle pillion arms ") {
      // (test) our V's arms behind a rider: hold (the rider), clip (the
      // game's, for handlebars), hide (not drawn).
      let how = StrAfterLast(command, " ");
      TandemBody.PoseOwnBehindArms(Equals(how, "clip") ? 1 : Equals(how, "hide") ? 2 : 0);
      TandemNative.Log(s"vehicle pillion arms: \(how)");
      return true;
    }
    if StrBeginsWith(command, "vehicle pillion look ") {
      // (test) our V's body behind a rider looks DEGREES to the right whatever
      // the camera, for a still from outside; "free": its own look again.
      let to = StrAfterLast(command, " ");
      system.m_pillionLookTest = NotEquals(to, "free");
      system.m_pillionLook = system.m_pillionLookTest ? Deg2Rad(StringToFloat(to, 0.0)) : 0.0;
      TandemNative.Log(s"vehicle pillion look: \(to)");
      return true;
    }
    if StrBeginsWith(command, "vehicle pillion solo ") {
      TandemPillionTest.Solo(system, StrAfterFirst(command, "vehicle pillion solo "));
      return true;
    }
    if Equals(command, "vehicle inside") {
      TandemPillionTest.Inside(system);
      return true;
    }
    if Equals(command, "vehicle pillion eyes") {
      // (test) where the picture is taken from now, and what is wrong with it.
      TandemPillion.SayEyes(system, GetPlayer(system.GetGameInstance()), "now");
      return true;
    }
    if Equals(command, "vehicle pillion gone") {
      TandemPillionTest.Gone(system);
      return true;
    }
    if Equals(command, "vehicle pillion save") {
      TandemPillion.Save(system);
      return true;
    }
    if Equals(command, "vehicle pillion") {
      TandemPillion.Board(system);
      return true;
    }
    if Equals(command, "lights") {
      // (test, Lights.reds) the traffic lights: ours said, our area owner's
      // followed, and the colour of each within 60 m.
      if IsDefined(system.m_lights) {
        system.m_lights.Report();
      }
    } else if Equals(command, "vehicle ride watch") {
      // (test, RideWatch.reds) our car's motion frame by frame and where a
      // seated puppet's body is in its car: said, and started over.
      if IsDefined(system.m_rideWatch) {
        system.m_rideWatch.Report();
        system.m_rideWatch.Detail(system.GetGameInstance(), system.m_puppets);
      } else {
        TandemNative.Log("ride watch: on");
      }
      if !IsDefined(system.m_rideWatch) {
        system.m_rideWatch = new TandemRideWatch();
      }
    } else if StrBeginsWith(command, "vehicle smooth ") {
      // (test) the others' vehicles drawn at a smoothed moment (on) or at
      // the host clock's estimate less the delay, as it comes (off).
      TandemNative.VehicleSmoothing(Equals(command, "vehicle smooth on"));
      TandemNative.Log(s"vehicle smooth: \(command)");
    } else if StrBeginsWith(command, "vehicle move ") {
      // (test) "vehicle move teleport|kinematic|velocity": this run's path,
      // over tandem.ini's; the bodies held so far get their physics back.
      system.Moves().Ask(StrAfterFirst(command, "move "));
    } else if Equals(command, "vehicle reseat") {
      // (test) every seated puppet out of its seat and in again.
      for puppet in system.m_puppets {
        let seatedBody = GameInstance.GetDynamicEntitySystem().GetEntity(puppet.id) as GameObject;
        let seatedCar = GameInstance.FindEntityByID(system.GetGameInstance(), puppet.seatedIn) as GameObject;
        if EntityID.IsDefined(puppet.seatedIn) && IsDefined(seatedBody) && IsDefined(seatedCar) {
          TandemSeats.Remount(system, puppet, seatedBody, seatedCar);
          TandemNative.Log(s"vehicle reseat: player \(puppet.player)");
        }
      }
    } else if StrBeginsWith(command, "vehicle ride early") {
      // (test, vehicles.md "The ride's frame") "vehicle ride early on|off":
      // the car our V rides in moved in the frame's PreBuckets; alone: what
      // it did since.
      if Equals(command, "vehicle ride early") {
        TandemNative.Log(TandemWheels.RideEarlyReport());
      } else {
        let on = Equals(command, "vehicle ride early on");
        let done = TandemWheels.RideEarly(on);
        TandemNative.Log(s"vehicle ride early: \(on ? "on" : "off"), \(done ? "done" : "cannot run")");
      }
    } else if StrBeginsWith(command, "vehicle ride record ") {
      // (test, vehicles.md "The ride's frame") "vehicle ride record SECONDS":
      // every remote car's drawing frame by frame, its states as they came and
      // our own car's, to a CSV of their own (plugin/src/ride_record.cpp).
      let seconds = StringToFloat(StrAfterFirst(command, "record "));
      let started = TandemWheels.RideRecord(seconds);
      TandemNative.Log(s"vehicle ride record: \(seconds) s, \(started ? "started" : "one runs")");
    } else if StrBeginsWith(command, "vehicle ride hold ") {
      let moves = system.Moves();
      moves.m_rideHoldOff = Equals(command, "vehicle ride hold off");
      TandemNative.Log(s"vehicle ride hold: \(moves.m_rideHoldOff ? "off" : "on")");
    } else if StrBeginsWith(command, "vehicle camera watch") {
      // (test, vehicles.md "The ride's frame") "vehicle camera watch on|off":
      // the camera against the car our V is mounted to, read where the frame
      // is drawn (`ride camera: …` every 10 s); alone: the last window;
      // "vehicle camera watch dump [N]": the next N drawn frames (60), a
      // `ride dump: …` line each.
      if StrBeginsWith(command, "vehicle camera watch dump") {
        let count = StrAfterFirst(command, "dump");
        let frames = StrLen(count) > 1 ? StringToInt(StrAfterFirst(count, " ")) : 60;
        let dumping = TandemWheels.CameraDump(frames);
        TandemNative.Log(s"vehicle camera watch dump: \(frames) frames, \(dumping ? "done" : "watch off")");
      } else if Equals(command, "vehicle camera watch") {
        let seen = TandemWheels.CameraReport();
        let early = TandemWheels.RideEarlyReport();
        TandemNative.Log(s"vehicle camera watch: \(seen); \(early)");
      } else {
        let watch = Equals(command, "vehicle camera watch on");
        system.Moves().m_cameraWatch = watch;
        let watching = TandemWheels.CameraWatch(watch);
        TandemNative.Log(s"vehicle camera watch: \(watch ? "on" : "off"), \(watching ? "done" : "cannot run")");
      }
    } else if StrBeginsWith(command, "vehicle camera ") {
      // (test) our V's camera in a car: "vehicle camera fpp|close|medium|far".
      let how = StrAfterFirst(command, "camera ");
      let view = new vehicleRequestCameraPerspectiveEvent();
      view.cameraPerspective = Equals(how, "far") ? vehicleCameraPerspective.TPPFar : Equals(how, "medium") ? vehicleCameraPerspective.TPPMedium : Equals(how, "close") ? vehicleCameraPerspective.TPPClose : vehicleCameraPerspective.FPP;
      GetPlayer(system.GetGameInstance()).QueueEvent(view);
      TandemNative.Log(s"vehicle camera: \(how)");
    } else if StrBeginsWith(command, "vehicle lamps") {
      // (test, Traffic.reds LampsCommand) the headlights of the nearest
      // vehicles: "vehicle lamps", "vehicle lamps on|off|engine|mode".
      let street = TandemTraffic.Of(system.GetGameInstance());
      if IsDefined(street) {
        street.LampsCommand(command);
      }
    } else if Equals(command, "pose pause on") || Equals(command, "pose pause off") {
      TandemPuppetParts.Pause(system, Equals(command, "pose pause on"));
    } else if StrBeginsWith(command, "pose hips ") {
      // (test) a seated puppet's hips: "pose hips seat" (their height only,
      // the puppet's own place in its seat) or "pose hips stream".
      TandemNative.PoseSeatedHips(Equals(command, "pose hips seat") ? 1 : 0);
    } else {
      return false;
    }
    return true;
  }

  // vehicle clear, vehicle ride|unride, ride [npc|along|follow|hide|show],
  // vehicle probe [stop|ride|RECORD PATH].
  public static func MoreCommand(system: ref<TandemSystem>, command: String) -> Bool {
    if Equals(command, "vehicle clear") {
      // (experiment) delete the parked car copies: this froze the game
      // (engine-knowledge §13.6); run tools/game.sh bt if it does again.
      for car in system.m_parked {
        TandemNative.Log(s"vehicle clear: deleting \(EntityID.ToDebugStringDecimal(car))");
        TandemEntities.Delete(car);
      }
      ArrayClear(system.m_parked);
      ArrayClear(system.m_parkedOwner);
      ArrayClear(system.m_parkedOwners);
      TandemNative.Log("vehicle clear: done");
    } else if Equals(command, "vehicle ride") {
      // (test) our V into a free passenger seat (the front one if free) of
      // the first remote car copy.
      let seated = false;
      for puppet in system.m_puppets {
        if !seated && EntityID.IsDefined(puppet.car) {
          let car = TandemTraffic.Body(system.GetGameInstance(), puppet.car);
          let player = GetPlayer(system.GetGameInstance());
          let slot = TandemVehicles.FreeSlot(system.GetGameInstance(), car, n"seat_front_right", player.GetEntityID());
          if IsDefined(car) && IsNameValid(slot) && !VehicleComponent.IsDriverSlot(slot) {
            TandemVehicles.Seat(system.GetGameInstance(), player, car, slot);
            system.m_rideCar = puppet.car;
            system.m_rideSlot = slot;
            seated = true;
            TandemNative.Log(s"vehicle ride: in player \(puppet.player)'s car, seat \(NameToString(slot))");
          } else if IsDefined(car) {
            TandemNative.Log(s"vehicle ride: no free passenger seat in player \(puppet.player)'s car");
          }
        }
      }
    } else if Equals(command, "vehicle gone") || Equals(command, "vehicle gone raw") {
      // (test) the vehicle our V is in, a copy we spawned, deleted: as every
      // deletion of ours (our V is let out first), or raw, by the engine's
      // call alone, as a vehicle that goes on its own.
      let car: wref<VehicleObject>;
      let player = GetPlayer(system.GetGameInstance());
      let ours = VehicleComponent.GetVehicle(system.GetGameInstance(), player, car) && IsDefined(car) && GameInstance.GetDynamicEntitySystem().IsManaged(car.GetEntityID());
      TandemNative.Log(s"vehicle gone: raw \(Equals(command, "vehicle gone raw")), our V in a copy of ours \(ours), its state \(TandemAboard.State(system.GetGameInstance(), player))");
      if ours && Equals(command, "vehicle gone") {
        TandemEntities.Delete(car.GetEntityID());
      } else if ours {
        GameInstance.GetDynamicEntitySystem().DeleteEntity(car.GetEntityID());
      }
    } else if StrBeginsWith(command, "vehicle vstate ") {
      // (test) our V's vehicle state said from here, as its state machine
      // says it: on foot, to seated combat (2) and back, what the vehicle
      // camera guard is for (engine/guards.cpp; without it the game dies).
      let state = StringToInt(StrAfterLast(command, " "), 0);
      let psm = GameInstance.GetBlackboardSystem(system.GetGameInstance()).GetLocalInstanced(GetPlayer(system.GetGameInstance()).GetEntityID(), GetAllBlackboardDefs().PlayerStateMachine);
      if TandemNative.EngineOn("vehicle camera guard") {
        psm.SetInt(GetAllBlackboardDefs().PlayerStateMachine.Vehicle, state);
      }
      TandemNative.Log(s"vehicle vstate: \(state) said, guard on \(TandemNative.EngineOn("vehicle camera guard"))");
    } else if Equals(command, "vehicle unride") {
      TandemVehicles.Unseat(system.GetGameInstance(), GetPlayer(system.GetGameInstance()), system.m_rideCar, system.m_rideSlot);
      TandemNative.Log("vehicle ride: out");
    } else if StrBeginsWith(command, "vehicle radio wheel ") {
      // (test) vehicle radio wheel N: station N of the radio wheel picked,
      // through QuickSlotsManager.SendRadioEvent as the radio popup does
      // (our wrap tells TandemRadio it was our V's pick), and to the car V
      // sits in (the manager sends it there only when it saw V get in, which
      // our test ride's mount may not tell it).
      let player = GetPlayer(system.GetGameInstance());
      let car: wref<VehicleObject>;
      if VehicleComponent.GetVehicle(system.GetGameInstance(), player, car) && IsDefined(car) {
        let slots = player.GetQuickSlotsManager();
        if IsDefined(slots) {
          slots.SendRadioEvent(true, true, StringToInt(StrAfterLast(command, " "), 0));
        }
        let event = new VehicleRadioEvent();
        event.toggle = true;
        event.setStation = true;
        event.station = EnumInt(RadioStationDataProvider.GetRadioStationByUIIndex(StringToInt(StrAfterLast(command, " "), 0)));
        car.QueueEvent(event);
        TandemNative.Log(s"vehicle radio wheel: station \(event.station) asked");
      } else {
        TandemNative.Log("vehicle radio wheel: not in a car");
      }
    } else if Equals(command, "ride") {
      // (test) our ride and the others' (Transit.reds).
      if IsDefined(system.m_transit) {
        system.m_transit.Report(system, system.m_puppets);
      }
    } else if StrBeginsWith(command, "ride npc") {
      // (test) an NPC into a free seat of the vehicle our V sits in, brain
      // off (as a quest seats a companion): the host shares where it sits.
      // "ride npc into SLOT": Panam into that seat, taken or not (a scene
      // seating its companion where a partner's puppet sits).
      let into = StrBeginsWith(command, "ride npc into ");
      system.m_rideNpcSlot = into ? StringToName(StrAfterLast(command, " ")) : n"None";
      let record = into ? "Character.Panam" : StrLen(command) > 9 ? StrAfterFirst(StrAfterFirst(command, " "), " ") : "Character.Panam";
      let player = GetPlayer(system.GetGameInstance());
      let spec = new DynamicEntitySpec();
      spec.recordID = TDBID.Create(record);
      spec.position = player.GetWorldPosition();
      spec.position.X += 2.0;
      spec.orientation = player.GetWorldOrientation();
      spec.alwaysSpawned = true;
      spec.persistState = false;
      spec.persistSpawn = false;
      spec.spawnInView = true;
      spec.active = true;
      system.m_rideNpc = TandemEntities.Create(spec);
      system.m_rideNpcSeated = false;
      TandemNative.Log(s"ride npc: \(record) spawning");
    } else if Equals(command, "ride along") || Equals(command, "ride follow") {
      // (test) the answer to a partner's scene ride: ride along, or follow.
      if IsDefined(system.m_transit) {
        system.m_transit.Choose(Equals(command, "ride along"));
      }
    } else if Equals(command, "ride hide") || Equals(command, "ride show") {
      // (test) every puppet out of sight and back (PuppetVisibility.reds).
      let hide = Equals(command, "ride hide");
      for puppet in system.m_puppets {
        if hide {
          TandemVisibility.Hide(system.GetGameInstance(), puppet.player, n"test", 0.3);
        } else {
          TandemVisibility.Show(system.GetGameInstance(), puppet.player, n"test", 0.3);
        }
      }
      TandemNative.Log(s"ride: \(ArraySize(system.m_puppets)) puppet(s) \(hide ? "hidden" : "shown")");
    } else if StrBeginsWith(command, "touch probe") {
      TandemTouchProbe.Command(system, command);
    } else if Equals(command, "vehicle probe stop") {
      if IsDefined(system.m_vehicleProbe) {
        system.m_vehicleProbe.Stop();
        system.m_vehicleProbe = null;
      }
    } else if Equals(command, "vehicle probe ride") {
      // (test) our V into the probe car's front passenger seat.
      let probe = IsDefined(system.m_vehicleProbe) ? system.m_vehicleProbe.Body() : null;
      let player = GetPlayer(system.GetGameInstance());
      if IsDefined(probe) {
        let slot = TandemVehicles.FreeSlot(system.GetGameInstance(), probe, n"seat_front_right", player.GetEntityID());
        if IsNameValid(slot) && !VehicleComponent.IsDriverSlot(slot) {
          TandemVehicles.Seat(system.GetGameInstance(), player, probe, slot);
          system.m_rideCar = probe.GetEntityID();
          system.m_rideSlot = slot;
          TandemNative.Log(s"vehicle probe: our V in the probe car, seat \(NameToString(slot))");
        }
      } else {
        TandemNative.Log("vehicle probe: no probe car");
      }
    } else if StrBeginsWith(command, "bodies watch") {
      // (test) bodies watch | bodies watch off: when each body asked for came.
      system.WatchBodies(!Equals(command, "bodies watch off"));
    } else if StrBeginsWith(command, "vehicle churn") {
      // (test) vehicle churn [ROUNDS] | vehicle churn stop (VehicleProbe.reds).
      if IsDefined(system.m_vehicleChurn) {
        system.m_vehicleChurn.Stop();
        system.m_vehicleChurn = null;
      }
      if !Equals(command, "vehicle churn stop") {
        let rounds = StringToInt(StrAfterFirst(command, "vehicle churn "), 10);
        system.m_vehicleChurn = new TandemVehicleChurn();
        system.m_vehicleChurn.Start(system.GetGameInstance(), rounds);
      }
    } else if StrBeginsWith(command, "vehicle probe") {
      if IsDefined(system.m_vehicleProbe) {
        system.m_vehicleProbe.Stop();
      }
      // "vehicle probe [RECORD] [PATH]", in either order.
      let record = "Vehicle.v_standard2_archer_hella_player";
      let path = "teleport";
      let words = StrSplit(command, " ");
      let w = 2;
      while w < ArraySize(words) {
        let word = words[w];
        if StrBeginsWith(word, "Vehicle.") {
          record = word;
        } else if StrLen(word) > 0 {
          path = word;
        }
        w += 1;
      }
      system.m_vehicleProbe = new TandemVehicleProbe();
      system.m_vehicleProbe.Start(system.GetGameInstance(), record, path);
    } else {
      return false;
    }
    return true;
  }

  // (test) "ride npc": once the NPC exists, into a free passenger seat of
  // the vehicle our V sits in.
  public static func SeatRideNpc(system: ref<TandemSystem>) -> Void {
    if !EntityID.IsDefined(system.m_rideNpc) || system.m_rideNpcSeated {
      return;
    }
    let game = system.GetGameInstance();
    let npc = GameInstance.GetDynamicEntitySystem().GetEntity(system.m_rideNpc) as ScriptedPuppet;
    let car: wref<VehicleObject>;
    if !IsDefined(npc) || !VehicleComponent.GetVehicle(game, GetPlayer(game), car) || !IsDefined(car) {
      return;
    }
    TandemProxies.Pacify(npc);
    let slot = IsNameValid(system.m_rideNpcSlot) ? system.m_rideNpcSlot : TandemVehicles.FreeSlot(game, car, n"seat_front_right", npc.GetEntityID());
    system.m_rideNpcSeated = true;
    if !IsNameValid(slot) || VehicleComponent.IsDriverSlot(slot) {
      TandemNative.Log("ride npc: no free passenger seat in our vehicle");
      return;
    }
    TandemVehicles.Seat(game, npc, car, slot);
    TandemNative.Log(s"ride npc: seated in \(NameToString(slot)) of our vehicle");
  }
}
