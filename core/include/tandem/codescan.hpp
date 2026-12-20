#pragma once

// Offsets read out of the game's own code (milestone 12, update resistance;
// docs/architecture/engine-access.md, "Derived offsets").
//
// An instruction the engine reads a field with holds the field's offset as
// its displacement: `mov eax, [rcx+588h]` is `8b 81 88 05 00 00`. A pattern
// of hex bytes with `??` for each byte not known is looked for in a stretch
// of a function's code, and its run of `??` read as the value: a patch that
// moves the field moves the displacement with it, and the instruction may
// move inside its function. The plugin derives such offsets at startup
// instead of comparing the bytes at one place (engine/rarity.cpp);
// tools/re/engine_check.py does the same search on an exe offline.

#include <cstddef>
#include <cstdint>
#include <optional>
#include <span>
#include <string_view>
#include <vector>

namespace tandem::codescan {
struct Match {
  std::size_t at{};      // where in the code
  std::uint32_t value{}; // the `??` bytes, little-endian; 0 without any
};

// Hex bytes, spaces ignored, `??` one unknown byte: at most one run of 1 to
// 4 of them. False for anything else (an odd digit, a second run, 5 `??`).
bool Valid(std::string_view pattern);

// Every place `pattern` matches in `code`, in order. Empty when the pattern
// is not Valid or found nowhere.
std::vector<Match> FindAll(std::span<const std::uint8_t> code, std::string_view pattern);

// The value every match of `pattern` in `code` agrees on: none when it is
// found nowhere, or two matches read different values (another instruction
// of the same shape: which one is meant cannot be told).
std::optional<std::uint32_t> Derive(std::span<const std::uint8_t> code, std::string_view pattern);
} // namespace tandem::codescan
