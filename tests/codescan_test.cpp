// Offsets read out of the game's code (tandem/codescan.hpp).

#include "tandem/codescan.hpp"

#include <doctest/doctest.h>

#include <array>
#include <cstdint>

using namespace tandem;

namespace {
// The start of 2.51's GetNPCRarity native and its apply, as read in the exe
// (research combat.md §13.223): mov eax,[rcx+588h]; cmp dword [rcx+58Ch],0;
// mov r14,rcx; cmp byte [rcx+590h],0.
constexpr std::array<std::uint8_t, 26> kCode{0x48, 0x83, 0xEC, 0x28, 0x90, 0x90, 0x90, 0x90, 0x8B,
                                             0x81, 0x88, 0x05, 0x00, 0x00, 0x83, 0xB9, 0x8C, 0x05,
                                             0x00, 0x00, 0x00, 0x4C, 0x8B, 0xF1, 0x80, 0xB9};
} // namespace

TEST_CASE("codescan: a field's offset is read out of the instruction that reads it") {
  CHECK(codescan::Derive(kCode, "8b81????????") == 0x588u);
  CHECK(codescan::Derive(kCode, "83 b9 ?? ?? ?? ?? 00") == 0x58Cu);
  const auto found = codescan::FindAll(kCode, "8b81????????");
  REQUIRE(found.size() == 1);
  CHECK(found[0].at == 8);
  // No unknown byte: found or not, its value 0.
  CHECK(codescan::Derive(kCode, "4c8bf1") == 0u);
  CHECK(codescan::FindAll(kCode, "4c8bf1")[0].at == 21);
  // A shorter run reads fewer bytes.
  CHECK(codescan::Derive(kCode, "8b81????0000") == 0x588u);
  CHECK(codescan::Derive(kCode, "4c8b??") == 0xF1u);
}

TEST_CASE("codescan: moved inside its function, the instruction is still found") {
  std::array<std::uint8_t, 40> moved{};
  for (std::size_t i = 0; i < kCode.size(); ++i)
    moved[i + 9] = kCode[i];
  moved[9 + 10] = 0x98; // and the field moved by 0x10
  CHECK(codescan::Derive(moved, "8b81????????") == 0x598u);
}

TEST_CASE("codescan: nowhere, cut short or read two ways is no value") {
  CHECK_FALSE(codescan::Derive(kCode, "498b8e????????"));
  // The instruction runs past the end of the stretch given.
  CHECK_FALSE(codescan::Derive(kCode, "80b9????????00"));
  // Two instructions of the shape with different displacements.
  constexpr std::array<std::uint8_t, 12> twice{0x8B, 0x81, 0x88, 0x05, 0x00, 0x00,
                                               0x8B, 0x81, 0x90, 0x05, 0x00, 0x00};
  CHECK_FALSE(codescan::Derive(twice, "8b81????????"));
  CHECK(codescan::FindAll(twice, "8b81????????").size() == 2);
  // The same displacement twice agrees.
  constexpr std::array<std::uint8_t, 12> same{0x8B, 0x81, 0x88, 0x05, 0x00, 0x00,
                                              0x8B, 0x81, 0x88, 0x05, 0x00, 0x00};
  CHECK(codescan::Derive(same, "8b81????????") == 0x588u);
}

TEST_CASE("codescan: a malformed pattern matches nothing") {
  CHECK(codescan::Valid("8b81????????"));
  CHECK(codescan::Valid("8B 81 ?? ?? ?? ??"));
  CHECK_FALSE(codescan::Valid(""));
  CHECK_FALSE(codescan::Valid("8b8"));          // an odd digit
  CHECK_FALSE(codescan::Valid("8g"));           // not hex
  CHECK_FALSE(codescan::Valid("??8b??"));       // two runs
  CHECK_FALSE(codescan::Valid("8b??????????")); // five unknown bytes
  CHECK(codescan::FindAll(kCode, "??8b??").empty());
}
