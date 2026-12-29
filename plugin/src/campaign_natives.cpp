// The player's co-op playthroughs (tandem/campaigns.hpp, campaigns.txt next
// to the settings; docs/architecture/coop-menu.md, "Campaigns"):
// `TandemCampaignNative` static functions and its struct. Declared on the
// script side in scripts/tandem/CampaignNatives.reds: keep the two in sync
// (tools/check-natives.py reads every pair). The main menu tells what saves
// there are (SaveSeen, from its metadata callback) and which it loads; the
// world says when it loaded and saved, and whether it is a co-op campaign;
// the net thread says which host our V joined (campaign.hpp). The flow is
// core's (campaigns::Tracker, tested); this file reads and writes the book,
// holds the lock, logs and converts. Every function only takes our own lock
// (no engine call under it): any thread may call it.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "campaign.hpp"
#include "degradations.hpp"
#include "log.hpp"
#include "story.hpp"

#include "tandem/campaigns.hpp"
#include "tandem/files.hpp"

#include <RedLib.hpp>

#include <chrono>
#include <cmath>
#include <filesystem>
#include <fstream>
#include <mutex>
#include <optional>
#include <sstream>
#include <string>
#include <utility>

namespace tandem::plugin {
namespace {
struct State {
  std::mutex lock;
  std::filesystem::path file;
  bool loaded{};
  bool unreadSaid{};
  // The flow and its book (tandem/campaigns.hpp).
  campaigns::Tracker tracker;
};

State &The() {
  static State state;
  return state;
}

// Under the lock: the book, read once. A file that is there and cannot be
// read is asked for again at the next call, and nothing is written over it
// meanwhile (Store): the book it holds (which save is which host's V, the
// co-op campaigns) is not rebuilt from nothing.
void Load(State &state) {
  if (state.loaded)
    return;
  if (state.file.empty()) {
    state.loaded = true;
    return;
  }
  const auto text = files::ReadWhole(state.file);
  if (!text) {
    if (!std::exchange(state.unreadSaid, true))
      log::Warn("campaigns: {} could not be read: left as it is, nothing is noted until it can",
                log::Shown(state.file.filename()));
    return;
  }
  state.loaded = true;
  state.tracker.SetBook(campaigns::Parse(*text));
}

// Under the lock: the book written (false: it could not be).
bool Store(State &state) {
  if (state.file.empty())
    return true;
  if (!state.loaded)
    return false;
  // Whole or not at all: a game that dies while it writes keeps the book
  // it had.
  return files::WriteWhole(state.file, campaigns::Format(state.tracker.GetBook()));
}
} // namespace

// One save, for the menu. Plain fields only (the script VM aligns struct
// locals to 8).
struct TandemSave {
  std::int32_t index{-1}; // -1: none
  std::int32_t level{};
  Red::CString location;
  Red::CString playthrough;
  bool modded{};
};

// A co-op page of the main menu (TandemCoopMenu's navigation), as KeepPage
// and TakePage carry it. valid: false when none was kept.
struct TandemMenuPage {
  bool valid{};
  std::int32_t page{};
  std::int32_t cursor{};
  std::int32_t port{};
  Red::CString target;
  Red::CString hostKey;
  Red::CString hostName;
  Red::CString lastCode;
  Red::CString joinHostId;
};

namespace {
TandemSave ToScript(const std::optional<campaigns::Save> &save) {
  TandemSave out;
  if (!save)
    return out;
  out.index = save->index;
  out.level = save->level;
  out.location = Red::CString(save->location.c_str());
  out.playthrough = Red::CString(save->playthrough.c_str());
  out.modded = save->modded;
  return out;
}
} // namespace

namespace campaign {
void SetFile(std::filesystem::path file) {
  auto &state = The();
  std::lock_guard _(state.lock);
  state.file = std::move(file);
  state.loaded = false;
}

void JoinedWith(const std::string &host) {
  auto &state = The();
  bool stored = true;
  std::string playthrough;
  {
    std::lock_guard _(state.lock);
    Load(state);
    if (state.tracker.JoinedWith(host))
      stored = Store(state);
    playthrough = state.tracker.GetWorld().playthrough;
  }
  // (Said whether the book changed or not: a new V has no time to note yet,
  // its saves will say.)
  log::Info("campaign: our V noted for {} (playthrough {}{})", host, campaigns::Shown(playthrough),
            playthrough.empty() ? ", learnt from its saves' times at the next main menu" : "");
  if (!stored)
    log::Warn("campaign: could not write campaigns.txt");
}
} // namespace campaign

namespace {
// Under the lock: a read of the saves' metadata that ended, in words (said
// after the lock is released: Say).
std::optional<std::string> Ended(State &state, const std::optional<campaigns::ReadEnd> &end,
                                 bool &gaveUp) {
  if (!end)
    return std::nullopt;
  gaveUp = end->how == campaigns::ReadEnd::How::GaveUp;
  return campaigns::Describe(*end, state.tracker.GetBook());
}

void Say(const std::optional<std::string> &line, bool gaveUp) {
  if (!line)
    return;
  log::Info("{}", *line);
  // The co-op campaign and a host's V from last time are offered from the
  // saves that answered only.
  if (gaveUp)
    Degradations::Get().Fallback("saves unread", *line);
}
} // namespace

struct TandemCampaignNative : Red::IScriptable {
  // The main menu's list starts over: `listed` saves, the newest being read
  // (a read still running is cut, said).
  static void SavesReset(std::int32_t listed) {
    auto &state = The();
    std::optional<std::string> line;
    bool gaveUp = false;
    {
      std::lock_guard _(state.lock);
      Load(state);
      line =
          Ended(state, state.tracker.SavesReset(listed, std::chrono::steady_clock::now()), gaveUp);
    }
    Say(line, gaveUp);
  }

