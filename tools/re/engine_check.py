"""Every startup check of plugin/src/engine, run against the game's exe on disk.

    tools/re/run tools/re/engine_check.py            # .cache/re: the exe, its address list, rtti.json
    tools/re/run tools/re/engine_check.py --list     # each check and what it read
    python3 tools/re/engine_check.py --parse         # no exe: every constant is understood

The plugin compares the game's code with bytes, digests, class sizes and
property offsets written in its sources, and turns a feature off where one
differs. A typo in any of them is a feature off in game. This reads the same
constants out of the sources and does each comparison on the exe, the address
list and the RTTI dump, so a wrong byte is known before a game starts.

What it understands (docs/architecture/engine-access.md, "The offline check"):
byte arrays compared by Matches/Same/CodeIs, digests (DigestIs, Code tables),
hex tables (Bytes/Code), the partner riders' sites, call and jump targets,
ClassSizeIs and PropertyAt, and every hash given to Find, FindAddress or
Resolve. A byte array, hex string or digest of plugin/src/engine that no
check of this file consumed fails it: a new kind of check gets its reader
here.
"""

import json
import re
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ENGINE = ROOT / "plugin" / "src" / "engine"
CACHE = ROOT / ".cache" / "re"
IMAGE = 0x140000000

# ---------------------------------------------------------------- sources


def strip_comments(text: str) -> str:
    """Comments blanked (newlines kept), string literals left as they are."""
    out, i, n = [], 0, len(text)
    while i < n:
        c = text[i]
        if c == '"':
            j = i + 1
            while j < n and text[j] != '"':
                j += 2 if text[j] == "\\" else 1
            out.append(text[i : j + 1])
            i = j + 1
        elif c == "'" and i + 2 < n and (text[i + 2] == "'" or text[i + 1] == "\\"):
            j = text.index("'", i + 2)
            out.append(text[i : j + 1])
            i = j + 1
        elif text.startswith("//", i):
            j = text.find("\n", i)
            i = n if j < 0 else j
        elif text.startswith("/*", i):
            j = text.find("*/", i)
            out.append("\n" * text[i:j].count("\n"))
            i = j + 2
        else:
            out.append(c)
            i += 1
    return "".join(out)


def split_top(text: str, sep: str = ",") -> list[str]:
    """`text` split at `sep` outside brackets and strings."""
    parts, depth, start, i, n = [], 0, 0, 0, len(text)
    while i < n:
        c = text[i]
        if c == '"':
            i += 1
            while text[i] != '"':
                i += 2 if text[i] == "\\" else 1
        elif c in "([{<" and not (c == "<" and not re.match(r"[\w:]", text[i - 1 : i] or " ")):
            depth += 1
        elif c in ")]}" or (c == ">" and depth and text[i - 1] != "-"):
            depth -= 1
        elif c == sep and depth == 0:
            parts.append(text[start:i].strip())
            start = i + 1
        i += 1
    parts.append(text[start:].strip())
    return parts


def braces(text: str):
    """A brace initializer as nested lists of expression strings."""
    text = text.strip()
    if not text.startswith("{"):
        return text
    assert text.endswith("}"), text[:60]
    inner = text[1:-1].strip()
    if not inner:
        return []
    parts, depth, start, i, n = [], 0, 0, 0, len(inner)
    while i < n:
        c = inner[i]
        if c == '"':
            i += 1
            while inner[i] != '"':
                i += 2 if inner[i] == "\\" else 1
        elif c in "({[":
            depth += 1
        elif c in ")}]":
            depth -= 1
        elif c == "," and depth == 0:
            parts.append(inner[start:i])
            start = i + 1
        i += 1
    if inner[start:].strip():
        parts.append(inner[start:])
    return [braces(p) for p in parts]


