// Co-op campaigns (docs/architecture/coop-menu.md, "Campaigns"): whether
// this world is one and opens at the load, marked when hosted from the
// co-op menu, said, and the "coop campaign" commands. Out of System.reds,
// so that a change here re-runs only the scenarios that check it
// (tools/scenario-inputs.py).
public abstract class TandemCampaigns {
  // At the load: is this world a co-op campaign (its save says so), and
  // does it open? Hosted from the co-op menu (Start a new co-op game, Host
  // a saved game, Continue co-op campaign) it becomes one. Else, with no
  // session chosen, it opens to friends by the host's rule (tandem.ini
  // campaign: open and invite host it now, closed plays alone).
  public static func OpenCampaign(system: ref<TandemSystem>) -> Void {
    let seconds = EngineTime.ToFloat(GameInstance.GetPlaythroughTime(system.GetGameInstance()));
    let status = TandemNative.SessionStatus();
    let hosting = status.role == 1 && status.fromMenu;
    system.SetCampaign(TandemCampaignNative.WorldLoaded(seconds, system.Campaign()));
    system.m_campaignNotice = "";
    if hosting {
      system.m_copyCode = true;
      if !system.Campaign() {
        TandemCampaigns.MarkCampaign(system);
      }
      return;
    }
    if !system.Campaign() {
      return;
    }
    if status.role != 0 {
      TandemNative.Log("campaign: a co-op campaign loaded, a session chosen already");
      return;
    }
    let rule = TandemNative.Setting("campaign");
    if Equals(rule, "closed") {
      TandemNative.Log("campaign: a co-op campaign loaded: closed, played alone");
      system.m_campaignNotice = "Session-CampaignClosed";
      return;
    }
    TandemNative.StartHost(0);
    if !TandemNative.IsConfigured() {
      // Co-op is off (a startup check): the co-op menu says why.
      TandemNative.Log("campaign: a co-op campaign loaded: co-op is off, played alone");
      return;
    }
    TandemNative.Log(s"campaign: a co-op campaign loaded: \(rule), hosting as it loads");
    system.m_campaignNotice = "Session-CampaignOpen";
  }

  // This world is a co-op campaign from now on (the pause menu's Host this
  // game; the main menu's hosts at the load): saved with it.
  public static func MarkCampaign(system: ref<TandemSystem>) -> Void {
    // Hosting once our own save has loaded (AfterHome): that world, not the
    // host's we still stand in.
    if TandemWorldOverlay.TripHome() {
      TandemCampaignNative.TestNext();
      return;
    }
    system.SetCampaign(true);
    TandemCampaignNative.Mark(true);
  }

  public static func SayCampaign(system: ref<TandemSystem>) -> Void {
    if StrLen(system.m_campaignNotice) > 0 {
      TandemCoop.Notice(system.GetGameInstance(), system.m_campaignNotice);
      system.m_campaignNotice = "";
    }
  }

  // coop campaign [mark | unmark | next] (tools/game.sh cmd): what is known;
  // this world made a co-op campaign as the co-op menu's hosting makes it,
  // or no longer one (a test's cleanup); the next world loaded as one whose
  // save says so (no save written: the scenarios).
  public static func CampaignCommand(system: ref<TandemSystem>, arg: String) -> Void {
    if Equals(arg, "mark") {
      TandemCampaigns.MarkCampaign(system);
    } else if Equals(arg, "unmark") {
      system.SetCampaign(false);
      TandemCampaignNative.Mark(false);
    } else if Equals(arg, "next") {
      TandemCampaignNative.TestNext();
      TandemNative.Log("campaign: the next world loads as a co-op campaign");
    }
    TandemNative.Log(TandemCampaignNative.CampaignReport());
    TandemNative.Log(s"campaign: rule \(TandemNative.Setting("campaign")), system save says co-op campaign: \(system.Campaign())");
  }
}
