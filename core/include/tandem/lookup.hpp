#pragma once

// A host name looked up off the caller's thread.
//
// getaddrinfo blocks for as long as the system's resolver takes (seconds
// with the name servers out of reach), and it cannot be called off. The net
// thread looked names up itself (the host's, the relay's): a player who
// left the session, or the game, meanwhile waited on the game thread for
// the net thread, frozen until the lookup gave up. A Lookup runs it on a
// thread of its own that nobody waits for: the caller asks Done() between
// its other duties and walks away when it is stopped.

#include <chrono>
#include <cstdint>
#include <memory>
#include <optional>
#include <string>

namespace tandem::net {
class Lookup {
public:
  // An IPv4 address in digits is its own answer, at once, with no thread.
  explicit Lookup(std::string name);

  const std::string &Name() const { return m_name; }
  bool Done() const;
  // Done: the name's IPv4 address in digits ("192.0.2.7"), or nothing when
  // the name is not known.
  std::optional<std::string> Address() const;

private:
  struct State;
  std::string m_name;
  std::shared_ptr<State> m_state;
};

// The lookups still running (their threads are in getaddrinfo), and a wait
// for them of `limit` at most: before the code they run in goes away (the
// plugin's unload), never while playing. True when none is left.
std::size_t LookupsRunning();
bool WaitForLookups(std::chrono::milliseconds limit);

// "192.0.2.7" for digits that are an IPv4 address, else nothing.
std::optional<std::string> Ipv4Digits(const std::string &name);
} // namespace tandem::net
