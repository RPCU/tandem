// The plugin on Linux for the script tests (docs/architecture/script-bench.md):
// the natives of plugin/src as they are, called by redscript-vm through a C
// interface, the real Runtime, the real net thread and the real Endpoint
// behind them. Time is the test's: every clock the code reads is ours, and
// the net thread runs one pass at a time, only while the caller waits for it,
// so a test gives the same run every time.

#include "bench.hpp"

#include "log.hpp"
#include "net_thread.hpp"

#include "tandem/endpoint.hpp"

#include <RedLib.hpp>

#include <windows.h>

#include <array>
#include <atomic>
#include <condition_variable>
#include <cstdlib>
#include <cstring>
#include <ctime>
#include <format>
#include <fstream>
#include <map>
#include <memory>
#include <mutex>
#include <optional>
#include <thread>
#include <unordered_map>

namespace bench {
namespace {
// ---- names ----------------------------------------------------------------
// (The plugin's net thread runs only while the caller waits: no lock.)
std::unordered_map<std::uint64_t, std::string> &Names() {
  static std::unordered_map<std::uint64_t, std::string> names{{0, "None"}};
  return names;
}
std::unordered_map<std::uint64_t, std::string> &Records() {
  static std::unordered_map<std::uint64_t, std::string> records{{0, ""}};
  return records;
}

std::optional<std::uint64_t> Number(std::string_view text, std::string_view prefix) {
  if (!text.starts_with(prefix) || !text.ends_with('>'))
    return std::nullopt;
  return std::strtoull(std::string(text.substr(prefix.size())).c_str(), nullptr, 16);
}

std::uint64_t Fnv(std::string_view text) {
  std::uint64_t hash = 0xCBF29CE484222325u;
  for (const unsigned char c : text)
    hash = (hash ^ c) * 0x100000001B3u;
  return hash;
}
} // namespace

std::uint64_t NameHash(std::string_view name) {
  if (name.empty() || name == "None")
    return 0;
  if (const auto number = Number(name, "<CName:"))
    return *number;
  const auto hash = Fnv(name);
  Names().try_emplace(hash, name);
  return hash;
}

std::uint64_t PathHash(std::string_view path) {
  std::string clean;
  for (const char c : path)
    clean += c == '/' ? '\\' : static_cast<char>(c >= 'A' && c <= 'Z' ? c - 'A' + 'a' : c);
  return clean.empty() ? 0 : Fnv(clean);
}

std::uint64_t RecordId(std::string_view name) {
  if (name.empty())
    return 0;
  if (const auto number = Number(name, "<TDBID:"))
    return *number;
  std::uint32_t crc = 0xFFFFFFFFu;
  for (const unsigned char c : name) {
    crc ^= c;
    for (int bit = 0; bit < 8; ++bit)
      crc = (crc >> 1) ^ (0xEDB88320u & (0u - (crc & 1u)));
  }
  const auto id = static_cast<std::uint64_t>(~crc) | static_cast<std::uint64_t>(name.size()) << 32;
  Records().try_emplace(id, name);
  return id;
}

const char *NameOf(std::uint64_t hash) {
  auto [it, added] = Names().try_emplace(hash);
  if (added)
    it->second = std::format("<CName:{:016X}>", hash);
  return it->second.c_str();
}

const char *RecordOf(std::uint64_t id) {
  auto [it, added] = Records().try_emplace(id);
  if (added)
    it->second = std::format("<TDBID:{:X}>", id);
  return it->second.c_str();
}

// ---- objects, natives -----------------------------------------------------
RED4ext::IScriptable *ObjectOf(std::uint64_t object, std::uint64_t entity, std::string type) {
  // (Each an entity: what a native reads past its class is an entity's.)
  static std::map<std::uint64_t, std::unique_ptr<RED4ext::ent::Entity>> s_objects;
  auto &kept = s_objects[object];
  if (!kept)
    kept = std::make_unique<RED4ext::ent::Entity>();
  kept->entityID = {entity};
  kept->benchObject = object;
  kept->benchEntity = entity;
  kept->benchClass = std::move(type);
  return kept.get();
}

std::vector<Native> &Natives() {
  static std::vector<Native> natives;
  return natives;
}

std::vector<std::function<void()>> &Describers(bool natives) {
  static std::array<std::vector<std::function<void()>>, 2> s_describers;
  return s_describers[natives ? 1 : 0];
}

// ---- time and the net thread's turns ---------------------------------------
namespace {
// (Not 0: 0 is "never" in most of what keeps a time.)
std::atomic<std::uint64_t> g_nowNs{1'000'000'000'000};

struct Turns {
  std::mutex lock;
  std::condition_variable changed;
  bool exists{};   // a net thread runs (its owner is a NetThread)
  bool parked{};   // it waits for its turn
  bool go{};       // the caller gave it one
  bool leaving{};  // its owner stops it: it runs on without turns
  bool sleeping{}; // parked in a sleep, not at its pass
  std::uint64_t wakeNs{};
};
Turns &Turn() {
  static Turns turns;
  return turns;
}

thread_local bool t_net = false;
// The VM's thread: a native's failure goes back to it.
thread_local bool t_script = false;

// On the net thread's end: nobody waits for it.
struct Leaves {
  ~Leaves() {
    if (!t_net)
      return;
    std::lock_guard _(Turn().lock);
    Turn().parked = true;
    Turn().exists = false;
    Turn().changed.notify_all();
  }
};

void Park(bool sleeping, std::uint64_t wakeNs) {
  thread_local Leaves leaves;
  auto &turn = Turn();
  std::unique_lock lock(turn.lock);
  t_net = true;
  if (turn.leaving)
    return;
  turn.parked = true;
  turn.sleeping = sleeping;
  turn.wakeNs = wakeNs;
  turn.changed.notify_all();
  turn.changed.wait(lock, [&] { return turn.go || turn.leaving; });
  turn.go = false;
  turn.parked = false;
}

// Until the net thread stands at its pass, asleep, or is gone.
void AwaitNet() {
  auto &turn = Turn();
  std::unique_lock lock(turn.lock);
  turn.changed.wait(lock, [&] { return !turn.exists || (turn.parked && !turn.go); });
}

void Pass() {
  auto &turn = Turn();
  {
    std::unique_lock lock(turn.lock);
    if (!turn.exists || !turn.parked || (turn.sleeping && g_nowNs < turn.wakeNs))
      return;
    turn.go = true;
    turn.changed.notify_all();
  }
  AwaitNet();
}
} // namespace

std::uint64_t NowNs() { return g_nowNs; }

void Advance(std::uint64_t ns) { g_nowNs += ns; }

void NetPass() { Pass(); }

bool NetRuns() {
  std::lock_guard _(Turn().lock);
  return Turn().exists;
}
} // namespace bench

