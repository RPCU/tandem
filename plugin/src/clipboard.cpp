#include "clipboard.hpp"

#include <windows.h>

#include <algorithm>
#include <cstddef>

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
constexpr std::size_t kMost = 256;
} // namespace

bool Copy(std::string_view text) {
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

std::string Text() {
  if (!IsClipboardFormatAvailable(CF_UNICODETEXT))
    return {};
  const Opened opened;
  if (!opened.ok)
    return {};
  HANDLE memory = GetClipboardData(CF_UNICODETEXT);
  const auto *wide = memory ? static_cast<const wchar_t *>(GlobalLock(memory)) : nullptr;
  if (!wide)
    return {};
  const auto most = std::min(kMost, static_cast<std::size_t>(GlobalSize(memory) / sizeof(wchar_t)));
  std::string text;
  for (std::size_t i = 0; i < most && wide[i] != L'\0'; ++i)
    text += wide[i] < 0x80 ? static_cast<char>(wide[i]) : ' ';
  GlobalUnlock(memory);
  return text;
}
} // namespace tandem::plugin::clipboard