class Source:
    """One source file: its constants, struct layouts and function bodies."""

    def __init__(self, path: Path, shared: dict):
        self.path = path
        self.name = path.name
        self.text = strip_comments(path.read_text())
        self.structs: dict[str, list[str]] = {}
        self.consts: dict[str, object] = dict(shared)
        self.kinds: dict[str, str] = {}  # name -> bytes | table | scalar
        self.used: set[str] = set()
        self._structs()
        self._consts()

    def line(self, pos: int) -> int:
        return self.text.count("\n", 0, pos) + 1

    def _structs(self):
        for m in re.finditer(r"\bstruct\s+(?:alignas\(\d+\)\s+)?(\w+)\s*\{([^{}]*)\};", self.text):
            fields = []
            for decl in m.group(2).split(";"):
                decl = decl.split("=")[0].strip()
                if not decl or "(" in decl or decl.startswith(("static", "using")):
                    continue
                fields.append(re.findall(r"\w+", decl)[-1])
            self.structs[m.group(1)] = fields

    def value(self, expr):
        """An initializer's value: int, str, or nested lists of them; None if
        it is not a constant this file can evaluate."""
        if isinstance(expr, list):
            return [self.value(e) for e in expr]
        e = expr.strip()
        if re.fullmatch(r'(?:L?"(?:[^"\\]|\\.)*"\s*)+', e):
            return "".join(re.findall(r'"((?:[^"\\]|\\.)*)"', e))
        e = re.sub(r"\b(0[xX][0-9A-Fa-f]+|\d+)(?:[uU]?[lL]{0,2}|[uU])\b", r"\1", e)
        e = re.sub(r"\bstd::size\((\w+)\)", r"len(\1)", e)
        e = re.sub(r"\bsizeof\s*\(?\s*(k\w+)\s*\)?", r"len(\1)", e)
        e = re.sub(r"\b(k\w+)\.size\(\)", r"len(\1)", e)
        e = re.sub(r"\bstatic_cast<[^>]+>", "", e)
        e = re.sub(r"\b(?:\w+::)+(k\w+)\b", r"\1", e)
        e = re.sub(r"\bsizeof rel\b", "4", e).replace("sizeof(void *)", "8")
        if not re.fullmatch(r"[\w\s+\-*/()<>|&~\[\]]*", e) or not e:
            return None
        e = re.sub(r"(?<!/)/(?!/)", "//", e)  # C++'s integer division
        try:
            v = eval(e, {"__builtins__": {}, "len": len}, self.consts)  # noqa: S307
        except Exception:
            return None
        return v if isinstance(v, (int, bytes, list, dict, str)) and not isinstance(v, bool) else None

    def _consts(self):
        # A declaration: `[static] const[expr] TYPE kName… ;` at brace depth 0
        # of its statement.
        for m in re.finditer(r"(?m)^[ \t]*(?:static\s+|inline\s+)*const(?:expr)?\s+", self.text):
            end, depth, i = None, 0, m.end()
            while i < len(self.text):
                c = self.text[i]
                if c == '"':
                    i += 1
                    while self.text[i] != '"':
                        i += 2 if self.text[i] == "\\" else 1
                elif c in "{(":
                    depth += 1
                elif c in "})":
                    depth -= 1
                elif c == ";" and depth == 0:
                    end = i
                    break
                i += 1
            if end is None:
                continue
            stmt = " ".join(self.text[m.end() : end].split())
            # The declared name: the first k… outside template arguments.
            first = next((k for k in re.finditer(r"(?<![:\w])k[A-Z]\w*", stmt)
                          if stmt.count("<", 0, k.start()) == stmt.count(">", 0, k.start())), None)
            if not first:
                continue
            ctype = stmt[: first.start()].strip()
            if not re.fullmatch(r"[\w:<>,\s*&]*", ctype):
                continue  # a function, or a local computed from constants
            for decl in split_top(stmt[first.start() :]):
                d = re.match(r"(k\w+)\s*(\[\w*\])?\s*(?:=\s*)?(.*)$", decl, re.S)
                if not d:
                    continue
                name, array, init = d.group(1), d.group(2), d.group(3).strip()
                self._declare(ctype, name, bool(array), init)

    def _declare(self, ctype: str, name: str, array: bool, init: str):
        elem = re.match(r"std::array<\s*([\w:]+)\s*,", ctype)
        base = (elem.group(1) if elem else ctype.replace("*", " ").split()[-1] if ctype else "").split("::")[-1]
        is_array = array or bool(elem)
        if not init:
            return
        tree = braces(init)
        if base == "uint8_t" and is_array:
            v = self.value(tree)
            if isinstance(v, list) and all(isinstance(x, int) for x in v):
                self.consts[name] = bytes(v)
                self.kinds[name] = "bytes"
            return
        if base in self.structs:
            fields = self.structs[base]
            if is_array:
                rows = tree
                if elem and len(rows) == 1 and isinstance(rows[0], list):
                    rows = rows[0]  # std::array's double braces
            else:
                rows = [tree]
            out = []
            for row in rows:
                if not isinstance(row, list):
                    return
                out.append({f: self.value(e) for f, e in zip(fields, row)})
                out[-1]["__raw"] = dict(zip(fields, row))
            self.consts[name] = out if is_array else out[0]
            self.kinds[name] = "table"
            self.structs.setdefault("__of_" + name, fields)
            return
        v = self.value(tree)
        if v is not None:
            self.consts[name] = v
            self.kinds[name] = "scalar"

    def functions(self):
        """(name, start, body) of each top-level function body (clang-format
        closes one with `}` at the first column, lambdas included in theirs)."""
        for m in re.finditer(r"(?m)^[^\s#}][^;{}]*?\b(\w+)\s*\([^;{}]*\)[^;{}]*\{[ \t]*$", self.text):
            end = re.compile(r"(?m)^\}").search(self.text, m.end())
            if end:
                yield m.group(1), m.end(), self.text[m.end() : end.start()]


def calls(body: str, name: str):
    """(position, arguments) of each call of `name` in `body`."""
    for m in re.finditer(r"(?<![\w.:>])" + re.escape(name) + r"\s*\(", body):
        depth, i = 1, m.end()
        while depth and i < len(body):
            c = body[i]
            if c == '"':
                i += 1
                while body[i] != '"':
                    i += 2 if body[i] == "\\" else 1
            elif c in "([{":
                depth += 1
            elif c in ")]}":
                depth -= 1
            i += 1
        yield m.start(), split_top(body[m.end() : i - 1])


def args_from(body: str, after_open: int) -> list[str]:
    """The arguments of the call whose `(` ends at `after_open`."""
    depth, i = 1, after_open
    while depth and i < len(body):
        c = body[i]
        if c == '"':
            i += 1
            while body[i] != '"':
                i += 2 if body[i] == "\\" else 1
        elif c in "([{":
            depth += 1
        elif c in ")]}":
            depth -= 1
        i += 1
    return split_top(body[after_open : i - 1])


# ------------------------------------------------------------------ game


