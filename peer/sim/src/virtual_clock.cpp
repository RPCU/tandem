// Simulated time (virtual_clock.hpp): the linker sends the program's, core's
// and ENet's calls to the functions below (peer/CMakeLists.txt, --wrap).

#include "tandem/sim/virtual_clock.hpp"

#include <algorithm>
#include <array>
#include <atomic>
#include <cerrno>
#include <chrono>
#include <condition_variable>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <ctime>
#include <limits>
#include <list>
#include <map>
#include <memory>
#include <mutex>
#include <poll.h>
#include <pthread.h>
#include <set>
#include <thread>
#include <utility>
#include <vector>

#include <enet/enet.h>

namespace {
using SteadyPoint = std::chrono::steady_clock::time_point;
constexpr std::uint64_t kNever = std::numeric_limits<std::uint64_t>::max();
// What a poll that does not wait costs (a loop of Update(0)), and a reading
// of the clock: time moves in a loop that never waits.
constexpr int kStuckS = 30;
constexpr std::uint64_t kPollNs = 200'000, kReadNs = 200;
// Where simulated time begins, the same in every run (some 115 days), and how
// long a new thread waits for its turn at most: its maker may wait for it on
// something the clock does not see.
constexpr std::uint64_t kBeginNs = 10'000'000'000'000'000;
constexpr long kFirstTurnNs = 50'000'000;
// This thread's number (Clock::Started; 0: the program's own).
thread_local std::uint64_t t_thread = 0;
} // namespace

extern "C" {
SteadyPoint __real__ZNSt6chrono3_V212steady_clock3nowEv();
int __real_nanosleep(const timespec *, timespec *);
enet_uint32 __real_enet_time_get();
int __real_enet_socket_wait(ENetSocket, enet_uint32 *, enet_uint32);
int __real_enet_socketset_select(ENetSocket, ENetSocketSet *, ENetSocketSet *, enet_uint32);
int __real_enet_host_service(ENetHost *, ENetEvent *, enet_uint32);
void __real__ZNSt6thread4joinEv(std::thread *);
}

namespace {
class Clock {
public:
  static Clock &Get() {
    static Clock clock;
    return clock;
  }

  bool Real() {
    const std::lock_guard lock(m_mutex);
    return m_real > 0;
  }
  void SetReal(bool on) {
    const std::lock_guard lock(m_mutex);
    m_real += on ? 1 : -1;
    // Simulated time goes on from where it was, or from now: never back.
    // The real one is the machine's as it is, which a timed wait on a
    // condition variable counts on.
    if (m_real == 0)
      m_now = std::max({m_now, kBeginNs, RealNs()});
  }
  void Restart() {
    const std::lock_guard lock(m_mutex);
    if (m_real > 0)
      return;
    m_now = kBeginNs;
    m_lastWoken = 0;
  }
  std::uint64_t Now() {
    const std::lock_guard lock(m_mutex);
    if (m_real == 0)
      m_now += kReadNs;
    ++m_moves;
    return NowLocked();
  }

  // Waits until `forNs` from now, or one of `fds` has something to read.
  void Wait(std::uint64_t forNs, std::vector<pollfd> fds, bool first = false) {
    std::unique_lock lock(m_mutex);
    const auto self = m_waiting.insert(m_waiting.end(), {forNs == kNever ? kNever : m_now + forNs,
                                                         std::move(fds), t_thread, false});
    MoveOn();
    // (Not wait_for: it would read the clock, this one, whose lock we hold.)
    auto moves = m_moves;
    const auto patience = [&] {
      timespec limit{};
      clock_gettime(CLOCK_MONOTONIC, &limit);
      if (!first) {
        limit.tv_sec += kStuckS;
      } else if ((limit.tv_nsec += kFirstTurnNs) >= 1'000'000'000) {
        limit.tv_nsec -= 1'000'000'000;
        ++limit.tv_sec;
      }
      return limit;
    };
    auto limit = patience();
    while (!self->awake) {
      if (pthread_cond_clockwait(m_changed.native_handle(), m_mutex.native_handle(),
                                 CLOCK_MONOTONIC, &limit) == ETIMEDOUT &&
          !self->awake) {
        if (first)
          break;
        // (A long wait among threads that work is none of it.)
        if (moves != m_moves) {
          moves = m_moves;
          limit = patience();
          continue;
        }
        std::fputs("virtual clock: a thread neither waits nor ends for 30 s: it blocks on "
                   "something the clock does not see. Give what it does a "
                   "tandem::sim::RealTime (virtual_clock.hpp).\n",
                   stderr);
        std::abort();
      }
    }
    m_waiting.erase(self);
  }

