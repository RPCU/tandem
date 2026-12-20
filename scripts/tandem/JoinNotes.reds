// The join notes (quest-carryover.md stage A2, "Edge cases, ruled";
// story-coop.md plan 7): a guest joining a host whose story is elsewhere is
// told so once, at its join. The host says its story mark
// (proto::StoryProgress: main quests succeeded, Phantom Liberty begun, past
// the point of no return); the guest takes its own from its journal before
// the host's replaces it, and core's carry::NoteFor says which note.
public class TandemJoinNotes {
  private let m_game: GameInstance;
  private let m_journal: wref<JournalManager>;
  private let m_nextAt: Float;
  private let m_hosting: Bool;

  public func Start(game: GameInstance, journal: wref<JournalManager>) -> Void {
    this.m_game = game;
    this.m_journal = journal;
  }

  // Main quests succeeded in our journal (X) and whether our story has begun
  // Phantom Liberty (Y: 1).
  private func Mark() -> Vector2 {
    let context: JournalRequestContext;
    context.stateFilter.active = true;
    context.stateFilter.succeeded = true;
    context.stateFilter.failed = true;
    context.stateFilter.inactive = false;
    let quests: array<wref<JournalEntry>>;
    this.m_journal.GetQuests(context, quests);
    let done = 0;
    let ep1 = false;
    for entry in quests {
      let quest = entry as JournalQuest;
      if IsDefined(quest) && Equals(quest.GetType(), gameJournalQuestType.MainQuest) {
        if Equals(this.m_journal.GetEntryState(quest), gameJournalEntryState.Succeeded) {
          done += 1;
        }
        if this.m_journal.IsEp1Entry(quest) {
          ep1 = true;
        }
      }
    }
    return new Vector2(Cast<Float>(done), ep1 ? 1.0 : 0.0);
  }

  // ---- host ----

  public func HostStart() -> Void {
    this.m_hosting = true;
    this.m_nextAt = 0.0;
  }

  // Every 10 s: our mark, said when it changed (the endpoint keeps it).
  public func HostTick(now: Float) -> Void {
    if !this.m_hosting || (now < this.m_nextAt && this.m_nextAt - now <= 10.0) {
      return;
    }
    this.m_nextAt = now + 10.0;
    let mark = this.Mark();
    TandemStory.SendProgress(Cast<Int32>(mark.X), mark.Y > 0.5, TandemStory.PastNoReturn());
  }

  public func Stop() -> Void {
    this.m_hosting = false;
  }

  // ---- guest ----

  // Our welcome, before the host's journal replaces ours.
  public func GuestJoin() -> Void {
    this.m_hosting = false;
    let mark = this.Mark();
    TandemStory.OwnProgress(Cast<Int32>(mark.X), mark.Y > 0.5);
    TandemNative.Log(s"story: our own story mark: \(RoundF(mark.X)) main quests done, Phantom Liberty \(mark.Y > 0.5 ? "begun" : "not begun")");
  }

  // Once both marks are known: the note, once a session.
  public func GuestTick(hostName: String) -> Void {
    let note = TandemStory.JoinNote();
    if note == 1 {
      TandemText.Notice(this.m_game, "Story-NoteAhead", hostName);
    } else if note == 2 {
      TandemText.Notice(this.m_game, "Story-NoteEnding", hostName);
    } else if note == 3 {
      TandemText.Notice(this.m_game, "Story-NoteBehind", hostName);
    }
    if note > 0 {
      TandemNative.Log(s"story: join note \(note) (1 ahead, 2 the ending, 3 behind)");
    }
  }
}

// "Done in co-op with NAME" (quest-carryover.md, tier 3): the pause menu's
// Co-op page lists the story quests our V played with a host, from the
// ledger in our save (carry::DoneInCoop), each with its host's name (the
// ledger keeps it too).
public abstract class TandemDoneCoop {
  // In a game (the ledger is our save's) with a story quest in it.
  public static func Shown(inGame: Bool) -> Bool {
    return inGame && TandemStory.CarryDoneCount() > 0;
  }

  // script logic: the list's words, one line a quest, its title from our
  // journal and its host's name from the ones our save keeps.
  public static func MenuText() -> String {
    let game = GetGameInstance();
    let journal = GameInstance.GetJournalManager(game);
    let text = "";
    let done = TandemStory.CarryDone();
    for entry in done {
      let quest: wref<JournalQuest> = null;
      if IsDefined(journal) {
        quest = journal.GetEntry(entry.quest) as JournalQuest;
      }
      let title = IsDefined(quest) ? GetLocalizedText(quest.GetTitle(journal)) : "";
      if StrLen(title) == 0 {
        title = TandemText.Get("Done-Unknown");
      }
      let host = TandemStory.CarryHostName(entry.host);
      if StrLen(host) == 0 {
        host = TandemText.Get("Done-SomeHost");
      }
      let line = TandemText.F(entry.completed ? "Done-Line" : "Done-LineUnfinished", title, host);
      text += (StrLen(text) > 0 ? "\n" : "") + line;
    }
    return StrLen(text) > 0 ? text : TandemText.Get("Done-None");
  }
}
