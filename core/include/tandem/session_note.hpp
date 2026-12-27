#pragma once

// A host's session on its relay, noted beside its host key while it lasts: a
// game that crashed finds the note as it starts again and tells the relay
// which session its new one goes on from (RelayOptions::was), so that an
// invite-only host's guests, who wait or ask for it by its ID with that
// session's secret, are let in. A session that ends takes its note away.

#include <chrono>
#include <cstdint>
#include <filesystem>
#include <optional>

#include "tandem/files.hpp"
#include "tandem/relay.hpp"

namespace tandem::net {
class SessionNote {
public:
  // Written again this often, and good for this long after the last time:
  // a game started again, not the evening after.
  static constexpr std::uint64_t kEveryUs = 30'000'000;
  static constexpr std::chrono::minutes kGoodFor{10};

  SessionNote() = default;
  // An empty path: nothing is noted.
  explicit SessionNote(std::filesystem::path path) : m_path(std::move(path)) {}

  // The session of a game that ended without a word, if it is recent.
  std::optional<RelaySecret>
  Left(std::filesystem::file_time_type now = std::filesystem::file_time_type::clock::now()) const {
    std::error_code error;
    const auto at = std::filesystem::last_write_time(m_path, error);
    if (m_path.empty() || error || now - at > kGoodFor || at - now > kGoodFor)
      return std::nullopt;
    auto text = files::ReadWhole(m_path).value_or("");
    if (const auto end = text.find_first_of("\r\n"); end != text.npos)
      text.resize(end);
    return ParseHostId(text); // (as many bytes as an ID, written alike)
  }
  // The session we host (our ID is bound to it). False: it could not be
  // written (told once per session or change of it).
  bool Keep(const RelaySecret &secret, std::uint64_t nowUs) {
    if (m_path.empty() || (m_secret == secret && nowUs - m_atUs < kEveryUs))
      return true;
    const bool told = m_secret == secret && m_failed;
    m_secret = secret;
    m_atUs = nowUs;
    m_failed = !files::WriteWhole(m_path, HostIdText(secret) + "\n");
    return !m_failed || told;
  }
  void Over() {
    std::error_code ignored;
    if (!m_path.empty())
      std::filesystem::remove(m_path, ignored);
    m_secret.reset();
  }

private:
  std::filesystem::path m_path;
  std::optional<RelaySecret> m_secret;
  std::uint64_t m_atUs{};
  bool m_failed{};
};
} // namespace tandem::net