  // The program's threads, each by a number of its own (the system gives an
  // ended one's id again).
  std::uint64_t Started() {
    const std::lock_guard lock(m_mutex);
    ++m_threads;
    return ++m_lastThread;
  }
  void Named(pthread_t id, std::uint64_t thread) {
    const std::lock_guard lock(m_mutex);
    m_ids[id] = thread;
  }
  // Joining is waiting for the other: the one that joins does not count until
  // the other ends, and then takes its place, in one step. Counted again only
  // once the system has woken it, it would find the clock moved by whatever
  // a third thread waited meanwhile.
  void Joining(pthread_t id) {
    const std::lock_guard lock(m_mutex);
    const auto thread = m_ids[id];
    if (m_ended.erase(thread) > 0)
      return;
    m_joined.insert(thread);
    --m_threads;
    MoveOn();
  }
  void Ended(std::uint64_t thread) {
    const std::lock_guard lock(m_mutex);
    if (m_joined.erase(thread) > 0)
      return;
    m_ended.insert(thread);
    --m_threads;
    MoveOn();
  }

private:
  struct Waiting {
    std::uint64_t until{};
    std::vector<pollfd> fds;
    std::uint64_t thread{};
    bool awake{};
  };

  static std::uint64_t RealNs() {
    return static_cast<std::uint64_t>(
        __real__ZNSt6chrono3_V212steady_clock3nowEv().time_since_epoch().count());
  }
  std::uint64_t NowLocked() const { return m_real > 0 ? RealNs() : m_now; }

  // Every thread waits: wakes one, with something to read or else the first
  // whose time comes, to which the clock moves. One at a time, in turn by
  // their numbers: what one does never falls beside another's, and a run is
  // the same every time.
  void MoveOn() {
    int asleep = 0;
    for (const auto &waiting : m_waiting)
      asleep += waiting.awake ? 0 : 1;
    if (asleep == 0 || asleep < m_threads)
      return;
    ++m_moves;
    // After the last one woken, round.
    const auto turn = [&](const Waiting &waiting) {
      return std::pair{waiting.thread <= m_lastWoken, waiting.thread};
    };
    Waiting *next = nullptr;
    for (auto &waiting : m_waiting)
      if (!waiting.awake && !waiting.fds.empty() && (!next || turn(waiting) < turn(*next)) &&
          ::poll(waiting.fds.data(), waiting.fds.size(), 0) > 0)
        next = &waiting;
    if (!next) {
      for (auto &waiting : m_waiting)
        if (!waiting.awake && waiting.until != kNever &&
            (!next || waiting.until < next->until ||
             (waiting.until == next->until && turn(waiting) < turn(*next))))
          next = &waiting;
      if (!next)
        return; // (everyone joins somebody: the job's own limit ends it)
      m_now = std::max(m_now, next->until);
    }
    next->awake = true;
    m_lastWoken = next->thread;
    m_changed.notify_all();
  }

  std::mutex m_mutex;
  std::condition_variable m_changed;
  std::uint64_t m_now{};
  int m_real{1};           // the machine's clock until SimulateTime, and for each RealTime
  int m_threads{1};        // the program's own, and those it started
  std::uint64_t m_moves{}; // a standstill is when this one stands
  std::list<Waiting> m_waiting;
  std::uint64_t m_lastThread{}, m_lastWoken{};
  std::map<pthread_t, std::uint64_t> m_ids;
  std::set<std::uint64_t> m_joined, m_ended; // being joined; ended, not joined yet
};
} // namespace

// std::thread::_State, which is private: libstdc++'s two virtual functions,
// in its order (the ABI's, unchanged since GCC 6). Not in the unnamed
// namespace: there the compiler sees every class made of it, takes our own
// for the only one, and calls it where libstdc++'s was meant (-O2). So would
// a whole-program build (LTO), and -fsanitize=vptr objects to it.
namespace tandem::sim::thread_abi {
struct State {
  virtual ~State() = default;
  virtual void Run() = 0;
};
} // namespace tandem::sim::thread_abi
using ThreadState = tandem::sim::thread_abi::State;