  // One save's metadata (the main menu's SaveMetadataInfo). Pending worlds
  // whose time it matches are learnt; the read's end said once all came.
  static void SaveSeen(std::int32_t index, Red::CString playthrough, float seconds, float level,
                       Red::CString location, std::uint64_t stamp, bool modded) {
    auto &state = The();
    bool stored = true, gaveUp = false;
    std::optional<std::string> line;
    {
      std::lock_guard _(state.lock);
      Load(state);
      if (state.tracker.SaveSeen({.index = index,
                                  .playthrough = playthrough.c_str(),
                                  .seconds = seconds,
                                  .level = static_cast<std::int32_t>(std::lround(level)),
                                  .location = location.c_str(),
                                  .stamp = stamp,
                                  .modded = modded}))
        stored = Store(state);
      line = Ended(state, state.tracker.ReadEnded(std::chrono::steady_clock::now()), gaveUp);
    }
    if (!stored)
      log::Warn("campaign: could not write campaigns.txt");
    Say(line, gaveUp);
  }

  // A save answered without metadata (its SaveMetadataInfo not valid).
  static void SaveInvalid(std::int32_t index) {
    auto &state = The();
    bool gaveUp = false;
    std::optional<std::string> line;
    {
      std::lock_guard _(state.lock);
      state.tracker.SaveInvalid(index);
      line = Ended(state, state.tracker.ReadEnded(std::chrono::steady_clock::now()), gaveUp);
    }
    Say(line, gaveUp);
  }

  // The main menu's tick: a read whose answers stopped coming gives up
  // (campaigns::kReadFor), said and registered (`saves unread`).
  static void SavesCheck() {
    auto &state = The();
    bool gaveUp = false;
    std::optional<std::string> line;
    {
      std::lock_guard _(state.lock);
      line = Ended(state, state.tracker.ReadEnded(std::chrono::steady_clock::now()), gaveUp);
    }
    Say(line, gaveUp);
  }

  // The main menu closes: a read still running is cut, said.
  static void SavesStop() {
    auto &state = The();
    bool gaveUp = false;
    std::optional<std::string> line;
    {
      std::lock_guard _(state.lock);
      line = Ended(state, state.tracker.ReadCut(), gaveUp);
    }
    Say(line, gaveUp);
  }

  // The main menu loads this save of its list (-1: a new game, or one it
  // does not know).
  static void Loading(std::int32_t index) {
    auto &state = The();
    std::lock_guard _(state.lock);
    state.tracker.Loading(index);
  }

  // A main menu closes on this co-op page (not the root): kept a moment for
  // the menu the game may open again at once.
  static void KeepPage(TandemMenuPage page) {
    auto &state = The();
    std::lock_guard _(state.lock);
    state.tracker.KeepPage({.page = page.page,
                            .cursor = page.cursor,
                            .port = page.port,
                            .target = page.target.c_str(),
                            .hostKey = page.hostKey.c_str(),
                            .hostName = page.hostName.c_str(),
                            .lastCode = page.lastCode.c_str(),
                            .joinHostId = page.joinHostId.c_str()},
                           std::chrono::steady_clock::now());
  }

  // The page a main menu closed on just now (valid), taken: the new one
  // opens on it. None after a load, or once it is older than a moment.
  static TandemMenuPage TakePage() {
    auto &state = The();
    std::lock_guard _(state.lock);
    TandemMenuPage out;
    if (const auto kept = state.tracker.TakePage(std::chrono::steady_clock::now())) {
      out.valid = true;
      out.page = kept->page;
      out.cursor = kept->cursor;
      out.port = kept->port;
      out.target = Red::CString(kept->target.c_str());
      out.hostKey = Red::CString(kept->hostKey.c_str());
      out.hostName = Red::CString(kept->hostName.c_str());
      out.lastCode = Red::CString(kept->lastCode.c_str());
      out.joinHostId = Red::CString(kept->joinHostId.c_str());
    }
    return out;
  }

