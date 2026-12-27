// A guest's gig under way and the host coming near (docs/architecture/
// regions.md, "Gigs: grouped or apart, and holding a region"): what becomes
// of it, told on both screens before the two games link. When: core
// own::GigNear. Which gig: the guest's game says it (proto::OwnGig).

public class TandemGigNotes {
  private let m_story: wref<TandemStorySystem>;
  // Told in this approach: the partner, or the host (a guest's own gig).
  private let m_told: array<Uint32>;
  private let m_askedAt: Float;
  // A guest: what the host was told last.
  private let m_sent: Bool;
  private let m_sentQuest: Uint32;
  private let m_sentGoesOn: Bool;

  public static func New(story: ref<TandemStorySystem>) -> ref<TandemGigNotes> {
    let notes = new TandemGigNotes();
    notes.m_story = story;
    return notes;
  }

  // A guest, each tick: its own gig under way (0: none).
  public func Ours(questHash: Uint32, goesOn: Bool) -> Void {
    if !this.m_sent || questHash != this.m_sentQuest || NotEquals(goesOn, this.m_sentGoesOn) {
      this.m_sent = true;
      this.m_sentQuest = questHash;
      this.m_sentGoesOn = goesOn;
      TandemStory.SendOwnGig(questHash, goesOn);
    }
    this.Near(this.m_story.HostPlayer(), questHash, this.m_story.DistanceToHost(), goesOn ? "Gig-OursGoesOn" : "Gig-OursWaits");
  }

  // The host, twice a second: each guest's.
  public func HostTick(now: Float, others: array<Uint32>) -> Void {
    if now - this.m_askedAt < 0.5 && now >= this.m_askedAt {
      return;
    }
    this.m_askedAt = now;
    for player in others {
      let key = TandemStory.PartnerGigGoesOn(player) ? "Gig-TheirsGoesOn" : "Gig-TheirsWaits";
      this.Near(player, TandemStory.PartnerGig(player), this.m_story.DistanceTo(player), key);
    }
  }

  private func Near(partner: Uint32, questHash: Uint32, metres: Float, key: String) -> Void {
    let said = ArrayContains(this.m_told, partner);
    let step = questHash == 0u ? (said ? 2 : 0) : TandemStory.OwnGigNear(said, metres);
    if step == 1 {
      ArrayPush(this.m_told, partner);
      this.Say(key, partner, questHash);
    } else if step == 2 {
      ArrayRemove(this.m_told, partner);
    }
  }

  private func Say(key: String, partner: Uint32, questHash: Uint32) -> Void {
    TandemText.NoticeAs(this.m_story.GetGameInstance(), SimpleMessageType.Neutral, 10.0, key, this.m_story.NameOf(partner), this.m_story.QuestTitle(questHash));
  }

  // Back after a lost line (Story.reds GuestJoin): the host forgot ours as the
  // line went. Said to it again; not to our player, who was told.
  public func SayAgain() -> Void {
    this.m_sent = false;
  }

  // The session is over.
  public func Forget() -> Void {
    ArrayClear(this.m_told);
    this.m_sent = false;
  }
}
