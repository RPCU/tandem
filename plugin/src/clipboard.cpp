#include "clipboard.hpp"

#include "tandem/relay.hpp"

#include <windows.h>

#include <algorithm>
#include <cstddef>
#include <mutex>
#include <optional>
#include <string>
#include <thread>
#include <utility>

namespace tandem::plugin::clipboard {
namespace {
// Open for as long as it lives. The game's own window as its owner (without
// one, EmptyClipboard leaves no owner and SetClipboardData may fail).
struct Opened {
  bool ok{};
  Opened() {
    HWND window = GetForegroundWindow();
    DWORD process{};
    if (window)
      GetWindowThreadProcessId(window, &process);
    ok = OpenClipboard(process == GetCurrentProcessId() ? window : nullptr) != 0;
  }
  ~Opened() {
    if (ok)
      CloseClipboard();
  }
  Opened(const Opened &) = delete;
  Opened &operator=(const Opened &) = delete;
};
// A code and what may surround it: a text longer than this is none.
constexpr std::size_t kMost = 32;

bool Put(std::string_view text) {
  const Opened opened;
  if (!opened.ok)
    return false;
  HGLOBAL memory = GlobalAlloc(GMEM_MOVEABLE, (text.size() + 1) * sizeof(wchar_t));
  if (!memory)
    return false;
  auto *wide = static_cast<wchar_t *>(GlobalLock(memory));
  if (!wide) {
    GlobalFree(memory);
    return false;
  }
  std::transform(text.begin(), text.end(), wide,
                 [](char c) { return static_cast<wchar_t>(static_cast<unsigned char>(c)); });
  wide[text.size()] = L'\0';
  GlobalUnlock(memory);
  // Taken by the system once set; ours to free when it is not.
  if (EmptyClipboard() && SetClipboardData(CF_UNICODETEXT, memory))
    return true;
  GlobalFree(memory);
  return false;
}

// Its text; nullopt: another program holds it, ask again.
std::optional<std::string> Text() {
  if (!IsClipboardFormatAvailable(CF_UNICODETEXT))
    return std::string();
  const Opened opened;
  if (!opened.ok)
    return std::nullopt;
  HANDLE memory = GetClipboardData(CF_UNICODETEXT);
  const auto *wide = memory ? static_cast<const wchar_t *>(GlobalLock(memory)) : nullptr;
  if (!wide)
    return std::string();
  const auto most = std::min(kMost, static_cast<std::size_t>(GlobalSize(memory) / sizeof(wchar_t)));
  std::string text;
  for (std::size_t i = 0; i < most && wide[i] != L'\0'; ++i)
    text += wide[i] < 0x80 ? static_cast<char>(wide[i]) : '?';
  GlobalUnlock(memory);
  return text;
}

// The one worker: started by the first call, it takes what is asked and ends
// when nothing is.
struct Worker {
  std::mutex lock;
  bool running{};
  std::optional<std::string> put; // to copy
  int copied{-1};
  bool look{};
  std::string code;
  std::jthread thread;
  // The worker's alone.
  DWORD read{};

  void Wake() { // under lock
    if (running)
      return;
    running = true;
    if (thread.joinable())
      thread.join(); // (it ended: it cleared `running` last)
    thread = std::jthread([this] { Run(); });
  }

  void Run() {
    for (;;) {
      std::optional<std::string> text;
      bool looked{};
      {
        std::lock_guard _(lock);
        if (!put && !look) {
          running = false;
          return;
        }
        text = std::exchange(put, std::nullopt);
        looked = std::exchange(look, false);
      }
      if (text) {
        const bool done = Put(*text);
        std::lock_guard _(lock);
        if (!put) // (none asked for since)
          copied = done;
      }
      // Read only when the Join list asked, never because we copied.
      if (!looked)
        continue;
      // 0: no right to it, or none to tell: read each time.
      const DWORD now = GetClipboardSequenceNumber();
      if (now != 0 && now == read)
        continue;
      const auto held = Text();
      std::lock_guard _(lock);
      code = held ? net::CopiedJoinCode(*held) : std::string();
      read = held ? now : 0;
    }
  }
};
// Never destroyed: the process may end while another program is waited for.
Worker &TheWorker() {
  static auto *worker = new Worker;
  return *worker;
}
} // namespace

void Copy(std::string_view text) {
  auto &worker = TheWorker();
  std::lock_guard _(worker.lock);
  worker.put = std::string(text);
  worker.copied = -1;
  worker.Wake();
}

int Copied() {
  auto &worker = TheWorker();
  std::lock_guard _(worker.lock);
  return worker.copied;
}

std::string JoinCode() {
  auto &worker = TheWorker();
  std::lock_guard _(worker.lock);
  worker.look = true;
  worker.Wake();
  return worker.code;
}
} // namespace tandem::plugin::clipboard
