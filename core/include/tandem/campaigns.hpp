#pragma once

// The player's co-op playthroughs, as this game knows them (campaigns.txt,
// next to the settings; docs/architecture/coop-menu.md, "Campaigns"):
//
// - the host's co-op campaigns: playthroughs the co-op menu hosted (Start a
//   new co-op game, Host a saved game, Host this game). The main menu's
//   Continue co-op campaign loads the newest save of one;
// - the guest's V for each host: the playthrough it last joined that host
//   with. The next join of that host offers its newest save first.
//
// The game names a playthrough only in its list of saves (the main menu's
// SaveMetadataInfo.playthroughID). A world played is known by the save the
// menu loaded it from; else by its playthrough time at a load or a save,
// kept as pending and matched against that list the next time the main
// menu reads it (a save's playthrough time is the world's at that moment).

#include <chrono>
#include <cstddef>
#include <cstdint>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

namespace tandem::campaigns {
// One save of the game's list, as the main menu reads it.
struct Save {
  std::int32_t index{-1}; // the game's (0: the newest)
  std::string playthrough;
  double seconds{}; // its playthrough time
  std::int32_t level{};
  std::string location;  // where it was made, in the game's words
  std::uint64_t stamp{}; // when it was made (the game's timestamp, only compared)
  bool modded{};

  bool operator==(const Save &) const = default;
};

// A world whose playthrough is not known yet: its playthrough time at a load
// or a save, and what it is.
struct Pending {
  std::string host; // "": one of our co-op campaigns; else the host its V joined
  double seconds{};

  bool operator==(const Pending &) const = default;
};

// The V a guest last joined a host with.
struct Guest {
  std::string host; // HostKey
  std::string playthrough;

  bool operator==(const Guest &) const = default;
};

struct Book {
  std::vector<std::string> campaigns; // newest first
  std::vector<Guest> guests;          // newest first, one per host
  std::vector<Pending> pending;       // newest first

  bool operator==(const Book &) const = default;
};

// The world being played: its playthrough when the menu loaded it from a
// save it read, and its playthrough time at its load and at each save.
struct World {
  std::string playthrough; // "": not known
  std::vector<double> seconds;
};

// A save's playthrough time and a world's agree within this.
inline constexpr double kMatchSeconds = 5.0;
// Earlier than this a world has no save of its own to match (a new game).
inline constexpr double kMinSeconds = 60.0;
inline constexpr std::size_t kMaxCampaigns = 16;
inline constexpr std::size_t kMaxGuests = 16;
inline constexpr std::size_t kMaxPending = 32;

// The file: "campaign ID", "guest ID HOST", "pending SECONDS [HOST]" lines;
// others are skipped.
Book Parse(std::string_view text);
std::string Format(const Book &book);

// The key a host goes by: "address:port" joined by address; "name:NAME" (in
// lower case) joined by a join code, which changes from session to session.
std::string HostOfAddress(std::string_view address, std::uint16_t port);
std::string HostOfName(std::string_view name);

// This world is a co-op campaign; its V joined `host`. True: the book changed.
bool MarkCampaign(Book &book, const World &world);
bool JoinedWith(Book &book, const World &world, std::string_view host);
// It is no co-op campaign (any more): forgotten. True: the book changed.
bool Unmark(Book &book, const World &world);
bool IsCampaign(const Book &book, std::string_view playthrough);

// The menu's list read: each pending world whose time matches saves of one
// playthrough alone becomes that playthrough. True: the book changed.
bool Learn(Book &book, const std::vector<Save> &saves);

// The newest save of a co-op campaign; of the V `host` was last joined with.
std::optional<Save> LatestCampaign(const Book &book, const std::vector<Save> &saves);
std::optional<Save> LatestOf(const Book &book, std::string_view host,
                             const std::vector<Save> &saves);

// The key of a host joined by its host ID on the relay: "id:HEX".
std::string HostOfId(std::string_view hostId);
// A playthrough as the log shows it ("not known" for none).
std::string Shown(std::string_view playthrough);

// A world's playthrough time at its load and the save the menu loaded it
// from disagree by more than this: not that save after all.
inline constexpr double kLoadedFromSeconds = 30.0;
inline constexpr std::size_t kMaxWorldTimes = 16;
// The game closes its main menu and opens it again (likely its engagement
// screen event: MenuScenario_PreGameSubMenu.OnHandleEngagementScreen): at
// once on 2.50, on 2.51 once a key is pressed on the title screen it shows
// meanwhile, which may be a while (45 s in coop-lobby, 2026-12-20: the page
// was lost at 3 s); a page kept longer ago was for another visit.
inline constexpr std::chrono::steady_clock::duration kPageKeptFor = std::chrono::minutes(5);

// A co-op page of the main menu (TandemCoopMenu's navigation), kept from a
// menu the game closed for the one it opens next.
struct Page {
  std::int32_t page{}, cursor{}, port{};
  std::string target, hostKey, hostName, lastCode, joinHostId;

