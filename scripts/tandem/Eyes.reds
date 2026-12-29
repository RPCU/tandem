// A partner's eyes on its puppet (docs/architecture/presence.md, "Eyes"): on a
// holocall, scanning, while a quickhack of theirs uploads, they glow as the
// game's own people's do. The effects are the ones every person of the game
// has on both eyes (research presence.md §13.529), V's third-person body too:
// nothing of ours is drawn. Which one, and when: core's presence::EyesOf.

// What one puppet's eyes show, on which body.
public class TandemEyesShown {
  public let player: Uint32;
  public let body: EntityID;
  public let eyes: Int32;
}

public class TandemEyes {
  private let m_shown: array<ref<TandemEyesShown>>;
  private let m_lookAt: Float;

  // The game's own effect for each (presence::Eyes): V's on a holocall
  // (q307's), a doorman's who looks V over, a netrunner's who hacks.
  public static func Effect(eyes: Int32) -> CName {
    switch eyes {
      case 1:
        return n"eye_glow_gold";
      case 2:
        return n"eye_glow_blue";
      case 3:
        return n"eye_glow_red";
      default:
        return n"None";
    }
  }

  // proto::kPresenceCall for our own V: the phone's call is on, a story's or
  // a partner's (ringing is no call yet).
  public static func OurCall(game: GameInstance) -> Int32 {
    let board = GameInstance.GetBlackboardSystem(game).Get(GetAllBlackboardDefs().UI_ComDevice);
    if !IsDefined(board) {
      return 0;
    }
    let info = board.GetVariant(GetAllBlackboardDefs().UI_ComDevice.PhoneCallInformation);
    if !IsDefined(info) {
      return 0;
    }
    let call = FromVariant<PhoneCallInformation>(info);
    return Equals(call.callPhase, questPhoneCallPhase.StartCall) ? 128 : 0;
  }

  // Our V on a call: whether it is sent with its hand at its ear (core's
  // pose::HoldsCall), by what else it does now. `was`: it is.
  public static func HoldCall(game: GameInstance, player: ref<PlayerPuppet>, call: Bool, was: Bool) -> Bool {
    if !call && !was {
      return false;
    }
    let psm = GameInstance.GetBlackboardSystem(game).GetLocalInstanced(player.GetEntityID(), GetAllBlackboardDefs().PlayerStateMachine);
    let velocity = player.GetVelocity();
    let hands = TDBID.IsValid(TandemWeapons.Held(player, t"AttachmentSlots.WeaponRight")) || TDBID.IsValid(TandemWeapons.Held(player, t"AttachmentSlots.WeaponLeft"));
    let system = GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemSystem") as TandemSystem;
    let revive = IsDefined(system) ? system.Revive() : null;
    let up = !player.IsDead() && !(IsDefined(revive) && revive.IsDown());
    return TandemNative.PoseCall(call, TandemMovement.Flags(psm), Vector4.Length2D(velocity), hands, player.IsInCombat(), VehicleComponent.IsMountedToVehicle(game, player), PlayerPuppet.GetSceneTier(player), up, was);
  }

  // Ten times a second.
  public func Tick(now: Float, system: ref<TandemSystem>) -> Void {
    if now >= this.m_lookAt - 0.1 && now < this.m_lookAt {
      return;
    }
    this.m_lookAt = now + 0.1;
    for player in system.PuppetPlayers() {
      let body = system.PuppetOf(player);
      if IsDefined(body) {
        this.Show(this.Of(player), body, this.Wanted(system.GetGameInstance(), player));
      }
    }
  }

  private func Wanted(game: GameInstance, player: Uint32) -> Int32 {
    let flags = TandemPresence.Flags(player);
    let hacks = TandemHacks.Get(game);
    return TandemPresence.Eyes(this.StatusOf(game, player, flags), TandemVisibility.IsHidden(game, player), flags, TandemNative.TimeAbilities(player), IsDefined(hacks) && hacks.Uploads(game, player));
  }

  // What the party list says of it (presence::StatusOf).
  private func StatusOf(game: GameInstance, player: Uint32, flags: Int32) -> Int32 {
    let story = TandemStorySystem.Get(game);
    let away = TandemElsewhere.Get(game);
    let known = IsDefined(away) ? away.Find(player) : null;
    return TandemPresence.Status(TandemNative.RemoteLife(player), IsDefined(known) ? known.place : 0, IsDefined(story) ? story.TierOf(player) : 0, IsDefined(story) ? story.StoryFlagsOf(player) : 0, false, flags, TandemRemoteView.SortOf(player) >= 0, false);
  }

  private func Show(shown: ref<TandemEyesShown>, body: ref<GameObject>, wanted: Int32) -> Void {
    if shown.body != body.GetEntityID() {
      // A new body: what glowed on the old one went with it.
      shown.body = body.GetEntityID();
      shown.eyes = 0;
    }
    let eyes = Max(wanted, 0);
    if eyes == shown.eyes {
      return;
    }
    if shown.eyes > 0 {
      this.Play(body, TandemEyes.Effect(shown.eyes), wanted < 0 ? -1 : 0);
    }
    if eyes > 0 {
      this.Play(body, TandemEyes.Effect(eyes), 1);
    }
    shown.eyes = eyes;
    TandemNative.Log(s"eyes: player \(shown.player)'s \(eyes == 0 ? "glow no more" : "glow, " + NameToString(TandemEyes.Effect(eyes)))\(wanted < 0 ? ", at once" : "")");
  }

  // 1 starts it, 0 ends its loop (half a second of fading), -1 stops it.
  private func Play(body: ref<GameObject>, effect: CName, how: Int32) -> Void {
    if how > 0 {
      GameObjectEffectHelper.StartEffectEvent(body, effect, false);
    } else if how == 0 {
      GameObjectEffectHelper.BreakEffectLoopEvent(body, effect);
    } else {
      GameObjectEffectHelper.StopEffectEvent(body, effect);
    }
  }

  private func Of(player: Uint32) -> ref<TandemEyesShown> {
    for shown in this.m_shown {
      if shown.player == player {
        return shown;
      }
    }
    let shown = new TandemEyesShown();
    shown.player = player;
    ArrayPush(this.m_shown, shown);
    return shown;
  }

  // Its puppet is gone, or its body is built again.
  public func Forget(player: Uint32) -> Void {
    let kept: array<ref<TandemEyesShown>>;
    for shown in this.m_shown {
      if shown.player != player {
        ArrayPush(kept, shown);
      }
    }
    this.m_shown = kept;
  }

  // The session ended (its puppets go with it).
  public func End(game: GameInstance) -> Void {
    for shown in this.m_shown {
      let body = GameInstance.FindEntityByID(game, shown.body) as GameObject;
      if shown.eyes > 0 && IsDefined(body) {
        this.Play(body, TandemEyes.Effect(shown.eyes), -1);
      }
    }
    ArrayClear(this.m_shown);
  }
}
