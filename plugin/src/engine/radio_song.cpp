// The point of the song a car's radio plays (radio_song.hpp; research
// vehicles.md §13.409, measured on 2.51 offline with tools/re, read-only).
//
// The game's sound engine is Wwise 2023.1.19, linked into the exe, which
// exports its API by name (AK::SoundEngine::PostEvent, SeekOnEvent,
// GetSourcePlayPosition, AK::MusicEngine::GetPlayingSegmentInfo); each is
// also an address-library hash. The game plays every sound of its own
// through one object per sound (its event's CName at +0x08), posted with
// that object as the callback's cookie and its own callback (2813533395),
// with flags from the object's flags byte: a radio station's songs ask for
// no point (§13.418), so Wwise keeps none. PostEvent is hooked: a post of
// one of the radio's songs (the event CNames of the audio metadata
// `radio_tracks_metadata`, read once loaded) asks Wwise for its point
// (AK_EnableGetSourcePlayPosition, AK_EnableGetMusicPlayPosition: no
// callback, the game's own flags for its sounds of flags bit 4), and the
// hook keeps, for the sounds whose point can be read, the event's CName,
// its Wwise ids and its game object; the song's point is then read and set
// through Wwise's own calls. A car's radio names the song its station
// plays (2041320625, on the radio component at vehicle +0x608, as
// GetRadioReceiverTrackName reads it). The code of each function is
// compared with what was measured: any difference leaves the hook out and
// the feature off.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "radio_song.hpp"

#include "tandem/radio.hpp"

#include <RED4ext/RTTISystem.hpp>
#include <RED4ext/Scripting/IScriptable.hpp>

#include <array>
#include <atomic>
#include <cstdint>
#include <cstring>
#include <format>
#include <string>
#include <vector>