// The clocks and sleeps of everything linked in (-Wl,--wrap).
extern "C" {
std::int64_t __wrap__ZNSt6chrono3_V212steady_clock3nowEv() {
  return static_cast<std::int64_t>(bench::NowNs());
}
std::int64_t __wrap__ZNSt6chrono3_V212system_clock3nowEv() {
  // 2077-01-01 00:00 UTC, and the bench's clock on.
  return static_cast<std::int64_t>(3'376'684'800'000'000'000u + bench::NowNs());
}
int __real_nanosleep(const timespec *, timespec *);
int __wrap_nanosleep(const timespec *length, timespec *left) {
  if (!bench::t_net)
    return __real_nanosleep(length, left);
  bench::Park(true, bench::NowNs() + static_cast<std::uint64_t>(length->tv_sec) * 1'000'000'000 +
                        static_cast<std::uint64_t>(length->tv_nsec));
  return 0;
}
}

// The net thread (net_thread.cpp as it is), begun and ended in step, and its
// endpoint: no socket, on the bench's wire.
#define NET_CTOR _ZN6tandem6plugin9NetThreadC1ENS0_6ConfigENS_5proto4BodyE
#define NET_DTOR _ZN6tandem6plugin9NetThreadD1Ev
#define WRAP2(name) __wrap_##name
#define WRAP(name) WRAP2(name)
#define REAL2(name) __real_##name
#define REAL(name) REAL2(name)