class Game:
    def __init__(self, rtti: Path | None = None):
        import pefile

        exe = CACHE / "Cyberpunk2077.exe"
        self.data = exe.read_bytes()
        pe = pefile.PE(data=self.data, fast_load=True)
        self.sections = [
            (IMAGE + s.VirtualAddress, s.Misc_VirtualSize, s.PointerToRawData, s.SizeOfRawData,
             s.Name.rstrip(b"\0").decode())
            for s in pe.sections
        ]
        self.stamp = pe.FILE_HEADER.TimeDateStamp
        self.size = pe.OPTIONAL_HEADER.SizeOfImage
        self.hashes = self._library(CACHE / "cyberpunk2077_addresses.json")
        rtti = rtti or CACHE / "rtti.json"
        self.rtti = json.loads(rtti.read_text())["classes"] if rtti.exists() else None

    def _library(self, path: Path) -> dict[int, int]:
        cached = path.with_suffix(".hashes.bin")
        try:
            usable = cached.stat().st_mtime >= path.stat().st_mtime
        except OSError:
            usable = False
        if usable:
            raw = cached.read_bytes()
            return {h: a for h, a in struct.iter_unpack("<IQ", raw)}
        out = {}
        for a in json.loads(path.read_text())["Addresses"]:
            sec, off = a["offset"].split(":")
            out[int(a["hash"])] = self.sections[int(sec, 16) - 1][0] + int(off, 16)
        try:
            cached.write_bytes(b"".join(struct.pack("<IQ", h, a) for h, a in out.items()))
        except OSError:
            pass  # a read-only cache: parsed again next time
        return out

    def read(self, va: int, n: int) -> bytes | None:
        for base, vsize, raw, rawsize, _ in self.sections:
            if base <= va < base + vsize:
                o = va - base
                data = self.data[raw + o : raw + min(o + n, rawsize)] if o < rawsize else b""
                return data + b"\0" * (min(n, vsize - o) - len(data)) if o + n <= vsize else None
        return None

    def section(self, va: int) -> str | None:
        for base, vsize, _, _, name in self.sections:
            if base <= va < base + vsize:
                return name
        return None

    def follow(self, va: int, most: int = 1) -> int:
        for _ in range(most):
            b = self.read(va, 5) if va else None
            if not b or b[0] != 0xE9:
                break
            va = va + 5 + struct.unpack("<i", b[1:])[0]
        return va

    def rel_target(self, at: int) -> int | None:
        """Where the rel32 of a 5-byte call or jump at `at` lands."""
        b = self.read(at, 5)
        return None if not b else at + 5 + struct.unpack("<i", b[1:])[0]

    def digest(self, at: int, size: int) -> int | None:
        b = self.read(at, size)
        if b is None:
            return None
        h = 0xCBF29CE484222325
        for c in b:
            h = ((h ^ c) * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
        return h


# ---------------------------------------------------------------- checks


class Run:
    def __init__(self, game: Game | None, verbose: bool):
        self.game = game
        self.verbose = verbose
        self.failures: list[str] = []
        self.count = {"code": 0, "layout": 0, "hash": 0}
        self.unread: list[str] = []

    def fail(self, src: Source, pos: int | None, text: str):
        where = f"{src.path.relative_to(ROOT)}" + (f":{src.line(pos)}" if pos is not None else "")
        self.failures.append(f"{where}: {text}")

    def ok(self, kind: str, src: Source, text: str):
        self.count[kind] += 1
        if self.verbose:
            print(f"  ok  {src.name}: {text}")

    # One comparison of bytes at an address.
    def same(self, src: Source, pos, what: str, at: int | None, expected: bytes, mask=()):
        if self.game is None:
            self.count["code"] += 1
            return
        if at is None:
            return self.fail(src, pos, f"{what}: no address")
        seen = self.game.read(at, len(expected))
        if seen is None or self.game.section(at) != ".text":
            return self.fail(src, pos, f"{what}: {at:#x} is not in the game's code")
        differ = [i for i in range(len(expected)) if seen[i] != expected[i] and i not in mask]
        if differ:
            i = differ[0]
            return self.fail(src, pos, f"{what}: differs at {at:#x} +{i:#x}: the exe has "
                             f"{seen[i:i + 16].hex()}, the source {expected[i:i + 16].hex()}")
        self.ok("code", src, f"{what}: {len(expected)} bytes at {at:#x}")

    def digest(self, src: Source, pos, what: str, at: int | None, size: int, expected: int):
        if self.game is None:
            self.count["code"] += 1
            return
        seen = self.game.digest(at, size) if at else None
        if seen is None:
            return self.fail(src, pos, f"{what}: no code at {at}")
        if seen != expected:
            return self.fail(src, pos, f"{what}: digest of {size:#x} bytes at {at:#x} is "
                             f"{seen:#018x}, the source says {expected:#018x}")
        self.ok("code", src, f"{what}: digest of {size:#x} bytes at {at:#x}")

    def lands(self, src: Source, pos, what: str, at: int | None, target: int | None, follow=True,
              opcode=None):
        if self.game is None:
            self.count["code"] += 1
            return
        if at is None or target is None:
            return self.fail(src, pos, f"{what}: no address")
        b = self.game.read(at, 1)
        if opcode is not None and (not b or b[0] != opcode):
            return self.fail(src, pos, f"{what}: {at:#x} is not opcode {opcode:#x}")
        seen = self.game.rel_target(at)
        if follow and seen is not None:
            seen = self.game.follow(seen, 4)
        if seen != target:
            return self.fail(src, pos, f"{what}: the call at {at:#x} lands at "
                             f"{seen:#x}, not {target:#x}")
        self.ok("code", src, f"{what}: {at:#x} lands at {target:#x}")


RESOLVE = re.compile(
    r"(?P<lhs>[\w.]+(?:\[\w+\])?)\s*=\s*(?:\[\]\s*\{\s*return\s+)?(?:reinterpret_cast<[^;=]*?>\(\s*)?"
    r"(?P<follow>Follow(?:Stub)?\(\s*)?(?P<fn>FindAddress|Find<[^;=]*?>|Resolve)\s*\("
)


def hash_of(src: Source, args: list[str]):
    return src.value(args[-1])


def scope_env(run: Run, src: Source, body: str, file_env: dict) -> dict:
    """The addresses a function's locals hold: name -> address (None when
    the list lacks the hash). Names starting with g_ are the file's."""
    env = dict(file_env)
    g = run.game
    for m in RESOLVE.finditer(body):
        args = args_from(body, m.end())
        h = hash_of(src, args)
        if not isinstance(h, int):
            continue
        at = None
        if g is not None:
            at = g.hashes.get(h)
            if at is not None and m.group("follow"):
                at = g.follow(at, 4 if "guards" in src.name or "Stub" in m.group("follow") else 1)
        else:
            at = 0
        env[m.group("lhs")] = at
    # Aliases: `x = Follow(y)`, `x = reinterpret_cast<std::uintptr_t>(g_y)`.
    for _ in range(2):
        for m in re.finditer(r"([\w.]+)\s*=\s*(Follow\(|reinterpret_cast<std::uintptr_t>\()\s*([\w.]+)\s*\)", body):
            if m.group(3) in env and m.group(1) not in env:
                at = env[m.group(3)]
                if g is not None and at and m.group(2).startswith("Follow"):
                    at = g.follow(at, 4 if "guards" in src.name else 1)
                env[m.group(1)] = at
    return env


def address(src: Source, env: dict, expr: str) -> int | None:
    """An address expression of locals and constants."""
    e = re.sub(r"\b(k\w+)\.size\(\)", r"len(\1)", expr)
    e = re.sub(r"\bsizeof\s*\(?\s*(k\w+)\s*\)?", r"len(\1)", e)
    e = e.replace("sizeof rel", "4")
    names = set(re.findall(r"[A-Za-z_][\w.]*", re.sub(r"\b0[xX][0-9A-Fa-f]+", "0", e))) - {"len"}
    scope = {"len": len}
    for n in names:
        if n in env:
            if env[n] is None:
                return None
            scope[n.replace(".", "_")] = env[n]
            e = re.sub(r"\b" + re.escape(n) + r"\b", n.replace(".", "_"), e)
        elif n in src.consts:
            scope[n] = src.consts[n]
        else:
            raise KeyError(n)
    return eval(e, {"__builtins__": {}}, scope)  # noqa: S307


def follows(src: Source, fn: str) -> bool:
    """Whether the file's table reader `fn` goes past a jump stub."""
    for name, _, body in src.functions():
        if name == fn:
            return bool(re.search(r"Follow\(\s*(FindAddress|Resolve)", body))
    return False


def check_tables(run: Run, src: Source):
    """Tables of measured code: by digest ({hash,size,digest}), by hex
    ({hash,offset,bytes|hex}), the riders' sites."""
    g = run.game
    for name, kind in list(src.kinds.items()):
        if kind != "table":
            continue
        rows = src.consts[name]
        rows = rows if isinstance(rows, list) else [rows]
        fields = set(rows[0]) - {"__raw"}
        pos = src.text.find(name)
        if {"hash", "size", "digest"} <= fields:
            reader = "Measured"
            for r in rows:
                at = None if g is None else g.hashes.get(r["hash"])
                if g is not None and at is None:
                    run.fail(src, pos, f"{r['what']}: hash {r['hash']} is not in the address list")
                    continue
                if g is not None and follows(src, reader):
                    at = g.follow(at)
                run.digest(src, pos, f"{name}: {r['what']}", at, r["size"], r["digest"])
            src.used.add(name)
        elif {"hash", "offset"} <= fields and fields & {"bytes", "hex"}:
            key = "bytes" if "bytes" in fields else "hex"
            reader = "CodeMatches" if key == "bytes" else "Same"
            for r in rows:
                try:
                    expected = bytes.fromhex(r[key])
                except (ValueError, TypeError):
                    run.fail(src, pos, f"{name}: {r['what']}: not hex: {r[key]!r}")
                    continue
                at = None if g is None else g.hashes.get(r["hash"])
                if g is not None and at is None:
                    run.fail(src, pos, f"{r['what']}: hash {r['hash']} is not in the address list")
                    continue
                if g is not None and follows(src, reader):
                    at = g.follow(at)
                run.same(src, pos, f"{name}: {r['what']} +{r['offset']:#x}",
                         None if at is None else at + r["offset"], expected)
            src.used.add(name)
        elif {"hash", "window", "pattern", "measured"} <= fields:
            # Offsets derived from the code at startup (tandem/codescan.hpp):
            # the pattern found in the window, every match the same value,
            # that value the one measured.
            for r in rows:
                what = f"{name}: {r['what']}"
                if g is None:
                    run.count["code"] += 1
                    continue
                at = g.hashes.get(r["hash"])
                if at is None:
                    run.fail(src, pos, f"{r['what']}: hash {r['hash']} is not in the address list")
                    continue
                at = g.follow(at, 4) if follows(src, "DeriveOne") else at
                values = derive(g.read(at, r["window"]) or b"", r["pattern"])
                if not values:
                    run.fail(src, pos, f"{what}: {r['pattern']} not in the first {r['window']:#x} bytes at {at:#x}")
                elif len(set(values)) > 1:
                    run.fail(src, pos, f"{what}: {r['pattern']} read two ways: {sorted(set(map(hex, values)))}")
                elif values[0] != r["measured"]:
                    run.fail(src, pos, f"{what}: derived {values[0]:#x}, the source measured {r['measured']:#x}")
                else:
                    run.ok("code", src, f"{what}: {values[0]:#x} derived at {at:#x}")
            src.used.add(name)
        elif {"function", "at", "taken", "from", "to", "digest", "targets"} <= fields:
            check_sites(run, src, name, rows, pos)
            src.used.add(name)
        elif {"rva", "start", "lands", "slot"} <= fields:
            check_physx(run, src, name, rows, pos)
            src.used.add(name)


def derive(code: bytes, pattern: str) -> list[int]:
    """tandem/codescan.hpp's FindAll: each match's `??` bytes, little-endian."""
    toks = [pattern.replace(" ", "")[i:i + 2] for i in range(0, len(pattern.replace(" ", "")), 2)]
    out = []
    for o in range(len(code) - len(toks) + 1):
        if all(t == "??" or code[o + i] == int(t, 16) for i, t in enumerate(toks)):
            out.append(int.from_bytes(bytes(code[o + i] for i, t in enumerate(toks) if t == "??"), "little"))
    return out


def check_sites(run: Run, src: Source, name: str, rows: list, pos: int):
    """riders.cpp's copies of the places' read: the code by digest, the
    hook's place on an instruction boundary, `taken` whole instructions of at
    least a jump's five bytes, every target inside the checked function."""
    g = run.game
    for i, r in enumerate(rows):
        what = f"{name}[{i}]"
        if g is None:
            run.count["code"] += 1
            continue
        fn = g.hashes.get(r["function"])
        if fn is None:
            run.fail(src, pos, f"{what}: hash {r['function']} is not in the address list")
            continue
        fn = g.follow(fn)
        run.digest(src, pos, what, fn + r["from"], r["to"] - r["from"], r["digest"])
        import capstone

        md = capstone.Cs(capstone.CS_ARCH_X86, capstone.CS_MODE_64)
        # Instruction boundaries from the checked stretch's start.
        code = g.read(fn + r["from"], r["to"] - r["from"] + 16)
        starts, taken, at = set(), 0, r["at"]
        for ins in md.disasm(code, fn + r["from"]):
            starts.add(ins.address - fn)
        if at not in starts and r["from"] != 0:
            run.fail(src, pos, f"{what}: +{at:#x} is not an instruction's start")
            continue
        for ins in md.disasm(g.read(fn + at, 32), fn + at):
            taken += ins.size
            if taken >= 5:
                break
        if taken != r["taken"]:
            run.fail(src, pos, f"{what}: a jump at +{at:#x} takes {taken} bytes of whole "
                     f"instructions, the source says {r['taken']}")
            continue
        run.ok("code", src, f"{what}: hook at {fn + at:#x} takes {taken} bytes")


def check_physx(run: Run, src: Source, name: str, rows: list, pos: int):
    """forceguard.cpp's methods of PhysX3_x64.dll, when the DLL is in the cache."""
    dll = CACHE / "PhysX3_x64.dll"
    if run.game is None or not dll.exists():
        for r in rows:
            for n in re.findall(r"k\w+", r["__raw"]["start"]):
                src.used.add(n)
        if run.game is not None:
            run.unread.append(f"{src.name}: {name} (no {dll.name} in .cache/re)")
        return
    import pefile

    pe = pefile.PE(str(dll))
    vtable = src.consts["kVtable"]
    for r in rows:
        start = src.consts[r["__raw"]["start"].strip()]
        src.used.add(r["__raw"]["start"].strip())
        slot = struct.unpack("<Q", pe.get_data(vtable + r["slot"], 8))[0] - pe.OPTIONAL_HEADER.ImageBase
        seen = pe.get_data(r["rva"], len(start) + 4)
        what = f"{name}: {r['name']}"
        if slot != r["rva"]:
            run.fail(src, pos, f"{what}: the vtable's slot +{r['slot']:#x} is RVA {slot:#x}")
        elif seen[: len(start)] != start:
            run.fail(src, pos, f"{what}: differs: {seen[:len(start)].hex()}")
        elif r["lands"] and r["rva"] + len(start) + 4 + struct.unpack("<i", seen[len(start):])[0] != r["lands"]:
            run.fail(src, pos, f"{what}: its call lands elsewhere than RVA {r['lands']:#x}")
        else:
            run.ok("code", src, what)


def check_calls(run: Run, src: Source, file_env: dict):
    """Byte comparisons and digests written as calls, function by function."""
    g = run.game
    for fname, start, body in src.functions():
        env = None

        def addr(expr, pos):
            nonlocal env
            if env is None:
                env = scope_env(run, src, body, file_env)
            try:
                return address(src, env, expr), True
            except Exception as e:  # an expression this reader does not know
                if (src.name, fname) in BY_HAND:
                    return None, False  # read by special() below
                run.fail(src, start + pos, f"{fname}: cannot read the address `{expr}` ({e!r})")
                return None, False

        for fn, shape in (("Matches", 4), ("Same", 3)):
            for pos, args in calls(body, fn):
                if len(args) != shape or args[-1] not in src.consts:
                    continue  # the helper's own definition, or a table's reader
                if src.kinds.get(args[-1]) != "bytes":
                    continue
                at, known = addr(args[-2], pos)
                if known:
                    run.same(src, start + pos, f"{fname}: {args[-3]}", at, src.consts[args[-1]])
                src.used.add(args[-1])
        for pos, args in calls(body, "CodeIs"):
            m = re.fullmatch(r"(k\w+)\.data\(\)", args[1]) if len(args) == 3 else None
            if not m:
                continue
            at, known = addr(args[0], pos)
            if known:
                run.same(src, start + pos, f"{fname}: {m.group(1)}", at, src.consts[m.group(1)])
            src.used.add(m.group(1))
        for pos, args in calls(body, "DigestIs"):
            if len(args) != 5 or not isinstance(src.value(args[4]), int):
                continue
            at, known = addr(args[2], pos)
            if known:
                run.digest(src, start + pos, f"{fname}: {args[1]}", at, src.value(args[3]),
                           src.value(args[4]))
            for n in re.findall(r"k\w+", args[3] + " " + args[4]):
                src.used.add(n)
        # memcmp(reinterpret_cast<const void *>(ADDRESS), kBytes, sizeof(kBytes))
        for pos, args in calls(body, "std::memcmp"):
            m = re.fullmatch(r"reinterpret_cast<const void \*>\((.*)\)", args[0], re.S)
            if not m or args[1] not in src.consts or src.kinds.get(args[1]) != "bytes":
                continue
            at, known = addr(m.group(1), pos)
            if known:
                run.same(src, start + pos, f"{fname}: {args[1]}", at, src.consts[args[1]])
            src.used.add(args[1])
        # A call or jump that must land on a function: `Follow(CallTarget(X)) != y`,
        # `JumpTarget(X) != y`, and guards.cpp's `lands(kAt) != setter`.
        lam = re.search(r"lands = \[&\]\(std::size_t at\) \{ return Follow\(CallTarget\((\w+) \+ at\)\); \}", body)
        targets = []
        for m in re.finditer(r"(Follow\()?(CallTarget|JumpTarget)\(", body):
            pos = m.start()
            _, args = next(calls(body[m.start(2) :], m.group(2)))
            rest = body[m.start(2) :]
            close = rest.index("(") + 1 + len(body[m.start(2) + rest.index("(") + 1 :].split(args[0], 1)[0]) + len(args[0])
            tail = rest[close:].lstrip(") \n")
            t = re.match(r"!=\s*([\w.]+)", tail)
            if t and "std::memcpy" not in args[0]:
                targets.append((pos, args[0], t.group(1), bool(m.group(1)), m.group(2)))
        if lam:
            for m in re.finditer(r"lands\((k\w+)\)\s*!=\s*(\w+)", body):
                targets.append((m.start(), f"{lam.group(1)} + {m.group(1)}", m.group(2), True, "CallTarget"))
        for pos, expr, target, follow, kind in targets:
            if kind == "CallTarget" and fname == "CallTarget":
                continue
            at, known = addr(expr, pos)
            to, known2 = addr(target, pos)
            if known and known2:
                run.lands(src, start + pos, f"{fname}: `{expr}` lands on {target}", at, to, follow)
            for n in re.findall(r"k\w+", expr):
                src.used.add(n)
        special(run, src, fname, start, body, addr)


# Functions whose checks special() reads by hand (their loops and locals).
BY_HAND = {("guards.cpp", "InstallTargetingGuard"), ("crowd.cpp", "MarkMeasured")}


def special(run: Run, src: Source, fname: str, start: int, body: str, addr):
    """The checks written by hand in one function each."""
    g = run.game
    key = (src.name, fname)
    if key == ("guards.cpp", "InstallCrashGuards"):
        # The job's call (its rel32 right after kCall) goes to the update.
        at, _ = addr("job + kCallAt + kCall.size() - 1", 0)
        to, _ = addr("update", 0)
        run.lands(src, start, "the transform job's call lands on the update", at, to, follow=False)
    elif key == ("guards.cpp", "InstallTargetingGuard"):
        # Each of kControlSetterCalls: the bytes, then its call (+3) to the setter.
        for off in src.consts["kControlSetterCalls"]:
            at, _ = addr(f"control + {off}", 0)
            to, _ = addr("setter", 0)
            run.same(src, start, f"the control's call of the helper's setter +{off:#x}", at,
                     src.consts["kControlSetterCall"])
            run.lands(src, start, f"the control's call +{off:#x} lands on the setter",
                      None if at is None else at + 3, to)
        src.used.update({"kControlSetterCalls", "kControlSetterCall"})
    elif key == ("crowd.cpp", "MarkMeasured"):
        at, _ = addr("at + kMarkAt + kMarkHead.size()", 0)
        lock = None if g is None else g.follow(g.hashes.get(src.consts["kLock"]["hash"], 0))
        run.lands(src, start, "RegisterEntity's drop mark calls the spin lock", at, lock,
                  follow=False, opcode=0xE8)
        tail, _ = addr("at + kMarkAt + kMarkHead.size() + 5", 0)
        run.same(src, start, "RegisterEntity's drop mark (tail)", tail, src.consts["kMarkTail"])
        head, _ = addr("at + kMarkAt", 0)
        run.same(src, start, "RegisterEntity's drop mark (head)", head, src.consts["kMarkHead"])
        src.used.update({"kMarkHead", "kMarkTail"})
    elif key == ("ragdoll.cpp", "Get") or (src.name == "ragdoll.cpp" and "read + 0x17" in body):
        at, _ = addr("read + 0x17", 0)
        to, _ = addr("lookup", 0)
        run.lands(src, start, "the bodies' read calls the physics lookup", at, to, opcode=0xE8)
    elif key == ("workspots.cpp", "LookupCodeIs"):
        code, call = src.consts["kLookupCode"], src.consts["kLookupCall"]
        fn = None if g is None else g.follow(g.hashes.get(src.consts["kIsActorInWorkspot"], 0), 4)
        run.same(src, start, "IsActorInWorkspot's lookup", fn, code, mask=range(call, call + 4))
        src.used.add("kLookupCode")
    elif key == ("scenetest.cpp", "ReleaseOf"):
        pattern, scan = src.consts["kReleaseCall"], src.consts["kReleaseScan"]
        src.used.add("kReleaseCall")
        if g is None:
            run.count["code"] += 1
            return
        dtor = g.follow(g.hashes.get(src.consts["kParamsDtor"], 0), 4)
        code = g.read(dtor, scan) or b""
        i = code.find(pattern, 0, scan - 4)
        target = g.rel_target(dtor + i + len(pattern) - 1) if i >= 0 else None
        if target is None or g.section(target) != ".text":
            run.fail(src, start, f"the scene params' destructor ({dtor:#x}) has no "
                     f"`{pattern.hex()}` call in its first {scan:#x} bytes")
        else:
            run.ok("code", src, f"the handle release: {target:#x}, called at {dtor + i + 4:#x}")


def check_layouts(run: Run, src: Source):
    """ClassSizeIs and PropertyAt against the RTTI dump."""
    g = run.game
    classes = g.rtti if g is not None else None
    for fname, start, body in src.functions():
        for fn in ("ClassSizeIs", "PropertyAt"):
            for pos, args in calls(body, fn):
                if fname == fn:
                    continue
                values = [src.value(a) for a in args[1:]]
                if any(v is None for v in values):
                    # A loop over a table of classes (`cls.name, cls.size`).
                    m = [re.fullmatch(r"(\w+)\.(\w+)", a) for a in args[1:]]
                    loop = re.search(r"for \(const auto &(\w+) : (k\w+)\)", body)
                    if all(m) and loop and m[0].group(1) == loop.group(1):
                        for row in src.consts[loop.group(2)]:
                            layout(run, src, start + pos, fn, [row[x.group(2)] for x in m], classes)
                    elif "sizeof(" in args[-1]:
                        run.unread.append(f"{src.name}:{src.line(start + pos)}: {fn}({', '.join(args[1:])}) "
                                          f"(a C++ type's size)")
                    else:
                        run.fail(src, start + pos, f"{fn}: cannot read `{', '.join(args[1:])}`")
                    continue
                layout(run, src, start + pos, fn, values, classes)


def layout(run: Run, src: Source, pos: int, fn: str, values: list, classes):
    if classes is None:
        run.count["layout"] += 1
        return
    cls = classes.get(values[0])
    if cls is None:
        return run.fail(src, pos, f"{fn}: no class {values[0]} in the RTTI dump")
    if fn == "ClassSizeIs":
        if cls["size"] != values[1]:
            return run.fail(src, pos, f"{values[0]} is {cls['size']:#x} bytes, the source says {values[1]:#x}")
        return run.ok("layout", src, f"{values[0]} is {values[1]:#x} bytes")
    name = values[0]
    while name:
        for p in classes[name]["props"]:
            if p["name"] == values[1]:
                if p["offset"] != values[2]:
                    return run.fail(src, pos, f"{values[0]}.{values[1]} is at {p['offset']:#x}, "
                                    f"the source says {values[2]:#x}")
                return run.ok("layout", src, f"{values[0]}.{values[1]} at {values[2]:#x}")
        name = classes[name]["parent"]
    run.fail(src, pos, f"{values[0]} has no property {values[1]} in the RTTI dump")


# Vtable slots the plugin compares with a function at run time, on an object
# it meets in game: (file, RTTI class, slot's byte offset, hash, how). Both
# expressions are of the file's constants. `how`: "is" the slot holds the
# list's address itself, "reaches" the slot or the address may be a jump stub
# to the other. A class of None: the vtable is not RTTI's (any pointer to the
# function in the exe's read-only data).
SLOTS = [
    ("guards.cpp", "gamePopulationSystem", "kRemoveEntitySlot", "kRemoveEntity", "reaches"),
    ("guards.cpp", "gameEntityStubSystem", "kFindStubSlot", "kFindStub", "reaches"),
    ("ragdoll.cpp", "entRagdollComponent", "kApplySlot", "kApplyState", "is"),
    ("scenetest.cpp", "scnSceneSystem", "kCreateSlot", "kCreate", "reaches"),
    ("scenetest.cpp", "scnSceneSystem", "kRequestSlot", "kRequest", "reaches"),
    ("worldstate.cpp", "questWorldStateSystem", "kSetNodeSlot * 8", "kSetNode", "is"),
    ("worldstate.cpp", "questWorldStateSystem", "kSetVariantsSlot * 8", "kSetVariants", "is"),
    ("communities.cpp", "gameCommunitySystem", "kCommunityOnSlot", "kCommunityOn", "is"),
    ("communities.cpp", "gameCommunitySystem", "kCommunityOffSlot", "kCommunityOff", "is"),
    ("communities.cpp", "gameCommunitySystem", "kCommunityPhaseSlot", "kCommunityPhase", "is"),
    ("communities.cpp", "gameCommunitySystem", "kSpawnerOffSlot", "kSpawnerOff", "is"),
    ("quests.cpp", "questPhaseInstance", "kExecutePathSlot * 8", "kPhaseExecutePath", "is"),
    ("quests.cpp", None, "kExecutePathSlot * 8", "kRootExecutePath", "is"),
    # The scene node hook's function (hooked by hash, its bytes compared): scnQuestNode's own.
    ("quests.cpp", "scnQuestNode", "kSceneQuestNodeSlot * 8", "kSceneQuestNode", "is"),
    ("nodeprops.cpp", None, "2 * 8", "kHitHash", "is"),  # the listener at +kListener, not RTTI's
]


def slot_is(run: Run, src: Source, cls: str | None, offset: int, h: int, how: str, what: str):
    g = run.game
    if g is None or g.rtti is None:
        run.count["layout"] += 1
        return
    at = g.hashes.get(h)
    if at is None:
        return run.fail(src, None, f"{what}: hash {h} is not in the address list")
    wanted = {at} | ({g.follow(at, 4)} if how == "reaches" else set())
    if cls is None:
        raw = struct.pack("<Q", at)
        found = any(g.data[r : r + sz].find(raw) >= 0 for _, _, r, sz, name in g.sections if name == ".rdata")
        if not found:
            return run.fail(src, None, f"{what}: no vtable of the exe holds {at:#x}")
        return run.ok("layout", src, f"{what}: a vtable holds {at:#x}")
    if cls not in g.rtti or not g.rtti[cls].get("vtables"):
        return run.fail(src, None, f"{what}: no vtable of {cls} in the RTTI dump")
    seen = []
    for vtable in g.rtti[cls]["vtables"]:
        raw = g.read(vtable + offset, 8)
        slot = struct.unpack("<Q", raw)[0] if raw else 0
        seen.append(slot)
        if slot in wanted or (how == "reaches" and g.follow(slot, 4) in wanted):
            return run.ok("layout", src, f"{what}: {cls}'s vtable {vtable:#x} +{offset:#x} holds {slot:#x}")
    run.fail(src, None, f"{what}: {cls}'s slot +{offset:#x} holds {', '.join(f'{s:#x}' for s in seen)}, "
             f"the hash {h} is {at:#x}")


def check_slots(run: Run, src: Source):
    for name, cls, offset, h, how in SLOTS:
        if name == src.name:
            slot_is(run, src, cls, src.value(offset), src.value(h), how, f"{offset} is {h}")
    if src.name == "look.cpp":
        # g_slots (not const: its addresses are filled in): {offset, hash, …}.
        m = re.search(r"SlotCheck g_slots\[\] = (\{.*?\n\});", src.text, re.S)
        rows = braces(m.group(1)) if m else []
        if len(rows) < 4:
            run.fail(src, None, "g_slots: not read")
        for row in rows:
            slot_is(run, src, "gameuiCharacterCustomizationState", src.value(row[0]), src.value(row[1]),
                    "is", f"g_slots {row[0].strip()}")
    if src.name in ("worldstate.cpp", "communities.cpp"):
        g = run.game
        cls = "questWorldStateSystem" if src.name == "worldstate.cpp" else "gameCommunitySystem"
        if g is not None and g.rtti is not None:
            at = g.hashes.get(src.consts["kVtable"])
            if at not in g.rtti[cls]["vtables"]:
                run.fail(src, None, f"kVtable is {at}, not {cls}'s vtable")
            else:
                run.ok("layout", src, f"kVtable is {cls}'s vtable {at:#x}")
    if src.name == "nodeprops.cpp":
        # Each class's own attach and detach in its vtable (+0x168, +0x170).
        slot = src.consts["kAttachSlot"] * 8
        for row in src.consts["kClasses"]:
            slot_is(run, src, row["name"], slot, row["attachHash"], "reaches", f"{row['name']}'s attach")
            slot_is(run, src, row["name"], slot + 8, row["detachHash"], "reaches", f"{row['name']}'s detach")
        # The body filter's read and write: the natives' calls (ShapeWriteChecked, FiltersChecked).
        def fn(code, g=run.game):
            return None if g is None else g.follow(g.hashes.get(src.consts[code]["hash"], 0), 4)

        for native, calls in (("kIsQueryable", (("kQueuedCall", "kQueued"), ("kReadCall", "kPropertyRead"))),
                              ("kSetFilter", (("kBeginCall", "kWriteBegin"), ("kWriteCall", "kPropertyWrite"),
                                              ("kCommitCall", "kWriteCommit")))):
            at = fn(native)
            for call, target in calls:
                run.lands(src, None, f"{src.consts[native]['what']}'s call +{src.consts[call]:#x}",
                          None if at is None else at + src.consts[call], fn(target), opcode=0xE8)


def check_hashes(run: Run, src: Source):
    """Every hash given to Find, FindAddress or Resolve is in the address list;
    one that is called or hooked is code."""
    g = run.game
    seen = set()
    for fname, start, body in src.functions():
        for fn in ("FindAddress", "Find", "Resolve"):
            pattern = fn if fn != "Find" else "Find<"
            for m in re.finditer(r"(?<![\w.:])" + re.escape(pattern), body):
                if fn == "Find":
                    close = body.index(">(", m.end())
                    inner = body[close + 1 :]
                    args = next(calls("F" + inner, "F"))[1]
                else:
                    try:
                        args = next(calls(body[m.start() :], fn))[1]
                    except StopIteration:
                        continue
                if fname in ("FindAddress", "Resolve") or not args or not args[-1]:
                    continue
                h = src.value(args[-1])
                if isinstance(h, int):
                    seen.add((h, args[-1]))
    # Tables' hashes.
    for name, kind in src.kinds.items():
        if kind == "table":
            rows = src.consts[name]
            for r in rows if isinstance(rows, list) else [rows]:
                for f in ("hash", "function", "attachHash", "detachHash"):
                    if isinstance(r.get(f), int):
                        seen.add((r[f], f"{name}.{f}"))
    for h, expr in sorted(seen):
        if g is None:
            run.count["hash"] += 1
        elif h not in g.hashes:
            run.fail(src, None, f"hash {h} ({expr}) is not in the address list")
        else:
            run.ok("hash", src, f"{expr} = {h}: {g.hashes[h]:#x} ({g.section(g.hashes[h])})")
    return {h for h, _ in seen}


def check_all(game: "Game | None", verbose: bool = False, run_class=None) -> tuple["Run", set]:
    """Every check of plugin/src/engine against `game` (None: the sources only)."""
    run = (run_class or Run)(game, verbose)

    shared: dict = {}
    for header in sorted(ENGINE.glob("*.hpp")):
        shared.update({k: v for k, v in Source(header, {}).consts.items()})
    sources = [Source(p, shared) for p in sorted(ENGINE.glob("*.cpp"))]
    hashes = set()
    for src in sources:
        # The file's own addresses: g_x = Find<…>(…), set in one function and
        # read in another.
        file_env = {}
        for _, _, body in src.functions():
            for name, at in scope_env(run, src, body, {}).items():
                if name.startswith("g_"):
                    file_env[name] = at
        check_tables(run, src)
        check_calls(run, src, file_env)
        check_layouts(run, src)
        check_slots(run, src)
        hashes |= check_hashes(run, src)
        for name, kind in src.kinds.items():
            if name in src.used or name in shared:
                continue
            if kind == "bytes" and len(src.consts[name]) > 1:
                run.fail(src, src.text.find(name), f"the bytes {name} are compared by no check this "
                         f"tool reads: add its reader to tools/re/engine_check.py")
            elif kind == "scalar" and re.search(r"Digest", name):
                run.fail(src, src.text.find(name), f"the digest {name} is read by no check of this tool")
            elif kind == "table" and any(isinstance(v, str) and re.fullmatch(r"(?:[0-9a-f]{2}){3,}", v)
                                         for r in (src.consts[name] if isinstance(src.consts[name], list)
                                                   else [src.consts[name]]) for v in r.values()):
                run.fail(src, src.text.find(name), f"the table {name} holds code no check of this tool reads")
    return run, hashes


def main():
    global CACHE
    if "--cache" in sys.argv:  # another game version's files (its exe, its address list)
        CACHE = Path(sys.argv[sys.argv.index("--cache") + 1]).resolve()
    parse_only = "--parse" in sys.argv
    verbose = "--list" in sys.argv
    exe = CACHE / "Cyberpunk2077.exe"
    game = None
    if not parse_only:
        if not exe.exists() or not (CACHE / "cyberpunk2077_addresses.json").exists():
            print(f"engine:check: no game executable in {CACHE} (tools/re/README.md): "
                  f"only the sources are read")
        else:
            try:
                game = Game()
            except ImportError:  # plain python3: no pefile
                print("engine:check: no pefile here (tools/re/run has it): only the sources are read")
    run, hashes = check_all(game, verbose)

    for line in run.failures:
        print("engine:check: " + line)
    for line in run.unread:
        print("engine:check: not checked: " + line)
    c = run.count
    against = "read from the sources (no exe)" if game is None else (
        f"as the exe's (built {game.stamp:#x})" if not run.failures else "compared")
    print(f"engine:check: {c['code']} code checks, {c['layout']} layout checks, {len(hashes)} hashes "
          f"{against}; {len(run.failures)} failed")
    return 1 if run.failures else 0


if __name__ == "__main__":
    sys.exit(main())
