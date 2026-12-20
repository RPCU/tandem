// The co-op menu's Public sessions (tandem/lobby.hpp; docs/architecture/
// coop-menu.md, "Public sessions"): `TandemLobby` static functions, declared
// on the script side in scripts/tandem/LobbyNatives.reds: keep the two in
// sync (tools/check-natives.py reads every pair). Refresh walks the relays'
// lobby list on a thread of its own (net::ListSessions blocks: never the
// game thread's wait); the rest read the last walk's rows, judged and
// ordered by core (lobby::Arrange, lobby::FitOf), under our own lock only
// (no engine call under it): any thread may call them.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "log.hpp"
#include "runtime.hpp"

#include "tandem/compat.hpp"
#include "tandem/lobby.hpp"
#include "tandem/protocol.hpp"
#include "tandem/relay.hpp"

#include <RedLib.hpp>

#include <atomic>
#include <chrono>
#include <cstdint>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

namespace tandem::plugin {
namespace {
// The rows shown at most, and a walk's time in all.
constexpr std::size_t kMostRows = 40;
constexpr std::uint32_t kWalkMs = 5'000;

lobby::Ours Ours() {
  return {.protocol = proto::kProtocolVersion,
          .game = lobby::GameOf(compat::kGamePatch),
          .release = lobby::ReleaseOf(compat::Release())};
}

// The last walk of the lobby list, and its thread.
struct LobbyList {
  mutable std::mutex lock;
  std::vector<net::ListedSession> rows; // lock
  std::string problem;                  // lock: why the last walk stopped short
  std::int32_t generation{};            // lock: walks finished
  bool everDone{};                      // lock
  std::chrono::steady_clock::time_point startedAt;
  std::atomic<bool> busy{false};
  std::jthread thread;

  static LobbyList &Get() {
    static LobbyList list;
    return list;
  }

  bool Refresh() {
    const auto &config = Runtime::Get().config;
    if (config.relay.empty())
      return false;
    {
      std::lock_guard _(lock);
      const auto since = std::chrono::duration_cast<std::chrono::milliseconds>(
                             std::chrono::steady_clock::now() - startedAt)
                             .count();
      if (!lobby::RefreshNow(busy.load(), everDone, static_cast<std::uint64_t>(since)))
        return false;
      startedAt = std::chrono::steady_clock::now();
    }
    busy = true;
    if (thread.joinable())
      thread.join();
    // The relays as they are now, copied here (the game thread): the
    // settings may change them while the thread asks. Our own session's
    // code: not a row of ours.
    std::vector<std::string> relays{config.relay + ":" + std::to_string(config.relayPort)};
    relays.insert(relays.end(), config.relayMore.begin(), config.relayMore.end());
    const auto own = net::NormalizeJoinCode(Runtime::Get().RelayCode()).value_or("");
    thread = std::jthread([this, relays = std::move(relays), own] {
      std::string why;
      const auto listed = net::ListSessions(relays, kWalkMs, &why);
      auto arranged = lobby::Arrange(listed, Ours(), own, kMostRows);
      std::size_t joinable = 0;
      for (const auto &row : arranged)
        joinable += lobby::FitOf(row, Ours()) == lobby::Fit::Joinable;
      log::Info("lobby: {} public session(s) listed, {} joinable from here{}", arranged.size(),
                joinable, why.empty() ? "" : " (" + why + ")");
      {
        std::lock_guard _(lock);
        rows = std::move(arranged);
        problem = why;
        everDone = true;
        ++generation;
      }
      busy = false;
    });
    return true;
  }

