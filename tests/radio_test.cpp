// Which song a driver's radio track names on a passenger's game
// (tandem/radio.hpp; research vehicles.md §13.441).

#include "tandem/radio.hpp"

#include <doctest/doctest.h>

#include <vector>

using namespace tandem;

TEST_CASE("a driver's track key names the song a passenger's station is asked for") {
  // The car's radio answers a song's primaryLocKey (0xce73, 0xce77... in
  // pair-radio-point, 2026-12-22), the station takes its event's name.
  const std::uint64_t brainDamaged = 0x6a1f3c2e9d4b5a01, other = 0x1b2c3d4e5f607182;
  const std::uint64_t third = 0x0f1e2d3c4b5a6978;
  const std::vector<radio::Track> tracks{
      {brainDamaged, 0xce73}, {other, 0xce77}, {third, 0xce80}, {other, 0xce90}};

  auto song = radio::SongForKey(tracks, 0xce73);
  CHECK(song.named == radio::Named::Song);
  CHECK(song.event == brainDamaged);
  CHECK(song.songs == 1);
  // A song listed twice (two rows, one event) is still one song.
  const std::vector<radio::Track> twice{{other, 0xce77}, {other, 0xce77}};
  song = radio::SongForKey(twice, 0xce77);
  CHECK(song.named == radio::Named::Song);
  CHECK(song.event == other);
  // One event under two keys: each key names it.
  CHECK(radio::SongForKey(tracks, 0xce90).event == other);

  // No track: nothing to ask for.
  song = radio::SongForKey(tracks, 0);
  CHECK(song.named == radio::Named::NoTrack);
  CHECK(song.event == 0);
  // A key no song has here (another game's table, a mod's song): said, not guessed.
  song = radio::SongForKey(tracks, 0xbeef);
  CHECK(song.named == radio::Named::Unknown);
  CHECK(song.event == 0);
  // Two songs under one key: which one is not known, none asked for.
  const std::vector<radio::Track> shared{
      {brainDamaged, 0xce73}, {other, 0xce73}, {third, 0xce73}, {other, 0xce73}};
  song = radio::SongForKey(shared, 0xce73);
  CHECK(song.named == radio::Named::Shared);
  CHECK(song.event == 0);
  CHECK(song.songs == 3);
  // An empty row (no event) names nothing.
  const std::vector<radio::Track> empty{{0, 0xce73}};
  CHECK(radio::SongForKey(empty, 0xce73).named == radio::Named::Unknown);
  // No songs read yet: unknown.
  CHECK(radio::SongForKey({}, 0xce73).named == radio::Named::Unknown);
}
