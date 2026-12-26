// What a guest is told of how the host's world works, once a session each
// (docs/architecture/strings.md, "A guest's notes"): whose world it is in and
// what it keeps, once it stands beside the host; that gigs are its own away
// from the host; that its own gig waits as the host comes near; who picks at
// the host's choice.

public class TandemGuestNotes {
  private let m_story: wref<TandemStorySystem>;
  // The world's note not said yet ("": none), and since when nothing holds it.
  private let m_world: String;
  private let m_freeSince: Float;
  private let m_apartSince: Float;
  private let m_saidApart: Bool;
  private let m_saidWaits: Bool;
  private let m_saidPicks: Bool;

  public static func New(story: ref<TandemStorySystem>) -> ref<TandemGuestNotes> {
    let notes = new TandemGuestNotes();
    notes.m_story = story;
    notes.m_freeSince = -1.0;
    notes.m_apartSince = -1.0;
    return notes;
  }

  // Our V is still to be brought beside the host (Travel.reds).
  public static func OnTheWay(game: GameInstance) -> Bool {
    let system = GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemSystem") as TandemSystem;
    let travel: ref<TandemTravel> = null;
    if IsDefined(system) {
      travel = system.Travel();
    }
    return IsDefined(travel) && travel.OnArrival();
  }

  // Long enough for the arrival to be asked for, and for its own word.
  public static func AfterArrival() -> Float {
    return 1.0;
  }

  // A drive round the block out of the host's reach says nothing.
  public static func ApartFor() -> Float {
    return 20.0;
  }

  // The host's world is on ours (VRecord.reds): said once we are there. Said
  // at once it came with the welcome, under the arrival's loading screen.
  public func World(key: String) -> Void {
    this.m_world = key;
    this.m_freeSince = -1.0;
  }

  // On a guest's story tick; `arriving`: our V is still on its way to the host.
  public func Tick(now: Float, arriving: Bool) -> Void {
    if arriving {
      this.m_freeSince = -1.0;
      this.m_apartSince = -1.0;
      return;
    }
    if this.m_freeSince < 0.0 {
      this.m_freeSince = now;
    }
    if StrLen(this.m_world) > 0 && now - this.m_freeSince >= TandemGuestNotes.AfterArrival() {
      this.Say(this.m_world);
      this.m_world = "";
    }
    this.TickApart(now);
  }

  private func TickApart(now: Float) -> Void {
    if this.m_saidApart {
      return;
    }
    if this.m_story.Grouped() || !this.m_story.Mirroring() {
      this.m_apartSince = -1.0;
    } else if this.m_apartSince < 0.0 {
      this.m_apartSince = now;
    } else if now - this.m_apartSince >= TandemGuestNotes.ApartFor() {
      this.m_saidApart = true;
      this.Say("Story-OnYourOwn");
    }
  }

  // The host's world leads again with a gig of ours under way (SetApart).
  public func OwnGigWaits() -> Void {
    if !this.m_saidWaits {
      this.m_saidWaits = true;
      this.Say("Story-OwnGigWaits");
    }
  }

  // The host's choice is on our screen (Dialogue.reds).
  public func HostPicks() -> Void {
    if !this.m_saidPicks {
      this.m_saidPicks = true;
      this.Say("Dialogue-HostPicks");
    }
  }

  // The session is over: all of it is news in the next one.
  public func Forget() -> Void {
    this.m_world = "";
    this.m_freeSince = -1.0;
    this.m_apartSince = -1.0;
    this.m_saidApart = false;
    this.m_saidWaits = false;
    this.m_saidPicks = false;
  }

  // 8 s: the HUD's warning line, not the side toast (a line of 30 letters).
  private func Say(key: String) -> Void {
    TandemText.NoticeAs(this.m_story.GetGameInstance(), SimpleMessageType.Neutral, 8.0, key, this.m_story.NameOf(this.m_story.HostPlayer()));
  }
}