  // A world is loaded (its playthrough time now; whether its save says it
  // is a co-op campaign). True: it is one (its save says so, or a test).
  static bool WorldLoaded(float seconds, bool marked) {
    auto &state = The();
    campaigns::Loaded loaded;
    bool stored = true;
    std::string playthrough;
    {
      std::lock_guard _(state.lock);
      Load(state);
      loaded = state.tracker.WorldLoaded(seconds, marked);
      if (loaded.changed)
        stored = Store(state);
      playthrough = state.tracker.GetWorld().playthrough;
    }
    // Whose record waits for this world's V (vrecord::Judge).
    Story::Get().VSave() = {.seconds = seconds, .playthrough = playthrough};
    log::Info("campaign: a world loaded at {:.1f} s of playthrough time, playthrough {}{}{}",
              seconds, campaigns::Shown(playthrough),
              loaded.distrusted ? " (not the save the menu loaded)" : "",
              loaded.campaign ? ": a co-op campaign" : "");
    if (!stored)
      log::Warn("campaign: could not write campaigns.txt");
    return loaded.campaign;
  }

  // The world was saved (its playthrough time then).
  static void WorldSaved(float seconds) {
    auto &state = The();
    bool stored = true;
    {
      std::lock_guard _(state.lock);
      Load(state);
      if (state.tracker.WorldSaved(seconds))
        stored = Store(state);
    }
    if (!stored)
      log::Warn("campaign: could not write campaigns.txt");
  }

  // This world is a co-op campaign from now on (on), or no longer (off).
  static void Mark(bool on) {
    auto &state = The();
    bool stored = true;
    std::string playthrough;
    {
      std::lock_guard _(state.lock);
      Load(state);
      if (state.tracker.Mark(on))
        stored = Store(state);
      playthrough = state.tracker.GetWorld().playthrough;
    }
    log::Info("campaign: this world is {}a co-op campaign (playthrough {})", on ? "" : "no longer ",
              campaigns::Shown(playthrough));
    if (!stored)
      log::Warn("campaign: could not write campaigns.txt");
  }

  static bool IsCampaign() {
    auto &state = The();
    std::lock_guard _(state.lock);
    return state.tracker.IsCampaign();
  }

  // The newest save of a co-op campaign in the main menu's list.
  static TandemSave CampaignSave() {
    auto &state = The();
    std::lock_guard _(state.lock);
    Load(state);
    return ToScript(state.tracker.CampaignSave());
  }

  // The newest save of the V this host was last joined with (its key:
  // TandemHost.key).
  static TandemSave LastV(Red::CString host) {
    auto &state = The();
    std::lock_guard _(state.lock);
    Load(state);
    return ToScript(state.tracker.LastV(host.c_str()));
  }

  // (tests: coop campaign next) The next world loads as a co-op campaign.
  static void TestNext() {
    auto &state = The();
    std::lock_guard _(state.lock);
    state.tracker.TestNext();
  }

  // What is known, in one line (coop campaign).
  static Red::CString CampaignReport() {
    auto &state = The();
    std::lock_guard _(state.lock);
    Load(state);
    return Red::CString(state.tracker.Report().c_str());
  }

  RTTI_IMPL_TYPEINFO(TandemCampaignNative);
  RTTI_IMPL_ALLOCATOR();
};
} // namespace tandem::plugin

RTTI_DEFINE_CLASS(tandem::plugin::TandemSave, "TandemSave", {
  RTTI_PROPERTY(index);
  RTTI_PROPERTY(level);
  RTTI_PROPERTY(location);
  RTTI_PROPERTY(playthrough);
  RTTI_PROPERTY(modded);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemMenuPage, "TandemMenuPage", {
  RTTI_PROPERTY(valid);
  RTTI_PROPERTY(page);
  RTTI_PROPERTY(cursor);
  RTTI_PROPERTY(port);
  RTTI_PROPERTY(target);
  RTTI_PROPERTY(hostKey);
  RTTI_PROPERTY(hostName);
  RTTI_PROPERTY(lastCode);
  RTTI_PROPERTY(joinHostId);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemCampaignNative, "TandemCampaignNative", {
  RTTI_METHOD(SavesReset);
  RTTI_METHOD(SaveSeen);
  RTTI_METHOD(SaveInvalid);
  RTTI_METHOD(SavesCheck);
  RTTI_METHOD(SavesStop);
  RTTI_METHOD(Loading);
  RTTI_METHOD(KeepPage);
  RTTI_METHOD(TakePage);
  RTTI_METHOD(WorldLoaded);
  RTTI_METHOD(WorldSaved);
  RTTI_METHOD(Mark);
  RTTI_METHOD(IsCampaign);
  RTTI_METHOD(CampaignSave);
  RTTI_METHOD(LastV);
  RTTI_METHOD(TestNext);
  RTTI_METHOD(CampaignReport);
});
