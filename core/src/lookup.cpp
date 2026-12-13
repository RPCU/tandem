#include "tandem/lookup.hpp"

#include "enet_util.hpp"
#include "resolve.hpp"

#include <atomic>
#include <format>
#include <mutex>
#include <thread>

namespace tandem::net {
namespace {
std::atomic<std::size_t> g_running{0};

std::string Digits(const ENetAddress &address) {
  // ENetAddress::host is in network order: its bytes are the digits' order.
  const auto *bytes = reinterpret_cast<const std::uint8_t *>(&address.host);
  return std::format("{}.{}.{}.{}", bytes[0], bytes[1], bytes[2], bytes[3]);
}
} // namespace

struct Lookup::State {
  std::atomic<bool> done{false};
  std::mutex lock;
  std::optional<std::string> address; // lock
};

std::optional<std::string> Ipv4Digits(const std::string &name) {
  int part[4]{};
  int parts = 0, digits = 0;
  for (std::size_t i = 0; i <= name.size(); ++i) {
    if (i < name.size() && name[i] >= '0' && name[i] <= '9') {
      if (parts == 4)
        return std::nullopt;
      part[parts] = part[parts] * 10 + (name[i] - '0');
      if (++digits > 3 || part[parts] > 255)
        return std::nullopt;
      continue;
    }
    if (digits == 0 || (i < name.size() && name[i] != '.'))
      return std::nullopt;
    ++parts;
    digits = 0;
  }
  if (parts != 4)
    return std::nullopt;
  return std::format("{}.{}.{}.{}", part[0], part[1], part[2], part[3]);
}

Lookup::Lookup(std::string name) : m_name(std::move(name)), m_state(std::make_shared<State>()) {
  if (auto digits = Ipv4Digits(m_name)) {
    m_state->address = std::move(digits);
    m_state->done = true;
    return;
  }
  // The sockets library is up for as long as the lookup runs (Windows:
  // getaddrinfo needs it; a session's end must not take it away under it).
  if (!AcquireEnet()) {
    m_state->done = true;
    return;
  }
  ++g_running;
  // Detached: nobody waits for getaddrinfo. It keeps the state alive and
  // touches nothing else.
  std::thread([state = m_state, name = m_name] {
    ENetAddress address{};
    const bool found = ResolveIpv4(name, address);
    {
      std::lock_guard _(state->lock);
      if (found)
        state->address = Digits(address);
    }
    ReleaseEnet();
    state->done = true;
    --g_running;
  }).detach();
}

bool Lookup::Done() const { return m_state->done; }

std::optional<std::string> Lookup::Address() const {
  if (!m_state->done)
    return std::nullopt;
  std::lock_guard _(m_state->lock);
  return m_state->address;
}

std::size_t LookupsRunning() { return g_running; }

bool WaitForLookups(std::chrono::milliseconds limit) {
  const auto until = std::chrono::steady_clock::now() + limit;
  while (g_running != 0 && std::chrono::steady_clock::now() < until)
    std::this_thread::sleep_for(std::chrono::milliseconds{10});
  return g_running == 0;
}
} // namespace tandem::net