namespace tandem::plugin::engine {
namespace {
constexpr auto kFeature = feature::kRadioSongPosition;

// Address-library hashes (2.51).
constexpr std::uint32_t kPost = 2586650354;        // AK::SoundEngine::PostEvent (by id)
constexpr std::uint32_t kSeek = 63640013;          // AK::SoundEngine::SeekOnEvent (by id, ms)
constexpr std::uint32_t kPosition = 4166718949;    // AK::SoundEngine::GetSourcePlayPosition
constexpr std::uint32_t kSegment = 1691622205;     // AK::MusicEngine::GetPlayingSegmentInfo
constexpr std::uint32_t kCallback = 2813533395;    // the game's callback for its sounds
constexpr std::uint32_t kPlay = 2111179011;        // a sound of the game's played
constexpr std::uint32_t kPostSound = 1497764821;   // its post
constexpr std::uint32_t kTrack = 2041320625;       // a radio component's song
constexpr std::uint32_t kTrackName = 1817125969;   // GetRadioReceiverTrackName (native)
constexpr std::uint32_t kStation = 4221769413;     // a station by name, in the audio system's list
constexpr std::uint32_t kStationStop = 2762084546; // a station's song stopped (its sounds)
constexpr std::uint32_t kMetadata = 800336043;     // the audio metadata by class and name

constexpr std::uint32_t kVehicleSize = 0xBC0; // vehicleBaseObject
constexpr std::uint32_t kRadio = 0x608;       // its radio component
constexpr std::uint32_t kSoundName = 0x08;    // a sound's event CName
// A station (research vehicles.md §13.418): the audio system's list of
// them at [[global]+0xC8]+0xE0 (its data +0x00, count +0x0C; the global
// read by kTrack at +0x1D); a station's own sounds at +0x58 (count +0x64),
// each entry pointing to a sound: its event CName +0x08, its Wwise playing
// id +0x44 (0 until posted), its flags byte +0x58 (bit 0 or 3: a point
// Wwise can read, §13.409), its state +0x59; its game object
// [+0x30]+0x10.
constexpr std::uint32_t kStations = 0xC8, kStationList = 0xE0;
constexpr std::uint32_t kStationSounds = 0x58, kStationSoundCount = 0x64;
constexpr std::uint32_t kSoundPlaying = 0x44, kSoundFlags = 0x58, kSoundState = 0x59;
constexpr std::uint32_t kSoundOwner = 0x30, kOwnerObject = 0x10;
// The radio's songs (research vehicles.md §13.426): the audio metadata
// `radio_tracks_metadata` (an audioRadioTracksMetadata), its radioTracks
// at +0x38 (count +0x44), each an audioRadioTrack of 0x20 bytes, its
// trackEventName first: as GetRadioReceiverTrackName reads them.
constexpr std::uint64_t kTracksName = 0xD189E88520F24F7Full;
static_assert(RED4ext::CName("radio_tracks_metadata").hash == kTracksName,
              "the name the exe hashes (0x140028DC0)");
constexpr std::uint32_t kTracks = 0x38, kTrackCount = 0x44, kTrackSize = 0x20;
// Its primaryLocKey, what GetRadioReceiverTrackName answers (0x142637280:
// the station's song matched against trackEventName, then +0x10 read):
// a driver's track, as sent (research vehicles.md §13.441).
constexpr std::uint32_t kTrackKey = 0x10;
constexpr std::uint32_t kMetadataCall = 0x32; // in GetRadioReceiverTrackName

// AkCallbackType (Wwise 2023.1): the sound's point kept for
// GetSourcePlayPosition, the music segment's for GetPlayingSegmentInfo.
// No callback bit: the game's callback is called for nothing more.
constexpr std::uint32_t kReadable = 0x100000 | 0x200000;
constexpr int kSuccess = 1; // AK_Success

struct Code {
  std::uint32_t hash;
  std::uint32_t offset;
  const char *bytes; // hex
  const char *what;
};

// Measured on 2.51.
constexpr Code kCode[] = {
    // Wwise's own calls: their start (PostEvent's is hooked).
    {kPost, 0x00, "488bc44889580848896810488970184c89702041574883ec70", "Wwise's PostEvent"},
    {kSeek, 0x00, "40554154415541574883ec28", "Wwise's SeekOnEvent"},
    {kPosition, 0x00, "40534883ec50", "Wwise's GetSourcePlayPosition"},
    {kSegment, 0x00, "450fb6c84c8bc28bd1488d0d", "Wwise's GetPlayingSegmentInfo"},
    {kCallback, 0x00, "48895c24084889742410574883ec20", "the game's sound callback"},
    // A sound of the game's: posted with itself as the cookie, its event's
    // CName at +0x08, on both of its paths.
    {kPlay, 0x262, "48897c2420", "a sound's play"},
    {kPlay, 0x2A4, "488b57084c8bc7e8", "a sound's play"},
    {kPostSound, 0x29, "4d8be8", "a sound's post"},
    {kPostSound, 0x392, "4c896c2420", "a sound's post"},
    // The radio's song: the station by the audio system's list, its song.
    {kTrack, 0x00, "48895c2408574883ec20488bfa4c8bd9", "the radio's song"},
    {kTrack, 0x24, "488b90c8000000", "the radio's song"},
    {kTrack, 0x34, "488b8ae0000000", "the radio's song"},
    // GetRadioReceiverTrackName: the radio component at +0x608, then its song.
    {kTrackName, 0x10, "488b8908060000488d542430e8", "the radio's track name"},
    // The audio system's global, as the radio's song reads it.
    {kTrack, 0x1D, "488b05", "the radio's song"},
    // The station list: its data at +0x00, its count at +0x0C.
    {kStation, 0x57, "498b1e418b460c488d34c3", "a station by name"},
    // A station's sounds (+0x58, count +0x64), each entry's sound: its
    // event CName (+0x08), its playing id (+0x44).
    {kStationStop, 0x0F, "488b5958488bf28b4164", "a station's song stopped"},
    {kStationStop, 0x40, "488b03488b284885ed742b48397508", "a station's song stopped"},
    {kStationStop, 0x5B, "8b4d44", "a station's song stopped"},
    // The radio's songs: GetRadioReceiverTrackName asks the audio metadata
    // by class and name (the name `radio_tracks_metadata` in rdx), then
    // reads its tracks (+0x38, count +0x44, 0x20 bytes each, the event's
    // CName first); the metadata's lookup, the name its second argument.
    {kTrackName, 0x2B, "488b15", "the radio's track name"},
    {kTrackName, 0x32, "e8", "the radio's track name"},
    {kTrackName, 0x37, "4885c0742c488b48388b404448c1e005", "the radio's track name"},
    {kTrackName, 0x50, "483b19", "the radio's track name"},
    {kMetadata, 0x00, "40534883ec40488b1d", "the audio metadata lookup"},
    {kMetadata, 0x12, "488b05", "the audio metadata lookup"},
    {kMetadata, 0x1D, "4889542428", "the audio metadata lookup"},
};

using PostFn = std::uint32_t (*)(std::uint32_t event, std::uint64_t object, std::uint32_t flags,
                                 void *callback, void *cookie, std::uint32_t externals,
                                 void *external, std::uint32_t playing);
using SeekFn = int (*)(std::uint32_t event, std::uint64_t object, std::int32_t ms, bool marker,
                       std::uint32_t playing);
using PositionFn = int (*)(std::uint32_t playing, std::int32_t *ms, bool extrapolate);
using SegmentFn = int (*)(std::uint32_t playing, void *info, bool extrapolate);
using TrackFn = std::uint64_t *(*)(void *radio, std::uint64_t *song);
using MetadataFn = const void *(*)(void *unused, std::uint64_t name);

// The audio system's global (a pointer), read by kTrack (0: unknown).
std::uintptr_t g_audio = 0;
PostFn g_original = nullptr;
void *g_target = nullptr;
void *g_callback = nullptr;
SeekFn g_seek = nullptr;
PositionFn g_position = nullptr;
SegmentFn g_segment = nullptr;
TrackFn g_track = nullptr;
MetadataFn g_metadata = nullptr;
std::atomic<bool> g_on{false};

// The radio's songs, by their event's CName: an open-addressed table
// written on the game thread before g_songsReady, only read after it (on
// whatever thread posts).
constexpr std::size_t kSongSlots = 4096;
std::array<std::atomic<std::uint64_t>, kSongSlots> g_songs;
std::atomic<bool> g_songsReady{false};
std::uint32_t g_songCount = 0;
// Each song's event and key (radio::Track), written with the table, read
// on the game thread after g_songsReady.
std::vector<radio::Track> g_tracks;

std::size_t SongSlot(std::uint64_t name) {
  return static_cast<std::size_t>(name ^ (name >> 29)) & (kSongSlots - 1);
}

bool IsRadioSong(std::uint64_t name) {
  if (name == 0 || !g_songsReady.load(std::memory_order_acquire))
    return false;
  for (std::size_t i = 0, at = SongSlot(name); i < kSongSlots; ++i, at = (at + 1) % kSongSlots) {
    const auto seen = g_songs[at].load(std::memory_order_relaxed);
    if (seen == name)
      return true;
    if (seen == 0)
      return false;
  }
  return false;
}

// The latest readable sounds posted: fixed slots, written on whatever
// thread posts (a sequence number odd while a slot is written).
struct Sound {
  std::atomic<std::uint32_t> sequence{0};
  std::atomic<std::uint64_t> name{0}, object{0};
  std::atomic<std::uint32_t> event{0}, playing{0};
};
constexpr std::size_t kSounds = 32;
std::array<Sound, kSounds> g_sounds;
std::atomic<std::uint32_t> g_next{0};

// Every post, whatever its flags, callback or cookie, by its Wwise event id
// (direct-mapped: a later post of another id in its bucket takes it). A
// song posted by another path than the game's sound objects, or a point
// not readable, is found and said (RadioSongWhy): no song point was ever
// read in game (pair-radio-point, 2026-12-21).
struct Post {
  std::atomic<std::uint32_t> sequence{0};
  std::atomic<std::uint64_t> object{0};
  std::atomic<std::uint32_t> event{0}, playing{0}, flags{0};
};
constexpr std::size_t kPosts = 1024;
std::array<Post, kPosts> g_posts;
std::atomic<std::uint64_t> g_postCount{0}, g_readableCount{0};

std::atomic<std::uint64_t> g_askedCount{0};

// On the thread that posts: one of the radio's songs, posted by the game's
// sound objects, asks Wwise for its point; Wwise's post, then the sound
// kept. No lock, no allocation, no log.
// alone: acts, unheard: a radio's song is posted with the flag that lets its point be
// read, whatever the session, since a partner may join while it plays.
std::uint32_t PostDetour(std::uint32_t event, std::uint64_t object, std::uint32_t flags,
                         void *callback, void *cookie, std::uint32_t externals, void *external,
                         std::uint32_t playing) {
  if (callback == g_callback && cookie && (flags & kReadable) != kReadable &&
      IsRadioSong(*reinterpret_cast<const std::uint64_t *>(
          static_cast<const std::uint8_t *>(cookie) + kSoundName))) {
    flags |= kReadable;
    g_askedCount.fetch_add(1, std::memory_order_relaxed);
  }
  const auto id = g_original(event, object, flags, callback, cookie, externals, external, playing);
  if (id == 0)
    return id;
  g_postCount.fetch_add(1, std::memory_order_relaxed);
  auto &post = g_posts[event % kPosts];
  post.sequence.fetch_add(1, std::memory_order_acq_rel);
  post.object.store(object, std::memory_order_relaxed);
  post.event.store(event, std::memory_order_relaxed);
  post.playing.store(id, std::memory_order_relaxed);
  post.flags.store(flags, std::memory_order_relaxed);
  post.sequence.fetch_add(1, std::memory_order_acq_rel);
  if ((flags & kReadable) == 0 || callback != g_callback || !cookie)
    return id;
  g_readableCount.fetch_add(1, std::memory_order_relaxed);
  const auto name = *reinterpret_cast<const std::uint64_t *>(
      static_cast<const std::uint8_t *>(cookie) + kSoundName);
  auto &slot = g_sounds[g_next.fetch_add(1, std::memory_order_relaxed) % kSounds];
  slot.sequence.fetch_add(1, std::memory_order_acq_rel);
  slot.name.store(name, std::memory_order_relaxed);
  slot.object.store(object, std::memory_order_relaxed);
  slot.event.store(event, std::memory_order_relaxed);
  slot.playing.store(id, std::memory_order_relaxed);
  slot.sequence.fetch_add(1, std::memory_order_acq_rel);
  return id;
}

struct Playing {
  std::uint64_t object;
  std::uint32_t event, playing;
};

// Wwise's id of an event by its name: FNV-1, 32 bits, of the lowercase
// name (AK::SoundEngine::GetIDFromString; 0x811C9DC5 for none, as the game's
// audio event table has it, research vehicles.md §13.409). Game thread.
std::uint32_t EventIdOf(std::uint64_t name) {
  const char *text = RED4ext::CName(name).ToString();
  if (!text || !*text)
    return 0;
  std::uint32_t hash = 0x811C9DC5u;
  for (const char *p = text; *p; ++p) {
    const auto c = static_cast<unsigned char>(*p);
    hash *= 16777619u;
    hash ^= static_cast<std::uint32_t>(c >= 'A' && c <= 'Z' ? c + 32 : c);
  }
  return hash;
}

// The latest post of that event id, whatever its path (false: none kept).
bool LatestPost(std::uint32_t event, Playing &out, std::uint32_t &flags) {
  if (event == 0)
    return false;
  const auto &post = g_posts[event % kPosts];
  const auto before = post.sequence.load(std::memory_order_acquire);
  if (before & 1)
    return false;
  const Playing seen{.object = post.object.load(std::memory_order_relaxed),
                     .event = post.event.load(std::memory_order_relaxed),
                     .playing = post.playing.load(std::memory_order_relaxed)};
  flags = post.flags.load(std::memory_order_relaxed);
  if (post.sequence.load(std::memory_order_acquire) != before || seen.event != event ||
      seen.playing == 0)
    return false;
  out = seen;
  return true;
}

int Nibble(char c) {
  if (c >= '0' && c <= '9')
    return c - '0';
  if (c >= 'a' && c <= 'f')
    return c - 'a' + 10;
  return -1;
}

std::uintptr_t At(std::uint32_t hash, const char *what) {
  return FindAddress(kFeature, what, hash);
}

bool CodeMatches(const Code &code) {
  const auto base = At(code.hash, code.what);
  if (!base)
    return false;
  const auto *at = reinterpret_cast<const std::uint8_t *>(base + code.offset);
  std::size_t i = 0;
  for (const char *p = code.bytes; *p; p += 2, ++i) {
    const int high = Nibble(p[0]), low = p[1] ? Nibble(p[1]) : -1;
    if (high < 0 || low < 0 || at[i] != static_cast<std::uint8_t>(high << 4 | low)) {
      FeatureOff(kFeature,
                 std::format("{} differs from 2.51 at +0x{:X}", code.what, code.offset + i));
      return false;
    }
  }
  return true;
}

bool IsVehicle(void *object) {
  auto *type = RED4ext::CRTTISystem::Get()->GetClass("vehicleBaseObject");
  auto *scriptable = static_cast<RED4ext::IScriptable *>(object);
  return scriptable && type && scriptable->GetType()->IsA(type);
}

// The CName of the song the vehicle's radio plays, 0 for none.
std::uint64_t SongOf(void *vehicle) {
  if (!g_on.load() || !IsVehicle(vehicle))
    return 0;
  auto *radio = *reinterpret_cast<void **>(static_cast<std::uint8_t *>(vehicle) + kRadio);
  std::uint64_t song = 0;
  if (radio)
    g_track(radio, &song);
  return song;
}

// The point of a playing sound, -1 when Wwise has none (it ended, or its
// point cannot be read).
std::int32_t PointOf(std::uint32_t playing) {
  std::int32_t ms = 0;
  if (g_position(playing, &ms, true) == kSuccess)
    return ms;
  // A music segment: AkSegmentInfo, its iCurrentPosition first.
  alignas(8) std::array<std::uint8_t, 64> info{};
  if (g_segment(playing, info.data(), true) == kSuccess)
    return *reinterpret_cast<const std::int32_t *>(info.data());
  return -1;
}

// A station's sound of a song, as the station holds it (research
// vehicles.md §13.418): found, its Wwise playing id (0: not posted yet),
// its flags byte and state, its game object.
struct StationSound {
  bool found = false;
  std::uint32_t playing = 0;
  std::uint8_t flags = 0, state = 0;
  std::uint64_t object = 0;
};

template <typename T> T Read(const void *at, std::uint32_t offset) {
  return *reinterpret_cast<const T *>(static_cast<const std::uint8_t *>(at) + offset);
}

// The sound of that song among every station's own (game thread: the
// radio's natives read the same list from scripts). A count past 64 is
// read as a list not read right: none.
StationSound StationSoundOf(std::uint64_t song) {
  StationSound out{};
  if (song == 0 || g_audio == 0)
    return out;
  const auto *audio = *reinterpret_cast<void *const *>(g_audio);
  const auto *stations = audio ? Read<const void *>(audio, kStations) : nullptr;
  const auto *list = stations ? Read<const void *>(stations, kStationList) : nullptr;
  if (!list)
    return out;
  const auto *data = Read<void *const *>(list, 0x00);
  const auto count = Read<std::uint32_t>(list, 0x0C);
  if (!data || count > 64)
    return out;
  for (std::uint32_t i = 0; i < count; ++i) {
    const void *station = data[i];
    if (!station)
      continue;
    const auto *entries = Read<void *const *>(station, kStationSounds);
    const auto sounds = Read<std::uint32_t>(station, kStationSoundCount);
    if (!entries || sounds > 64)
      continue;
    for (std::uint32_t j = 0; j < sounds; ++j) {
      const auto *entry = entries[j];
      const void *sound = entry ? *reinterpret_cast<void *const *>(entry) : nullptr;
      if (!sound || Read<std::uint64_t>(sound, kSoundName) != song)
        continue;
      out.found = true;
      out.playing = Read<std::uint32_t>(sound, kSoundPlaying);
      out.flags = Read<std::uint8_t>(sound, kSoundFlags);
      out.state = Read<std::uint8_t>(sound, kSoundState);
      const auto *owner = Read<const void *>(sound, kSoundOwner);
      out.object = owner ? Read<std::uint64_t>(owner, kOwnerObject) : 0;
      if (out.playing != 0)
        return out; // the posted one, before any queued after it
    }
  }
  return out;
}

// The newest kept sound of this event CName that Wwise still plays, with
// its point (`ms`).
bool FindSound(std::uint64_t name, Playing &out, std::int32_t &ms) {
  if (name == 0)
    return false;
  const auto next = g_next.load(std::memory_order_acquire);
  for (std::size_t back = 1; back <= kSounds; ++back) {
    const auto &slot = g_sounds[(next - back) % kSounds];
    const auto before = slot.sequence.load(std::memory_order_acquire);
    if (before & 1)
      continue;
    const Playing seen{.object = slot.object.load(std::memory_order_relaxed),
                       .event = slot.event.load(std::memory_order_relaxed),
                       .playing = slot.playing.load(std::memory_order_relaxed)};
    const auto slotName = slot.name.load(std::memory_order_relaxed);
    if (slot.sequence.load(std::memory_order_acquire) != before || slotName != name ||
        seen.playing == 0)
      continue;
    ms = PointOf(seen.playing);
    if (ms < 0)
      continue;
    out = seen;
    return true;
  }
  // Not among the game's own readable sounds: its event's latest post, by
  // whatever path, if Wwise reads its point.
  Playing post{};
  std::uint32_t flags = 0;
  if (LatestPost(EventIdOf(name), post, flags)) {
    ms = PointOf(post.playing);
    if (ms >= 0) {
      out = post;
      return true;
    }
  }
  // Its station's own sound of it (the radio's songs are the station's
  // sounds, its stop reads them so: §13.418), if Wwise reads its point.
  const auto sound = StationSoundOf(name);
  if (!sound.found || sound.playing == 0)
    return false;
  ms = PointOf(sound.playing);
  if (ms < 0)
    return false;
  out = {.object = sound.object, .event = EventIdOf(name), .playing = sound.playing};
  return true;
}

// Where the call (E8 rel32) at `at` lands.
std::uintptr_t CallTarget(std::uintptr_t at) {
  std::int32_t rel = 0;
  std::memcpy(&rel, reinterpret_cast<const void *>(at + 1), sizeof rel);
  return at + 5 + static_cast<std::uintptr_t>(static_cast<std::intptr_t>(rel));
}

// The radio's songs from the audio metadata, once it is loaded (game
// thread; the radio's natives read it from scripts). False while it is
// not.
bool BuildSongs() {
  if (g_songsReady.load() || !g_metadata)
    return g_songsReady.load();
  const auto *metadata = g_metadata(nullptr, kTracksName);
  if (!metadata)
    return false;
  const auto *tracks = Read<const std::uint8_t *>(metadata, kTracks);
  const auto count = Read<std::uint32_t>(metadata, kTrackCount);
  if (!tracks && count != 0)
    return false;
  std::uint32_t added = 0, left = 0;
  g_tracks.clear();
  g_tracks.reserve(count);
  for (std::uint32_t i = 0; i < count; ++i) {
    const auto name = Read<std::uint64_t>(tracks + std::size_t{i} * kTrackSize, 0x00);
    if (name == 0)
      continue;
    g_tracks.push_back(
        {name, Read<std::uint64_t>(tracks + std::size_t{i} * kTrackSize, kTrackKey)});
    // At most half full: every probe ends at an empty slot.
    if (g_songCount + added >= kSongSlots / 2) {
      ++left;
      continue;
    }
    auto at = SongSlot(name);
    while (g_songs[at].load(std::memory_order_relaxed) != 0 &&
           g_songs[at].load(std::memory_order_relaxed) != name)
      at = (at + 1) % kSongSlots;
    if (g_songs[at].load(std::memory_order_relaxed) == 0) {
      g_songs[at].store(name, std::memory_order_relaxed);
      ++added;
    }
  }
  g_songCount += added;
  g_songsReady.store(true, std::memory_order_release);
  log::Info("engine: radio song position: {} radio songs ask the sound engine for their point "
            "when posted{}",
            g_songCount,
            left ? std::format(" ({} more left as the game posts them: the table is full)", left)
                 : std::string());
  return true;
}
} // namespace

std::string InstallRadioSong(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  bool ok = true;
  for (const auto &code : kCode)
    ok = CodeMatches(code) && ok; // every mismatch named
  if (!ok)
    return "off (code differs from 2.51)";
  g_callback = reinterpret_cast<void *>(At(kCallback, "the game's sound callback"));
  g_seek = reinterpret_cast<SeekFn>(At(kSeek, "Wwise's SeekOnEvent"));
  g_position = reinterpret_cast<PositionFn>(At(kPosition, "Wwise's GetSourcePlayPosition"));
  g_segment = reinterpret_cast<SegmentFn>(At(kSegment, "Wwise's GetPlayingSegmentInfo"));
  g_track = reinterpret_cast<TrackFn>(At(kTrack, "the radio's song"));
  // GetRadioReceiverTrackName's call of the metadata lookup, measured.
  const auto trackName = FindAddress(kFeature, "the radio's track name", kTrackName);
  const auto metadata = FindAddress(kFeature, "the audio metadata lookup", kMetadata);
  if (!trackName || !metadata || CallTarget(trackName + kMetadataCall) != metadata) {
    FeatureOff(kFeature, "GetRadioReceiverTrackName does not call the audio metadata lookup");
    return "off (code differs from 2.51)";
  }
  g_metadata = reinterpret_cast<MetadataFn>(metadata);
  if (g_track) {
    const auto at = reinterpret_cast<std::uintptr_t>(g_track) + 0x24;
    g_audio = at + static_cast<std::intptr_t>(*reinterpret_cast<const std::int32_t *>(at - 4));
  }
  g_target = reinterpret_cast<void *>(At(kPost, "Wwise's PostEvent"));
  if (!g_target || !sdk->hooking->Attach(handle, g_target, reinterpret_cast<void *>(&PostDetour),
                                         reinterpret_cast<void **>(&g_original))) {
    g_target = nullptr;
    FeatureOff(kFeature, "could not hook Wwise's PostEvent");
    return "off (hook refused)";
  }
  return "hooked (the radio's songs ask for their point; keeps the playing ids of the sounds "
         "whose point can be read)";
}

void RemoveRadioSong(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  g_on.store(false);
  if (!g_target)
    return;
  sdk->hooking->Detach(handle, g_target);
  g_target = nullptr;
}

bool CheckRadioSong() {
  static const bool s_on = [] {
    if (!g_target) {
      FeatureOff(kFeature, "Wwise's PostEvent is not hooked");
      return false;
    }
    bool ok = ClassSizeIs(kFeature, "vehicleBaseObject", kVehicleSize);
    ok = PropertyAt(kFeature, "audioRadioTracksMetadata", "radioTracks", kTracks) && ok;
    ok = ClassSizeIs(kFeature, "audioRadioTrack", kTrackSize) && ok;
    ok = PropertyAt(kFeature, "audioRadioTrack", "trackEventName", 0x00) && ok;
    if (!ok)
      return false;
    FeatureOn(kFeature);
    g_on.store(true);
    BuildSongs();
    return true;
  }();
  return s_on;
}

void RunRadioSong() {
  // The audio metadata may load after the first frame: looked for once a
  // second (60 frames) until it is, long before any radio plays.
  static std::uint32_t s_frames = 0;
  if (!g_on.load() || g_songsReady.load() || ++s_frames % 60 != 0)
    return;
  BuildSongs();
}

std::int32_t RadioSongMs(void *vehicle) {
  const auto song = SongOf(vehicle);
  Playing playing{};
  std::int32_t ms = -1;
  // Unread (the radio's songs not known yet, a song none of them, Wwise
  // holding no point of it): -1, the song only; the script says it, a
  // fallback (`radio song unmatched`), with RadioSongWhy.
  if (FindSound(song, playing, ms))
    return ms;
  return -1;
}

std::string RadioSongWhy(void *vehicle) {
  if (!g_on.load())
    return "the radio song position feature is off";
  const auto name = SongOf(vehicle);
  if (name == 0)
    return "its radio names no song";
  const auto event = EventIdOf(name);
  const char *text = RED4ext::CName(name).ToString();
  const auto counts = std::format(
      "{} sound(s) posted since load, {} asked by us for their point, {} with a readable point "
      "by the game's sound objects",
      g_postCount.load(std::memory_order_relaxed), g_askedCount.load(std::memory_order_relaxed),
      g_readableCount.load(std::memory_order_relaxed));
  Playing playing{};
  std::int32_t ms = -1;
  if (FindSound(name, playing, ms))
    return std::format("its song {} at {} ms (playing id {})", text ? text : "?", ms,
                       playing.playing);
  const auto known =
      !g_songsReady.load()
          ? std::string("the radio's songs not known yet (the audio metadata "
                        "radio_tracks_metadata not loaded), none asked for its point")
      : IsRadioSong(name)
          ? std::format("one of the {} radio songs, asked for its point", g_songCount)
          : std::format("none of the {} radio songs (radio_tracks_metadata), not asked for its "
                        "point",
                        g_songCount);
  std::uint32_t flags = 0;
  const auto sound = StationSoundOf(name);
  const auto station =
      !sound.found ? std::string("its station holds no sound of it")
      : sound.playing == 0
          ? std::format("its station's sound of it not posted yet (state {})", sound.state)
          : std::format("its station's sound of it posted, playing id {}, the game's flags {:#04x}",
                        sound.playing, sound.flags);
  if (!LatestPost(event, playing, flags))
    return std::format("its song {} (Wwise event {:08x}; {}) not seen posted; {} ({})",
                       text ? text : "?", event, known, station, counts);
  return std::format("its song {} ({}) posted (playing id {}, flags {:#x}{}), Wwise reads no point "
                     "of it; {} ({})",
                     text ? text : "?", known, playing.playing, flags,
                     (flags & kReadable) ? "" : ", none asking for one", station, counts);
}

// Read, or never to be (the feature off: a key then names none, said).
bool RadioSongsKnown() { return g_songsReady.load(std::memory_order_acquire) || !g_on.load(); }

radio::SongOf RadioSongForKey(std::uint64_t key) {
  if (!g_songsReady.load(std::memory_order_acquire))
    return {radio::Named::Unknown, 0, 0};
  return radio::SongForKey(g_tracks, key);
}

std::string RadioSongName(std::uint64_t key) {
  if (!g_on.load())
    return std::format("key {:#x}: the radio's songs not read (the radio song position feature "
                       "is off)",
                       key);
  if (!RadioSongsKnown())
    return std::format("key {:#x}: the radio's songs not read yet (radio_tracks_metadata not "
                       "loaded)",
                       key);
  const auto song = radio::SongForKey(g_tracks, key);
  switch (song.named) {
  case radio::Named::Song: {
    const char *text = RED4ext::CName(song.event).ToString();
    return text && *text ? std::string(text)
                         : std::format("event {:#x} (key {:#x})", song.event, key);
  }
  case radio::Named::NoTrack:
    return "no song";
  case radio::Named::Unknown:
    return std::format("key {:#x}: none of the {} radio songs here has it", key, g_tracks.size());
  case radio::Named::Shared:
    return std::format("key {:#x}: {} radio songs share it, which one is not known", key,
                       song.songs);
  }
  return std::format("key {:#x}", key);
}

bool SeekRadioSong(void *vehicle, std::int32_t ms) {
  Playing playing{};
  std::int32_t now = -1;
  if (ms < 0 || !FindSound(SongOf(vehicle), playing, now))
    return false;
  return g_seek(playing.event, playing.object, ms, false, playing.playing) == kSuccess;
}
} // namespace tandem::plugin::engine
