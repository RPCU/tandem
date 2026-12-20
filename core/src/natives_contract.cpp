// The installed scripts' natives against the DLL's (tandem/natives_contract.hpp).
#include "tandem/natives_contract.hpp"

#include <algorithm>
#include <cctype>
#include <format>
#include <set>

namespace tandem::natives {
namespace {
std::string Strip(std::string_view text) {
  std::string out;
  for (const char c : text)
    if (!std::isspace(static_cast<unsigned char>(c)))
      out += c;
  return out;
}

// The text without comments (// to the line's end, /* */), strings kept.
std::string WithoutComments(std::string_view text) {
  std::string out;
  out.reserve(text.size());
  for (std::size_t i = 0; i < text.size(); ++i) {
    if (text[i] == '"') {
      const auto end = text.find('"', i + 1);
      const auto stop = end == std::string_view::npos ? text.size() : end + 1;
      out.append(text.substr(i, stop - i));
      i = stop - 1;
    } else if (text.substr(i, 2) == "//") {
      const auto end = text.find('\n', i);
      if (end == std::string_view::npos)
        break;
      i = end - 1;
    } else if (text.substr(i, 2) == "/*") {
      const auto end = text.find("*/", i + 2);
      if (end == std::string_view::npos)
        break;
      out += ' ';
      i = end + 1;
    } else {
      out += text[i];
    }
  }
  return out;
}

bool IsWord(char c) { return std::isalnum(static_cast<unsigned char>(c)) || c == '_'; }

// The word starting at `at` (after spaces), and where it ends.
std::string_view WordAt(std::string_view text, std::size_t &at) {
  while (at < text.size() && std::isspace(static_cast<unsigned char>(text[at])))
    ++at;
  const auto start = at;
  while (at < text.size() && IsWord(text[at]))
    ++at;
  return text.substr(start, at - start);
}

// Where `keyword` stands alone at or after `from`.
std::size_t Find(std::string_view text, std::string_view keyword, std::size_t from) {
  for (auto at = text.find(keyword, from); at != std::string_view::npos;
       at = text.find(keyword, at + 1)) {
    const bool before = at == 0 || !IsWord(text[at - 1]);
    const bool after = at + keyword.size() >= text.size() || !IsWord(text[at + keyword.size()]);
    if (before && after)
      return at;
  }
  return std::string_view::npos;
}

std::vector<std::string> SplitParams(std::string_view text) {
  std::vector<std::string> out;
  int depth = 0;
  std::string current;
  for (const char c : text) {
    depth += c == '<' ? 1 : c == '>' ? -1 : 0;
    if (c == ',' && depth == 0) {
      out.push_back(current);
      current.clear();
    } else {
      current += c;
    }
  }
  if (!Strip(current).empty())
    out.push_back(current);
  return out;
}
} // namespace

void Contract::Merge(const Contract &other) {
  funcs.insert(other.funcs.begin(), other.funcs.end());
  structs.insert(other.structs.begin(), other.structs.end());
}

std::string Normal(std::string_view reds) {
  auto type = Strip(reds);
  if ((type.starts_with("ref<") || type.starts_with("wref<")) && type.ends_with('>'))
    return "ref";
  if (type.starts_with("array<") && type.ends_with('>'))
    return "array<" + Normal(std::string_view(type).substr(6, type.size() - 7)) + ">";
  return type;
}

std::string RedsOfRtti(std::string_view rtti) {
  if (rtti.starts_with("array:")) {
    const auto inner = RedsOfRtti(rtti.substr(6));
    return inner.empty() ? std::string() : "array<" + inner + ">";
  }
  if (rtti.starts_with("handle:") || rtti.starts_with("whandle:"))
    return "ref";
  if (rtti == "entEntityID")
    return "EntityID";
  if (rtti == "redResourceReferenceScriptToken")
    return "ResRef";
  static const std::set<std::string_view> same{
      "Bool",   "Int8",    "Int16",   "Int32",      "Int64",   "Uint8",      "Uint16",
      "Uint32", "Uint64",  "Float",   "Double",     "String",  "CName",      "TweakDBID",
      "CRUID",  "NodeRef", "Vector4", "Quaternion", "Vector3", "EulerAngles"};
  if (same.contains(rtti) || rtti.starts_with("Tandem"))
    return std::string(rtti);
  return {};
}

Contract ParseReds(std::string_view source) {
  const auto text = WithoutComments(source);
  const std::string_view view(text);
  Contract out;
  // Each `native class` / `native struct` block, from its name to the
  // brace that closes it.
  for (std::size_t at = Find(view, "native", 0); at != std::string_view::npos;
       at = Find(view, "native", at + 1)) {
    auto cursor = at + 6;
    const auto kind = WordAt(view, cursor);
    if (kind != "class" && kind != "struct")
      continue;
    const auto name = std::string(WordAt(view, cursor));
    const auto open = view.find('{', cursor);
    if (name.empty() || open == std::string_view::npos)
      continue;
    int depth = 1;
    auto close = open + 1;
    for (; close < view.size() && depth > 0; ++close)
      depth += view[close] == '{' ? 1 : view[close] == '}' ? -1 : 0;
    const auto body = view.substr(open + 1, close - open - 2);
    if (kind == "struct") {
      auto &fields = out.structs[name];
      for (auto let = Find(body, "let", 0); let != std::string_view::npos;
           let = Find(body, "let", let + 1)) {
        auto c = let + 3;
        const auto field = WordAt(body, c);
        const auto colon = body.find(':', c);
        const auto semi = body.find(';', c);
        if (field.empty() || colon == std::string_view::npos || semi == std::string_view::npos ||
            colon > semi)
          continue;
        fields.push_back(std::string(field) + ":" +
                         Normal(body.substr(colon + 1, semi - colon - 1)));
      }
    } else {
      for (auto func = Find(body, "func", 0); func != std::string_view::npos;
           func = Find(body, "func", func + 1)) {
        // Only native ones: `native` before it on its line.
        const auto line = body.rfind('\n', func);
        const auto from = line == std::string_view::npos ? 0 : line + 1;
        if (Find(body.substr(from, func - from), "native", 0) == std::string_view::npos)
          continue;
        auto c = func + 4;
        const auto fname = WordAt(body, c);
        const auto lparen = body.find('(', c);
        const auto rparen = body.find(')', lparen);
        if (fname.empty() || lparen == std::string_view::npos || rparen == std::string_view::npos)
          continue;
        Signature signature;
        for (const auto &param : SplitParams(body.substr(lparen + 1, rparen - lparen - 1))) {
          const auto colon = param.find(':');
          signature.params.push_back(
              Normal(colon == std::string::npos ? param : param.substr(colon + 1)));
        }
        const auto end = body.find_first_of(";{\n", rparen);
        const auto rest = body.substr(rparen + 1, end - rparen - 1);
        if (const auto arrow = rest.find("->"); arrow != std::string_view::npos)
          signature.ret = Normal(rest.substr(arrow + 2));
        out.funcs[name + "." + std::string(fname)] = std::move(signature);
      }
    }
    at = close - 1;
  }
  return out;
}

std::vector<std::string> Compare(const Contract &scripts, const Contract &dll) {
  std::vector<std::string> out;
  const auto same = [](const std::string &script, const std::string &ours) {
    return ours.empty() || script == ours;
  };
  const auto join = [](const std::vector<std::string> &types) {
    std::string text;
    for (const auto &type : types)
      text += (text.empty() ? "" : ", ") + (type.empty() ? std::string("?") : type);
    return text;
  };
  for (const auto &[name, signature] : scripts.funcs) {
    const auto it = dll.funcs.find(name);
    if (it == dll.funcs.end()) {
      out.push_back(std::format("{}: in the scripts, not in the DLL", name));
      continue;
    }
    const auto &ours = it->second;
    bool match = signature.params.size() == ours.params.size() && same(signature.ret, ours.ret);
    for (std::size_t i = 0; match && i < ours.params.size(); ++i)
      match = same(signature.params[i], ours.params[i]);
    if (!match)
      out.push_back(std::format("{}: the scripts ({}) -> {}, the DLL ({}) -> {}", name,
                                join(signature.params), signature.ret, join(ours.params),
                                ours.ret.empty() ? "?" : ours.ret));
  }
  for (const auto &[name, signature] : dll.funcs)
    if (!scripts.funcs.contains(name))
      out.push_back(std::format("{}: in the DLL, not in the scripts", name));
  for (const auto &[name, fields] : scripts.structs) {
    const auto it = dll.structs.find(name);
    if (it == dll.structs.end()) {
      out.push_back(std::format("struct {}: in the scripts, not in the DLL", name));
      continue;
    }
    bool match = fields.size() == it->second.size();
    for (std::size_t i = 0; match && i < fields.size(); ++i) {
      // "name:" from the DLL: a type this check cannot name, the name alone.
      const auto &script = fields[i];
      const auto &ours = it->second[i];
      match = ours.ends_with(':') ? script.substr(0, script.find(':') + 1) == ours : script == ours;
    }
    if (!match)
      out.push_back(std::format("struct {}: its fields differ", name));
  }
  return out;
}
} // namespace tandem::natives
