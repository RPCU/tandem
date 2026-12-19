// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "exceptions.hpp"

#include "activity.hpp"

#include "degradations.hpp"
#include "engine/access.hpp"
#include "engine/quests.hpp"
#include "engine/scenes.hpp"
#include "log.hpp"
#include "story.hpp"

#include <RED4ext/ResourceDepot.hpp>
#include <RED4ext/TweakDB.hpp>

#include <format>
#include <fstream>
#include <mutex>
#include <sstream>
#include <string>
#include <vector>

namespace tandem::plugin {
namespace {
using exceptions::Kind;

std::mutex g_lock;
std::shared_ptr<const exceptions::List> g_list = std::make_shared<const exceptions::List>();
std::string g_file = "exceptions.txt";

void Keep(exceptions::List list) {
  auto kept = std::make_shared<const exceptions::List>(std::move(list));
  std::lock_guard _(g_lock);
  g_list = std::move(kept);
}

// What uses the lists takes them (again: each call replaces the last).
void Apply(const exceptions::List &list) {
  engine::SetScenePrivacy({list.Keys(Kind::Actor, "private"), list.Keys(Kind::Scene, "private"),
                           list.Keys(Kind::Scene, "public")});
  engine::SetFreezePhases(list.Keys(Kind::Phase, "world"), list.Keys(Kind::Phase, "gig"),
                          list.Keys(Kind::Phase, "activity"), list.Keys(Kind::Phase, "story"));
  SetMoments(list);
  SetHomeScenes(list.Keys(Kind::Scene, "home"));
}

// The resource path an entry names ("": none: a hash, a piece of a journal
// path, a name).
std::string PathOf(const exceptions::Entry &entry) {
  if (entry.kind == Kind::Phase || entry.kind == Kind::Scene)
    return entry.key;
  if (entry.kind != Kind::Moment)
    return {};
  const auto colon = entry.key.find(':');
  if (colon == std::string::npos || entry.key.starts_with("quest:"))
    return {};
  auto path = entry.key.substr(colon + 1);
  return path.starts_with("0x") || path.starts_with("0X") ? std::string{} : path;
}
} // namespace

void LoadExceptions(const std::filesystem::path &file, const Config &config) {
  g_file = log::Shown(file.filename());
  exceptions::List list;
  std::size_t fromFile = 0;
  bool read = false;
  if (std::ifstream in(file); in) {
    read = true;
    std::stringstream text;
    text << in.rdbuf();
    std::vector<std::string> errors;
    list = exceptions::Parse(text.str(), &errors);
    fromFile = list.Size();
    for (const auto &error : errors)
      log::Warn("exceptions: {} {}", g_file, error);
  } else {
    // Not a lesser path to take quietly: without its phase lines the whole
    // open world would wait on a frozen guest, and no scene or contact be
    // private. The freeze is core: no session (degradations.md).
    log::Error("exceptions: no {} beside tandem.dll: reinstall tandem", g_file);
    engine::FeatureOff(engine::feature::kQuestFreeze,
                       std::format("no {} beside tandem.dll (which quest phases are the open "
                                   "world's, whose scenes are private): reinstall tandem",
                                   g_file));
  }
  // tandem.ini's older private_actors replaces the file's list.
  if (config.actorsReplaced)
    list.Drop(Kind::Actor);
  for (const auto &line : config.exceptions) {
    std::string error;
    if (!list.AddLine(line, error))
      log::Warn("exceptions: tandem.ini `{}`: {}", line, error);
  }
  // A file there that gives no open-world phase (emptied, saved as UTF-16 by
  // an editor) is as bad as none: the guest's whole open world would wait.
  if (read && list.Keys(Kind::Phase, "world").empty()) {
    log::Error("exceptions: {} lists no open-world phase: reinstall tandem", g_file);
    engine::FeatureOff(engine::feature::kQuestFreeze,
                       std::format("{} lists no open-world phase (emptied, or not saved as "
                                   "UTF-8): reinstall tandem",
                                   g_file));
  }
  log::Info("exceptions: {} entries ({} from {}, the rest from tandem.ini): {} phases, {} "
            "moments, {} private actors, {} host-only contacts, {} scenes, {} homes' scenes, {} "
            "quest objects",
            list.Size(), fromFile, g_file,
            list.Keys(Kind::Phase, "world").size() + list.Keys(Kind::Phase, "activity").size() +
                list.Keys(Kind::Phase, "gig").size() + list.Keys(Kind::Phase, "story").size(),
            list.Keys(Kind::Moment, "watch").size() + list.Keys(Kind::Moment, "play").size(),
            list.Keys(Kind::Actor, "private").size(), list.Keys(Kind::Contact, "host").size(),
            list.Keys(Kind::Scene, "private").size() + list.Keys(Kind::Scene, "public").size(),
            list.Keys(Kind::Scene, "home").size(),
            list.Keys(Kind::Interact, "host").size() + list.Keys(Kind::Interact, "allow").size());
  Apply(list);
  Keep(std::move(list));
}

void ResolveExceptions() {
  auto list = *Exceptions();
  auto *depot = RED4ext::ResourceDepot::Get();
  auto *tweaks = RED4ext::TweakDB::Get();
  struct Stale {
    Kind kind;
    std::string key, why;
  };
  std::vector<Stale> missing, stale;
  std::size_t paths = 0, records = 0;
  for (const auto &entry : list.Entries()) {
    if (const auto path = PathOf(entry); !path.empty()) {
      ++paths;
      if (!depot || !depot->ResourceExists(RED4ext::ResourcePath(path.c_str())))
        missing.push_back({entry.kind, entry.key, "no such resource in this game"});
    } else if (entry.kind == Kind::Interact && tweaks) {
      ++records;
      if (!tweaks->GetRecord(RED4ext::TweakDBID(std::string_view(entry.key))))
        stale.push_back({entry.kind, entry.key, "no such TweakDB record in this game"});
    }
  }
  // A depot that knows none of the paths answers something else (as it does
  // of looks, mods.cpp): its word is not used, every path stays applied.
  if (paths != 0 && missing.size() == paths)
    log::Warn("exceptions: the resource depot knows none of the {} paths of {}: they are not "
              "checked against this game",
              paths, g_file);
  else
    stale.insert(stale.end(), missing.begin(), missing.end());
  for (const auto &entry : stale) {
    list.Remove(entry.kind, entry.key);
    Degradations::Get().Fallback(
        "story exception stale",
        std::format("{} {}: {}", exceptions::NameOf(entry.kind), entry.key, entry.why));
  }
  log::Info("exceptions: {} paths and {} records asked of this game, {} stale{}", paths, records,
            stale.size(), stale.empty() ? "" : " (not applied)");
  if (stale.empty())
    return;
  Apply(list);
  Keep(std::move(list));
}

std::shared_ptr<const exceptions::List> Exceptions() {
  std::lock_guard _(g_lock);
  return g_list;
}
} // namespace tandem::plugin