namespace tandem::sim {
void SimulateTime() { Clock::Get().SetReal(false); }
namespace {
std::atomic<std::uint64_t> g_taken{};
}
std::uint64_t RealTimesTaken() { return g_taken; }
RealTime::RealTime() {
  ++g_taken;
  Clock::Get().SetReal(true);
}
RealTime::~RealTime() { Clock::Get().SetReal(false); }
bool TimeIsReal() { return Clock::Get().Real(); }
void RestartTime() { Clock::Get().Restart(); }
} // namespace tandem::sim

extern "C" {
SteadyPoint __wrap__ZNSt6chrono3_V212steady_clock3nowEv() {
  return SteadyPoint(std::chrono::nanoseconds(Clock::Get().Now()));
}

int __wrap_nanosleep(const timespec *time, timespec *left) {
  auto &clock = Clock::Get();
  if (clock.Real())
    return __real_nanosleep(time, left);
  clock.Wait(static_cast<std::uint64_t>(time->tv_sec) * 1'000'000'000 +
                 static_cast<std::uint64_t>(time->tv_nsec),
             {});
  return 0;
}

enet_uint32 __wrap_enet_time_get() {
  return static_cast<enet_uint32>(Clock::Get().Now() / 1'000'000);
}

int __wrap_enet_socket_wait(ENetSocket socket, enet_uint32 *condition, enet_uint32 timeout) {
  auto &clock = Clock::Get();
  if (!clock.Real() && timeout > 0 && (*condition & ENET_SOCKET_WAIT_RECEIVE)) {
    clock.Wait(std::uint64_t{timeout} * 1'000'000, {{socket, POLLIN, 0}});
    timeout = 0;
  }
  return __real_enet_socket_wait(socket, condition, timeout);
}

int __wrap_enet_socketset_select(ENetSocket highest, ENetSocketSet *read, ENetSocketSet *write,
                                 enet_uint32 timeout) {
  auto &clock = Clock::Get();
  if (!clock.Real()) {
    std::vector<pollfd> fds;
    for (ENetSocket fd = 0; read && fd <= highest; ++fd)
      if (ENET_SOCKETSET_CHECK(*read, fd))
        fds.push_back({fd, POLLIN, 0});
    clock.Wait(std::max<std::uint64_t>(std::uint64_t{timeout} * 1'000'000, kPollNs),
               std::move(fds));
    timeout = 0;
  }
  return __real_enet_socketset_select(highest, read, write, timeout);
}

int __wrap_enet_host_service(ENetHost *host, ENetEvent *event, enet_uint32 timeout) {
  const int out = __real_enet_host_service(host, event, timeout);
  auto &clock = Clock::Get();
  if (out == 0 && timeout == 0 && !clock.Real())
    clock.Wait(kPollNs, {{host->socket, POLLIN, 0}});
  return out;
}

// (Aligned: std::async calls it through a pointer to a member, whose lowest
// bit says "virtual".)
[[gnu::aligned(16)]] void __wrap__ZNSt6thread4joinEv(std::thread *thread) {
  Clock::Get().Joining(thread->native_handle());
  __real__ZNSt6thread4joinEv(thread);
}

// std::thread::_M_start_thread(_State_ptr, void (*)()): the new thread is
// counted before it runs, or the clock would run away while it starts.
void __real__ZNSt6thread15_M_start_threadESt10unique_ptrINS_6_StateESt14default_deleteIS1_EEPFvvE(
    std::thread *, std::unique_ptr<ThreadState>, void (*)());
void __wrap__ZNSt6thread15_M_start_threadESt10unique_ptrINS_6_StateESt14default_deleteIS1_EEPFvvE(
    std::thread *thread, std::unique_ptr<ThreadState> state, void (*depend)()) {
  struct Counted : ThreadState {
    Counted(std::unique_ptr<ThreadState> run, std::uint64_t n) : inner(std::move(run)), number(n) {}
    void Run() override {
      t_thread = number;
      if (auto &clock = Clock::Get(); !clock.Real())
        clock.Wait(0, {}, true);
      inner->Run();
      inner.reset();
      Clock::Get().Ended(number);
    }
    std::unique_ptr<ThreadState> inner;
    std::uint64_t number;
  };
  const auto number = Clock::Get().Started();
  __real__ZNSt6thread15_M_start_threadESt10unique_ptrINS_6_StateESt14default_deleteIS1_EEPFvvE(
      thread, std::make_unique<Counted>(std::move(state), number), depend);
  // (Whoever joins it has this call behind it.)
  Clock::Get().Named(thread->native_handle(), number);
}
}
