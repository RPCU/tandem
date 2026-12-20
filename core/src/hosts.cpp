#include "tandem/hosts.hpp"

#include "tandem/campaigns.hpp"
#include "tandem/relay.hpp"

#include <algorithm>
#include <cctype>
#include <charconv>
#include <format>

namespace tandem::hosts {
namespace {
std::string_view Trim(std::string_view text) {
  const auto first = text.find_first_not_of(" \t\r\n");
  if (first == std::string_view::npos)
    return {};
  const auto last = text.find_last_not_of(" \t\r\n");
  return text.substr(first, last - first + 1);
}

// `size` lower-case hex digits.
bool LowerHex(std::string_view text, std::size_t size) {
  return text.size() == size && std::ranges::all_of(text, [](char c) {
           return (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f');
         });
}

// A code entry for this host name (any case).
bool SameName(const Recent &recent, std::string_view name) {
  return !recent.code.empty() && recent.name.size() == name.size() &&
         std::ranges::equal(recent.name, name, [](char a, char b) {
           return std::tolower(static_cast<unsigned char>(a)) ==
                  std::tolower(static_cast<unsigned char>(b));
         });
}

bool HostNameChar(char c) {
  return std::isalnum(static_cast<unsigned char>(c)) || c == '-' || c == '_';
}

bool Digits(std::string_view text) {
  return !text.empty() && std::ranges::all_of(text, [](char c) {
    return std::isdigit(static_cast<unsigned char>(c));
  });
}

bool Ipv6Char(char c) {
  return std::isxdigit(static_cast<unsigned char>(c)) || c == ':' || c == '.';
}

bool ValidName(std::string_view name);

// An IPv6 address as text: groups of 1 to 4 hex digits, at most one "::",
// eight groups in all (a dotted IPv4 address at the end counts two).
bool ValidIpv6(std::string_view text) {
  if (text.size() < 2 || text.size() > 45 || !std::ranges::all_of(text, Ipv6Char))
    return false;
  const auto gap = text.find("::");
  if (gap != std::string_view::npos && text.find("::", gap + 1) != std::string_view::npos)
    return false;
  int groups = 0;
  const auto count = [&](std::string_view part, bool last) {
    if (part.empty())
      return true;
    for (std::size_t start = 0;;) {
      const auto colon = part.find(':', start);
      const auto group =
          part.substr(start, colon == std::string_view::npos ? colon : colon - start);
      const bool final = colon == std::string_view::npos;
      if (final && last && group.find('.') != std::string_view::npos) {
        if (!ValidName(group) || !std::ranges::all_of(group, [](char c) {
              return c == '.' || std::isdigit(static_cast<unsigned char>(c));
            }))
          return false;
        groups += 2;
        return true;
      }
      if (group.empty() || group.size() > 4 || !std::ranges::all_of(group, [](char c) {
            return std::isxdigit(static_cast<unsigned char>(c));
          }))
        return false;
      ++groups;
      if (final)
        return true;
      start = colon + 1;
    }
  };
  if (gap == std::string_view::npos)
    return count(text, true) && groups == 8;
  return count(text.substr(0, gap), false) && count(text.substr(gap + 2), true) && groups < 8;
}

// A port's digits, 1 to 65535.
std::optional<std::uint16_t> PortOf(std::string_view text) {
  std::uint16_t value{};
  const auto [end, ec] = std::from_chars(text.data(), text.data() + text.size(), value);
  if (!Digits(text) || ec != std::errc{} || end != text.data() + text.size() || value == 0)
    return std::nullopt;
  return value;
}

// A host name, or a dotted IPv4 address when every label is digits.
bool ValidName(std::string_view name) {
  if (name.empty() || name.size() > 253)
    return false;
  std::vector<std::string_view> labels;
  for (std::size_t start = 0;;) {
    const auto dot = name.find('.', start);
    const auto label = name.substr(start, dot == std::string_view::npos ? dot : dot - start);
    if (label.empty() || label.size() > 63 || label.front() == '-' || label.back() == '-' ||
        !std::ranges::all_of(label, HostNameChar))
      return false;
    labels.push_back(label);
    if (dot == std::string_view::npos)
      break;
    start = dot + 1;
  }
  if (!std::ranges::all_of(labels, Digits))
    return true;
  return labels.size() == 4 && std::ranges::all_of(labels, [](std::string_view label) {
           int value{};
           std::from_chars(label.data(), label.data() + label.size(), value);
           return label.size() <= 3 && value <= 255;
         });
}
} // namespace

std::string_view ProblemWord(Problem problem) {
  switch (problem) {
  case Problem::None:
    return "";
  case Problem::Empty:
    return "empty";
  case Problem::Port:
    return "port";
  case Problem::Name:
    return "name";
  }
  return "name";
}

namespace {
Checked Refused(Problem problem) {
  Checked checked;
  checked.problem = problem;
  return checked;
}
} // namespace

Checked Check(std::string_view text, std::uint16_t defaultPort) {
  text = Trim(text);
  if (text.empty())
    return Refused(Problem::Empty);
  Target target{.port = defaultPort};
  std::string_view ipv6;
  if (text.front() == '[') {
    // "[IPv6]" or "[IPv6]:port".
    const auto close = text.find(']');
    if (close == std::string_view::npos)
      return Refused(Problem::Name);
    ipv6 = text.substr(1, close - 1);
    const auto rest = text.substr(close + 1);
    if (!rest.empty()) {
      const auto port = rest.front() == ':' ? PortOf(rest.substr(1)) : std::nullopt;
      if (!port)
        return Refused(Problem::Port);
      target.port = *port;
    }
  } else if (std::ranges::count(text, ':') > 1) {
    ipv6 = text; // bare: on the default port
  }
  if (!ipv6.empty() || text.front() == '[') {
    if (!ValidIpv6(ipv6))
      return Refused(Problem::Name);
    if (target.port == 0)
      return Refused(Problem::Port);
    for (const char c : ipv6)
      target.address.push_back(static_cast<char>(std::tolower(static_cast<unsigned char>(c))));
    Checked checked;
    checked.target = std::move(target);
    return checked;
  }
  if (const auto colon = text.find(':'); colon != std::string_view::npos) {
    const auto port = PortOf(text.substr(colon + 1));
    if (!port)
      return Refused(Problem::Port);
    target.port = *port;
    text = text.substr(0, colon);
  }
  if (!ValidName(text))
    return Refused(Problem::Name);
  if (target.port == 0)
    return Refused(Problem::Port);
  target.address.reserve(text.size());
  for (const char c : text)
    target.address.push_back(static_cast<char>(std::tolower(static_cast<unsigned char>(c))));
  Checked checked;
  checked.target = std::move(target);
  return checked;
}

std::optional<Target> Parse(std::string_view text, std::uint16_t defaultPort) {
  return Check(text, defaultPort).target;
}

std::string Format(const Target &target) {
  if (target.address.find(':') != std::string::npos)
    return std::format("[{}]:{}", target.address, target.port);
  return std::format("{}:{}", target.address, target.port);
}

std::vector<Recent> ParseRecent(std::string_view text) {
  std::vector<Recent> out;
  while (!text.empty() && out.size() < kMaxRecent) {
    const auto end = text.find('\n');
    auto line = Trim(text.substr(0, end));
    text = end == std::string_view::npos ? std::string_view{} : text.substr(end + 1);
    // The host's ID first, when it is known (32 hex digits), then its seal
    // key (64).
    std::string hostId, sealKey;
    const auto prefix = [&](std::string_view tag, std::size_t size, std::string &into) {
      if (!line.starts_with(tag))
        return true;
      const auto space = line.find(' ');
      const auto value =
          line.substr(tag.size(), space == std::string_view::npos ? std::string_view::npos
                                                                  : space - tag.size());
      if (!LowerHex(value, size))
        return false;
      into = std::string(value);
      line = space == std::string_view::npos ? std::string_view{} : Trim(line.substr(space));
      return true;
    };
    if (!prefix("id:", 32, hostId) || !prefix("seal:", 64, sealKey))
      continue;
    const auto space = line.find(' ');
    const auto where = line.substr(0, space);
    std::string name =
        space == std::string_view::npos ? std::string{} : std::string(Trim(line.substr(space)));
    if (where.starts_with("code:")) {
      // A join code: six letters and digits, known by the host's name.
      const auto code = where.substr(5);
      const bool valid = code.size() == 6 && std::ranges::all_of(code, [](char c) {
                           return (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9');
                         });
      if (valid && !name.empty() &&
          std::ranges::none_of(out, [&](const Recent &r) { return SameName(r, name); }))
        out.push_back(
            {{}, std::move(name), std::string(code), std::move(hostId), std::move(sealKey)});
      continue;
    }
    // A line without a port is not one we wrote.
    if (where.find(':') == std::string_view::npos)
      continue;
    auto target = Parse(where, 0);
    if (!target || std::ranges::any_of(
                       out, [&](const Recent &r) { return r.code.empty() && r.target == *target; }))
      continue;
    out.push_back({*target, std::move(name), {}, std::move(hostId), std::move(sealKey)});
  }
  return out;
}

std::string FormatRecent(const std::vector<Recent> &list) {
  std::string out;
  for (const auto &recent : list) {
    if (!recent.hostId.empty())
      out += "id:" + recent.hostId + ' ';
    if (!recent.sealKey.empty())
      out += "seal:" + recent.sealKey + ' ';
    out += recent.code.empty() ? Format(recent.target) : "code:" + recent.code;
    if (!recent.name.empty())
      out += ' ' + recent.name;
    out += '\n';
  }
  return out;
}

void Remember(std::vector<Recent> &list, const Target &target, std::string name) {
  // A name is one line.
  std::ranges::replace(name, '\n', ' ');
  std::ranges::replace(name, '\r', ' ');
  const auto old = std::ranges::find_if(
      list, [&](const Recent &r) { return r.code.empty() && r.target == target; });
  std::string hostId, sealKey;
  if (old != list.end()) {
    if (name.empty())
      name = old->name;
    hostId = std::move(old->hostId);
    sealKey = std::move(old->sealKey);
    list.erase(old);
  }
  list.insert(list.begin(),
              Recent{target, std::move(name), {}, std::move(hostId), std::move(sealKey)});
  if (list.size() > kMaxRecent)
    list.resize(kMaxRecent);
}

void RememberCode(std::vector<Recent> &list, std::string code, std::string name) {
  std::ranges::replace(name, '\n', ' ');
  std::ranges::replace(name, '\r', ' ');
  if (name.empty() || code.empty())
    return;
  std::string hostId, sealKey;
  for (auto &r : list) {
    if (SameName(r, name) && !r.hostId.empty())
      hostId = std::move(r.hostId);
    if (SameName(r, name) && !r.sealKey.empty())
      sealKey = std::move(r.sealKey);
  }
  std::erase_if(list, [&](const Recent &r) { return SameName(r, name); });
  list.insert(list.begin(),
              Recent{{}, std::move(name), std::move(code), std::move(hostId), std::move(sealKey)});
  if (list.size() > kMaxRecent)
    list.resize(kMaxRecent);
}

bool NoteHostId(std::vector<Recent> &list, const std::optional<Target> &target,
                std::string_view name, std::string hostId) {
  const auto entry = std::ranges::find_if(list, [&](const Recent &r) {
    return target ? r.code.empty() && r.target == *target : SameName(r, name);
  });
  if (entry == list.end() || hostId.size() != 32)
    return false;
  // One entry per host ID: an older one of it goes.
  std::erase_if(list, [&](const Recent &r) { return &r != &*entry && r.hostId == hostId; });
  const auto again = std::ranges::find_if(list, [&](const Recent &r) {
    return target ? r.code.empty() && r.target == *target : SameName(r, name);
  });
  again->hostId = std::move(hostId);
  return true;
}

void RememberById(std::vector<Recent> &list, std::string_view hostId, std::string name) {
  std::ranges::replace(name, '\n', ' ');
  std::ranges::replace(name, '\r', ' ');
  const auto entry =
      std::ranges::find_if(list, [&](const Recent &r) { return r.hostId == hostId; });
  if (hostId.empty() || entry == list.end())
    return;
  auto recent = std::move(*entry);
  list.erase(entry);
  if (!name.empty())
    recent.name = std::move(name);
  list.insert(list.begin(), std::move(recent));
}

std::string KeyOf(const Recent &recent) {
  if (!recent.hostId.empty())
    return campaigns::HostOfId(recent.hostId);
  if (recent.code.empty())
    return campaigns::HostOfAddress(recent.target.address, recent.target.port);
  return campaigns::HostOfName(recent.name);
}

std::string KeyOfTarget(const std::vector<Recent> &list, std::string_view target) {
  if (!net::NormalizeJoinCode(target))
    return std::string(target);
  std::string wanted;
  for (const char c : target)
    if (c != '-')
      wanted.push_back(static_cast<char>(std::toupper(static_cast<unsigned char>(c))));
  for (const auto &recent : list)
    if (!recent.code.empty() && recent.code == wanted)
      return KeyOf(recent);
  return {};
}

Welcome WelcomedBy(const Joined &joined, std::string_view hostName) {
  if (!joined.hostId.empty())
    return {Welcome::Entry::ById, campaigns::HostOfId(joined.hostId)};
  if (joined.joinCode.empty())
    return {Welcome::Entry::ByAddress,
            campaigns::HostOfAddress(joined.address.address, joined.address.port)};
  if (!hostName.empty())
    return {Welcome::Entry::ByCode, campaigns::HostOfName(hostName)};
  return {};
}

std::optional<Target> CardTarget(const Joined &joined) {
  if (joined.joinCode.empty() && joined.hostId.empty())
    return joined.address;
  return std::nullopt;
}

namespace {
// The entry a join came by (WelcomedBy's way); none for a code without the
// host's name.
bool CameBy(const Recent &r, const Joined &joined, std::string_view hostName) {
  if (!joined.hostId.empty())
    return r.hostId == joined.hostId;
  if (joined.joinCode.empty())
    return r.code.empty() && r.target == joined.address;
  return !hostName.empty() && SameName(r, hostName);
}

Recent *EntryOf(std::vector<Recent> &list, const Joined &joined, std::string_view hostName) {
  const auto found =
      std::ranges::find_if(list, [&](const Recent &r) { return CameBy(r, joined, hostName); });
  return found == list.end() ? nullptr : &*found;
}
} // namespace

std::string PinOf(const std::vector<Recent> &list, const Joined &joined) {
  if (!joined.joinCode.empty())
    return {};
  const auto found =
      std::ranges::find_if(list, [&](const Recent &r) { return CameBy(r, joined, {}); });
  return found == list.end() ? std::string{} : found->sealKey;
}

bool NoteSealKey(std::vector<Recent> &list, const Joined &joined, std::string_view hostName,
                 std::string key) {
  auto *entry = EntryOf(list, joined, hostName);
  if (!entry || !LowerHex(key, 64))
    return false;
  entry->sealKey = std::move(key);
  return true;
}

bool ForgetSealKey(std::vector<Recent> &list, std::string_view key) {
  bool forgot = false;
  for (auto &recent : list)
    if (KeyOf(recent) == key && !recent.sealKey.empty()) {
      recent.sealKey.clear();
      forgot = true;
    }
  return forgot;
}
} // namespace tandem::hosts