extern "C" {
void REAL(NET_CTOR)(void *self, tandem::plugin::Config *config, tandem::proto::Body body);
void WRAP(NET_CTOR)(void *self, tandem::plugin::Config *config, tandem::proto::Body body) {
  {
    std::lock_guard _(bench::Turn().lock);
    bench::Turn().exists = true;
    bench::Turn().parked = bench::Turn().go = bench::Turn().leaving = false;
  }
  // (Not waited for here: Runtime::Start makes it under its lock, which the
  // thread's first calls take. bench_call waits.)
  REAL(NET_CTOR)(self, config, body);
}
void REAL(NET_DTOR)(void *self);
void WRAP(NET_DTOR)(void *self) {
  {
    std::lock_guard _(bench::Turn().lock);
    bench::Turn().leaving = true;
    bench::Turn().changed.notify_all();
  }
  REAL(NET_DTOR)(self);
}
}

namespace tandem {
// (Members and statics: wrapped under their mangled names by the linker.)
std::vector<SessionEvent> RealUpdate(Endpoint *self, std::chrono::milliseconds wait) asm(
    "__real__ZN6tandem8Endpoint6UpdateENSt6chrono8durationIlSt5ratioILl1ELl1000EEEE");
std::vector<SessionEvent> WrapUpdate(Endpoint *self, std::chrono::milliseconds wait) asm(
    "__wrap__ZN6tandem8Endpoint6UpdateENSt6chrono8durationIlSt5ratioILl1ELl1000EEEE");
std::vector<SessionEvent> WrapUpdate(Endpoint *self, std::chrono::milliseconds) {
  if (bench::Ours() == self)
    bench::Park(false, 0);
  return RealUpdate(self, std::chrono::milliseconds{0});
}

// The net thread's endpoint, hosting or joining: on the bench's wire.
std::unique_ptr<Endpoint> WrapHost(
    Identity identity, std::uint16_t, std::string &, Timing timing,
    std::optional<
        net::RelayOptions>) asm("__wrap__ZN6tandem8Endpoint4HostENS_8IdentityEtRNSt7__cxx1112basic_"
                                "stringIcSt11char_"
                                "traitsIcESaIcEEENS_6TimingESt8optionalINS_3net12RelayOptionsEE");
std::unique_ptr<Endpoint> WrapHost(Identity identity, std::uint16_t, std::string &, Timing timing,
                                   std::optional<net::RelayOptions>) {
  return bench::OurEndpoint(std::move(identity), true, timing);
}
std::unique_ptr<Endpoint>
WrapJoin(Identity identity, const JoinTarget &, std::string &, Timing timing) asm(
    "__wrap__ZN6tandem8Endpoint4JoinENS_8IdentityERKNS_10JoinTargetERNSt7__cxx1112basic_"
    "stringIcSt11char_traitsIcESaIcEEENS_6TimingE");
std::unique_ptr<Endpoint> WrapJoin(Identity identity, const JoinTarget &, std::string &,
                                   Timing timing) {
  return bench::OurEndpoint(std::move(identity), false, timing);
}
void RealGone(Endpoint *self) asm("__real__ZN6tandem8EndpointD1Ev");
void WrapGone(Endpoint *self) asm("__wrap__ZN6tandem8EndpointD1Ev");
void WrapGone(Endpoint *self) {
  bench::OursGone(self);
  RealGone(self);
}
} // namespace tandem

std::uint64_t GetTickCount64() { return bench::NowNs() / 1'000'000; }
std::uint32_t GetCurrentThreadId() { return bench::t_net ? 2 : 1; }

namespace RED4ext::v1 {
namespace {
void Line(const char *level, const char *message) {
  static const bool s_shown = std::getenv("VM_LOG") != nullptr;
  bench::Logged().push_back(std::string(level) + message);
  // Our game's log as a file, for the tools that read a real one.
  static std::ofstream s_file = [] {
    const char *folder = std::getenv("TANDEM_BENCH_LOGS");
    return folder ? std::ofstream(std::string(folder) + "/partner.log") : std::ofstream();
  }();
  if (s_file.is_open())
    s_file << bench::LogStamp() << message << '\n' << std::flush;
  if (s_shown)
    std::fprintf(stderr, "    [plugin] %s%s\n", level, message);
}
} // namespace
void Logger::Info(PluginHandle, const char *message) const { Line("", message); }
void Logger::Warn(PluginHandle, const char *message) const { Line("warning: ", message); }
void Logger::Error(PluginHandle, const char *message) const { Line("error: ", message); }
} // namespace RED4ext::v1

