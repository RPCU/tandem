// A move of our V with a full screen over our world (docs/architecture/
// travel.md, "Screens"): a shop, a ripperdoc, a stash, the hub menu, any
// menu. A far move's loading screen hides such a screen without its close,
// and a shop's stop of our world's time (VendorStash) stays behind it
// (research time.md §13.442). Every move of our V we make asks first
// (FreeToMove): a move that can wait waits for the screen to close; one
// that cannot (a respawn, a scripted kill, a landing's put-back) closes
// the screen first through its own close. The choice is core's
// (story::MoveOverScreen).

public class TandemScreens {
  private let m_game: GameInstance;
  // When the close was asked (real time, 0: none) and the moves that said
  // they wait, until the screen is gone.
  private let m_closeAsked: Float;
  private let m_waiting: array<String>;

  public func Start(game: GameInstance) -> Void {
    this.m_game = game;
  }

  public static func Of(game: GameInstance) -> ref<TandemScreens> {
    let system = TandemSystem.Of(game);
    return IsDefined(system) ? system.Screens() : null;
  }

  // Whether a move of our V (`why` names it in the log) may go now. False:
  // not now, asked again at a later tick. `urgent`: it cannot wait, the
  // screen is closed first. Out of a session (the strand's way back after
  // a leave, a landing's put-back): every move waits, nothing closed.
  public static func FreeToMove(game: GameInstance, urgent: Bool, why: String) -> Bool {
    let screens = TandemScreens.Of(game);
    if IsDefined(screens) {
      return screens.Free(urgent, why);
    }
    let menu = TandemScreens.Up(game);
    let stash = GameInstance.GetTimeSystem(game).IsTimeDilationActive(n"VendorStash");
    let act = TandemStory.MoveOverScreen(menu, stash && !menu, false, -1.0);
    if act == 3 {
      TandemTime.GiveBackMenuStop(game);
    }
    return act == 0 || act == 3;
  }

  // A screen over our world (UI_System.IsInMenu).
  public static func Up(game: GameInstance) -> Bool {
    return TandemDialogue.MenuOpen(game);
  }

  public func Free(urgent: Bool, why: String) -> Bool {
    let menu = TandemScreens.Up(this.m_game);
    let stash = GameInstance.GetTimeSystem(this.m_game).IsTimeDilationActive(n"VendorStash");
    let now = TandemClock.Real(this.m_game);
    let closing = this.m_closeAsked > 0.0 ? now - this.m_closeAsked : -1.0;
    let act = TandemStory.MoveOverScreen(menu, stash && !menu, urgent, closing);
    if act == 1 {
      this.SayWait(why);
      return false;
    }
    if act == 2 {
      this.Close(why, now);
      return false;
    }
    if act == 3 {
      TandemTime.GiveBackMenuStop(this.m_game);
    } else if act == 4 {
      TandemDegraded.Fallback("screen not closed", s"\(why) could not wait: the screen over our world was still up \(RoundF(closing)) s after its close was asked; moved over it");
    }
    this.Gone(why);
    return true;
  }

  private func SayWait(why: String) -> Void {
    if !ArrayContains(this.m_waiting, why) {
      ArrayPush(this.m_waiting, why);
      TandemNative.Log(s"screens: \(why) waits for the screen over our world to close");
    }
  }

  // Through the screen's own close: a shop's (TandemVendors.CloseScreen),
  // else the request every hub menu's scenario closes on
  // (ForceCloseHubMenuEvent, as vanilla's own controllers send it; the
  // scenarios with another close take it below).
  private func Close(why: String, now: Float) -> Void {
    this.m_closeAsked = MaxF(now, 0.001);
    let vendors = TandemVendors.Of(this.m_game);
    let shop = IsDefined(vendors) && vendors.CloseScreen();
    if !shop {
      GameInstance.GetUISystem(this.m_game).QueueEvent(new ForceCloseHubMenuEvent());
    }
    TandemNative.Log(s"screens: \(why) cannot wait: the screen over our world asked to close (\(shop ? "the shop's own close" : "the menu's close request"))");
  }

  private func Gone(why: String) -> Void {
    if this.m_closeAsked > 0.0 || ArraySize(this.m_waiting) > 0 {
      TandemNative.Log(s"screens: the screen over our world is gone: \(why) goes");
    }
    this.m_closeAsked = 0.0;
    ArrayClear(this.m_waiting);
  }
}

// The menus whose scenario closes on its own event, not on the hub menu's
// close request: that request (ForceCloseHubMenuEvent, which
// gameuiInGameMenuGameController turns into OnCloseHubMenuRequest, final.reds
// 2.51:350689) runs their own close. A breach, an arcade game and the pause
// menu refuse it as vanilla declares (an empty OnCloseHubMenuRequest); a time
// skip under way is not cut.

@addMethod(MenuScenario_Wardrobe)
protected cb func OnCloseHubMenuRequest() -> Bool {
  this.OnWardrobeClose();
}

@addMethod(MenuScenario_CharacterCustomizationMirror)
protected cb func OnCloseHubMenuRequest() -> Bool {
  this.OnCancel();
}

@addMethod(MenuScenario_DelamainTaxi)
protected cb func OnCloseHubMenuRequest() -> Bool {
  this.OnCancel();
}

@addMethod(MenuScenario_FastTravel)
protected cb func OnCloseHubMenuRequest() -> Bool {
  this.OnBack();
}