  bool operator==(const Page &) const = default;
};

// The main menu's read of its saves' metadata: the newest kSavesRead asked
// for at once, every answer awaited kReadFor at most.
inline constexpr std::int32_t kSavesRead = 40;
inline constexpr std::chrono::steady_clock::duration kReadFor = std::chrono::seconds(20);

// How a read of the saves' metadata ended, said once.
struct ReadEnd {
  enum class How {
    Done,   // every save asked for answered
    GaveUp, // kReadFor passed with some unanswered (a fallback)
    Cut,    // the menu read its list again, or closed
  };
  How how{};
  std::int32_t asked{};              // the newest saves, kSavesRead at most
  std::int32_t answered{};           // of those, answered (with metadata or not)
  std::int32_t invalid{};            // answered without metadata
  std::int32_t learnt{};             // pending worlds learnt from them
  std::vector<std::int32_t> missing; // asked and not answered (GaveUp, Cut)

  bool operator==(const ReadEnd &) const = default;
};
// Its log line, with what the book knows now: "campaign: learnt from the
// saves: …" when done.
std::string Describe(const ReadEnd &end, const Book &book);

// What a world's load found.
struct Loaded {
  bool campaign{};   // a co-op campaign (its save says so, or a test)
  bool distrusted{}; // not the save the menu loaded (its time disagrees)
  bool changed{};    // the book changed
};

// The flow around the book (campaign_natives.cpp is its glue): the main
// menu's list of saves, the save it loads, the world being played and the
// hosts its V joined. Plain values, the time passed in; no file and no lock
// (the plugin reads and writes the book, GetBook/SetBook, and holds the lock).
// Each bool answer: the book changed (to be written).
class Tracker {
public:
  const Book &GetBook() const { return m_book; }
  void SetBook(Book book) { m_book = std::move(book); }
  const World &GetWorld() const { return m_world; }
  std::size_t SavesKnown() const { return m_saves.size(); }

  // The main menu's list starts over: `listed` saves, the newest kSavesRead
  // being read from `now`. A read still running is cut (its end).
  std::optional<ReadEnd> SavesReset(std::int32_t listed, std::chrono::steady_clock::time_point now);
  // One save's metadata: pending worlds whose time it matches are learnt.
  bool SaveSeen(Save save);
  // A save answered without metadata.
  void SaveInvalid(std::int32_t index);
  // The read's end, once: every save asked for answered, or kReadFor passed
  // since its start (GaveUp).
  std::optional<ReadEnd> ReadEnded(std::chrono::steady_clock::time_point now);
  // The menu closed: a read still running is cut (its end).
  std::optional<ReadEnd> ReadCut();
  // The main menu loads this save of its list (-1: a new game, or one it
  // does not know). A kept page is dropped.
  void Loading(std::int32_t index);
  // A main menu closes on this co-op page: kept a moment (kPageKeptFor).
  void KeepPage(Page page, std::chrono::steady_clock::time_point now);
  // The page kept just now, taken (none once older than kPageKeptFor).
  std::optional<Page> TakePage(std::chrono::steady_clock::time_point now);
  // A world is loaded (its playthrough time now; whether its save says it
  // is a co-op campaign).
  Loaded WorldLoaded(double seconds, bool marked);
  // The world was saved (its playthrough time then).
  bool WorldSaved(double seconds);
  // This world is a co-op campaign from now on (on), or no longer (off).
  bool Mark(bool on);
  // Our V was welcomed by `host` (its key): noted for it.
  bool JoinedWith(const std::string &host);
  bool IsCampaign() const { return m_campaign; }
  // The newest save of a co-op campaign in the menu's list; of the V `host`
  // was last joined with.
  std::optional<Save> CampaignSave() const;
  std::optional<Save> LastV(std::string_view host) const;
  // (tests: coop campaign next) The next world loads as a co-op campaign.
  void TestNext() { m_testNext = true; }
  // What is known, in one line (coop campaign).
  std::string Report() const;

private:
  // The world noted again for what it is, after a new time.
  bool Note();
  // A save of the read answered.
  void Answered(std::int32_t index);
  // The read running, ended as `how`.
  ReadEnd EndRead(ReadEnd::How how);

  Book m_book;
  std::vector<Save> m_saves; // the main menu's list, as its metadata came
  // The read of that list (SavesReset … ReadEnded).
  bool m_reading{};
  std::chrono::steady_clock::time_point m_readAt;
  std::vector<bool> m_answered; // per save asked for
  std::int32_t m_invalid{};
  std::int32_t m_learnt{};
  std::int32_t m_loading{-1};
  World m_world;
  bool m_campaign{};
  std::vector<std::string> m_joined;
  bool m_testNext{};
  std::optional<Page> m_kept;
  std::chrono::steady_clock::time_point m_keptAt;
};
} // namespace tandem::campaigns