namespace bench {
std::map<std::string, std::uint32_t> &EngineCalls() {
  static std::map<std::string, std::uint32_t> calls;
  return calls;
}
std::string LogStamp() {
  const auto ms = NowNs() / 1'000'000;
  return std::format("[2077-01-01 {:02}:{:02}:{:02}.{:03}] [info    ] [     1] [tandem] ",
                     ms / 3'600'000 % 24, ms / 60'000 % 60, ms / 1000 % 60, ms % 1000);
}
std::vector<std::string> &Logged() {
  static std::vector<std::string> lines;
  return lines;
}
} // namespace bench

// ---- the scripts, called from C++ -------------------------------------------
namespace {
using ScriptCall = int (*)(const char *name, const std::uint8_t *in, std::size_t size,
                           std::uint32_t values, const std::uint8_t **out, std::size_t *outSize);
ScriptCall g_script{};
} // namespace

namespace bench {
std::deque<RED4ext::CBaseFunction> &ScriptFunctions() {
  static std::deque<RED4ext::CBaseFunction> functions;
  return functions;
}
bool CallScript(const std::string &name, const Writer &in, std::uint32_t values,
                std::vector<std::uint8_t> &answer) {
  const std::uint8_t *out{};
  std::size_t size{};
  if (!g_script || g_script(name.c_str(), in.bytes.data(), in.bytes.size(), values, &out, &size))
    return false;
  answer.assign(out, out + size);
  return true;
}
} // namespace bench

// ---- the C interface --------------------------------------------------------
namespace {
std::vector<std::uint8_t> g_answer;

int Fail(std::string_view why) {
  g_answer.assign(why.begin(), why.end());
  return 1;
}
} // namespace

extern "C" {
#define BENCH_API __attribute__((visibility("default")))
// Once, after the library is loaded: how many natives it has.
BENCH_API std::uint32_t bench_open() {
  if (bench::Natives().empty()) {
    static const RED4ext::v1::Logger s_logger{};
    tandem::plugin::log::g_logger = &s_logger;
    for (const bool natives : {false, true})
      for (const auto &describe : bench::Describers(natives))
        describe();
  }
  return static_cast<std::uint32_t>(bench::Natives().size());
}
// The VM's side of a call from C++ into the scripts, and the names of their
// static functions ("Class::Func;Params", a line each).
BENCH_API void bench_scripts(ScriptCall call, const char *names) {
  g_script = call;
  bench::ScriptFunctions().clear();
  std::string_view left = names;
  while (!left.empty()) {
    const auto end = left.find('\n');
    const std::string name(left.substr(0, end));
    bench::ScriptFunctions().push_back({.fullName = {name.c_str()}, .shortName = {}});
    left = end == std::string_view::npos ? std::string_view{} : left.substr(end + 1);
  }
}
BENCH_API const char *bench_name(std::uint32_t i) { return bench::Natives()[i].name.c_str(); }
BENCH_API const char *bench_signature(std::uint32_t i) {
  return bench::Natives()[i].signature.c_str();
}
// 0: `*out` is the answer's bytes. 1: why it failed, as text. 2: it reached
// the engine, which is not here: what it called.
BENCH_API int bench_call(std::uint32_t i, const std::uint8_t *in, std::size_t size,
                         const std::uint8_t **out, std::size_t *outSize) {
  int code = 0;
  bench::t_script = true;
  try {
    bench::BeforeNative();
    bench::Reader reader{in, in + size};
    bench::Writer writer;
    bench::Natives().at(i).call(reader, writer);
    g_answer = std::move(writer.bytes);
    if (reader.at != reader.end)
      code = Fail("bench: more arguments than the native takes");
    else if (bench::Natives()[i].signature.contains("->array"))
      bench::AfterList();
  } catch (const bench::EngineCall &missing) {
    Fail(missing.what());
    code = 2;
  } catch (const std::exception &error) {
    code = Fail(error.what());
  }
  // A net thread this native began stands at its first pass before the
  // scripts go on.
  bench::AwaitNet();
  *out = g_answer.data();
  *outSize = g_answer.size();
  return code;
}
// What an undefined engine symbol comes to (bench/stubs.py): noted, the
// native goes on with 0...
void bench_noted(const char *symbol) { ++bench::EngineCalls()[symbol]; }
// ...or, for one whose answer cannot be made up, the native ends there. On
// the net thread nobody would take it: noted alone.
std::uint64_t bench_missing(const char *symbol) {
  bench_noted(symbol);
  if (bench::t_script)
    throw bench::EngineCall(symbol);
  return 0;
}
}