  template <typename F> auto Read(std::int32_t index, F field) const -> decltype(field(rows[0])) {
    std::lock_guard _(lock);
    if (index < 0 || static_cast<std::size_t>(index) >= rows.size())
      return {};
    return field(rows[static_cast<std::size_t>(index)]);
  }
};
} // namespace

struct TandemLobby : Red::IScriptable {
  // A relay is set (tandem.ini's relay): the list has somewhere to come from.
  static bool HasRelay() { return !Runtime::Get().config.relay.empty(); }
  // Walks the list again (false: no relay, a walk under way, or the last
  // one began under lobby::kRefreshEveryMs ago).
  static bool Refresh() { return LobbyList::Get().Refresh(); }
  static bool Busy() { return LobbyList::Get().busy.load(); }
  // Walks finished: the page is built again when it changes.
  static std::int32_t Generation() {
    auto &list = LobbyList::Get();
    std::lock_guard _(list.lock);
    return list.generation;
  }
  // The last walk stopped short (no answer, refused): logged in words.
  static bool Failed() {
    auto &list = LobbyList::Get();
    std::lock_guard _(list.lock);
    return !list.problem.empty();
  }
  static std::int32_t Count() {
    auto &list = LobbyList::Get();
    std::lock_guard _(list.lock);
    return static_cast<std::int32_t>(list.rows.size());
  }
  // Row `index`: its join code ("K7Q-2M9"), host's name, players and most,
  // region, whether it can be joined from here (lobby::Fit: 0 joinable, 1
  // full, 2 another tandem version, 3 another game patch, 4 no Phantom
  // Liberty) and theirs for 2 and 3 ("0.3.1", "2.50"; "" otherwise).
  static Red::CString Code(std::int32_t index) {
    return Red::CString(LobbyList::Get()
                            .Read(index, [](const auto &r) { return net::DisplayJoinCode(r.code); })
                            .c_str());
  }
  static Red::CString Name(std::int32_t index) {
    return Red::CString(
        LobbyList::Get().Read(index, [](const auto &r) { return r.listing.name; }).c_str());
  }
  static std::int32_t Players(std::int32_t index) {
    return LobbyList::Get().Read(
        index, [](const auto &r) { return static_cast<std::int32_t>(r.listing.players); });
  }
  static std::int32_t Most(std::int32_t index) {
    return LobbyList::Get().Read(
        index, [](const auto &r) { return static_cast<std::int32_t>(r.listing.max); });
  }
  static Red::CString Region(std::int32_t index) {
    return Red::CString(
        LobbyList::Get().Read(index, [](const auto &r) { return r.region; }).c_str());
  }
  static std::int32_t Fit(std::int32_t index) {
    return LobbyList::Get().Read(
        index, [](const auto &r) { return static_cast<std::int32_t>(lobby::FitOf(r, Ours())); });
  }
  static Red::CString Theirs(std::int32_t index) {
    return Red::CString(LobbyList::Get()
                            .Read(index,
                                  [](const auto &r) {
                                    switch (lobby::FitOf(r, Ours())) {
                                    case lobby::Fit::OtherVersion:
                                      return lobby::ReleaseText(r.listing.release);
                                    case lobby::Fit::OtherGame:
                                      return lobby::GameText(r.listing.game);
                                    default:
                                      return std::string();
                                    }
                                  })
                            .c_str());
  }
  // Our own session in the list (tandem.ini's lobby = public, hosting on a
  // relay): 0 not listed, 1 waiting for the relay, 2 listed, 3 refused.
  static std::int32_t Listed() { return Runtime::Get().RelayDetails().listed; }

  RTTI_IMPL_TYPEINFO(TandemLobby);
  RTTI_IMPL_ALLOCATOR();
};
} // namespace tandem::plugin

RTTI_DEFINE_CLASS(tandem::plugin::TandemLobby, "TandemLobby", {
  RTTI_METHOD(HasRelay);
  RTTI_METHOD(Refresh);
  RTTI_METHOD(Busy);
  RTTI_METHOD(Generation);
  RTTI_METHOD(Failed);
  RTTI_METHOD(Count);
  RTTI_METHOD(Code);
  RTTI_METHOD(Name);
  RTTI_METHOD(Players);
  RTTI_METHOD(Most);
  RTTI_METHOD(Region);
  RTTI_METHOD(Fit);
  RTTI_METHOD(Theirs);
  RTTI_METHOD(Listed);
});
