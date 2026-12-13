#pragma once

// The player's small files (the recent hosts, the host key, the campaigns'
// book): written whole or not at all.

#include <exception>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <optional>
#include <string>
#include <string_view>
#include <system_error>

namespace tandem::files {
// The whole of `path`: empty when there is no such file, nothing when it is
// there and could not be read (held by another program, no right to it).
// What is then written back must not be built from nothing: the caller
// leaves the file alone.
inline std::optional<std::string> ReadWhole(const std::filesystem::path &path) {
  std::ifstream in(path, std::ios::binary);
  if (!in) {
    std::error_code error;
    if (std::filesystem::exists(path, error) || error)
      return std::nullopt;
    return std::string();
  }
  // (Reading the buffer itself: a read that fails throws, where a stream
  // would set a bit only on whatever it copied into.)
  try {
    return std::string((std::istreambuf_iterator<char>(in)), std::istreambuf_iterator<char>());
  } catch (const std::exception &) {
    return std::nullopt;
  }
}

// `text` as the whole of `path`: written beside it, then put in its place.
// A game that dies in the middle (a crash, the power) leaves the file as it
// was, never empty or half-written; false when it could not be written
// (the file is then as it was too).
inline bool WriteWhole(const std::filesystem::path &path, std::string_view text) {
  auto aside = path;
  aside += ".new";
  std::error_code error;
  {
    std::ofstream out(aside, std::ios::binary | std::ios::trunc);
    out.write(text.data(), static_cast<std::streamsize>(text.size()));
    out.flush();
    if (!out) {
      out.close();
      std::filesystem::remove(aside, error);
      return false;
    }
  }
  std::filesystem::rename(aside, path, error);
  if (error) {
    std::error_code ignored;
    std::filesystem::remove(aside, ignored);
    return false;
  }
  return true;
}
} // namespace tandem::files
