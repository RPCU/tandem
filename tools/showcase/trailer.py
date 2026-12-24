#!/usr/bin/env python3
"""The 0.4.0 trailer: its bed, its stand-in clips and its edit, from
timeline.txt (tools/showcase/shots.txt). Run through trailer.sh, which
brings ffmpeg and the fonts from nixpkgs.

  trailer.py music OUT.wav          the bed, synthesised (ours: no sample)
  trailer.py placeholders DIR       a stand-in clip for each clip the
                                    timeline names, missing from DIR
  trailer.py edit [--clips DIR] [--placeholders DIR] [--out DIR]
                                    the trailer, with and without the bed
  trailer.py cuts                   the cut times, as the edit makes them

Standard library only.
"""

import array
import glob
import json
import math
import os
import random
import re
import shlex
import subprocess
import sys
import wave

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
RATE = 48000
W, H = 1920, 1080
# The clips are halved to their distinct pictures (30 a second): the edit at
# their rate repeats none (SHOWCASE_FPS=60 for the 0.4.0 clips).
FPS = int(os.environ.get("SHOWCASE_FPS", "30"))
CAPTION_TIME = 2.5  # a caption's time on screen, at most

# ---------------------------------------------------------------- timeline


class Shot:
    def __init__(self, kind, clips, ins, length):
        self.kind = kind  # shot | split | card | title
        self.clips = clips
        self.ins = ins
        self.length = length
        self.speeds = []  # (at, length, factor)
        self.flash = False
        self.dip = False
        self.text = ""  # (card, title) its line
        self.low = False
        self.gamma = 1.0
        self.music = 1.0
        self.game = 1.0
        self.caption = ""
        self.labels = []
        self.frames = [None, None]  # (split) a menu's band in each clip, framed and stacked (frame X X)
        self.halves = [None, None]  # (split, side by side) each half's left edge in its clip (halves X X)
        self.center = None  # (reel) the shot's crop centre, x in the 1920 px clip
        self.full = False  # (reel) the whole 9:16 screen, not the panel
        self.covers = []  # (x, y, w, h, text): HUD text under a plate, clip pixels
        self.start = 0.0
        self.zoom = None  # (x, y, factor): a part of the clip, enlarged (a sign to keep out)
        self.over = ""  # (shot, film) the title's line laid over its first 2.3 s
        self.noplate = False  # (shot) the quest text left bare: a player stands in front of it
        self.dissolve = 0.0  # (shot) seconds the previous shot's clip runs on under it
        self.join = ("cut", 0.0)  # (style) the transition into this shot: JOINS, its length
        self.snapout = False  # (style, split) the two screens part at its end
        self.tint = "yellow"  # (style) its title's colour: yellow | cyan | red

    def pieces(self):
        """(output start in the shot, output length, factor) pieces."""
        marks = []
        t = 0.0
        for at, length, factor in sorted(self.speeds):
            if at > t:
                marks.append((t, at - t, 1.0))
            marks.append((at, min(length, self.length - at), factor))
            t = at + length
        if t < self.length:
            marks.append((t, self.length - t, 1.0))
        return [m for m in marks if m[1] > 1e-6]

    def source_length(self):
        return sum(length * factor for _, length, factor in self.pieces())


OPTIONS = ("speed", "flash", "dip", "low", "gamma", "music", "game", "caption", "label", "frame", "center", "full", "cover",
           "dissolve", "noplate", "over", "zoom", "join", "snapout", "tint", "halves")
# The joins (style hud): each one's length, and how much of the shot before
# it the join's effect takes (glitch, noise: a hard cut, both sides of it
# torn; breach, whip: the shot before runs on under this one's start).
JOINS = {"cut": (0.0, 0.0), "glitch": (0.2, 0.13), "noise": (0.17, 0.1), "breach": (0.5, 0.0),
         "whipl": (0.3, 0.0), "whipr": (0.3, 0.0), "snap": (0.4, 0.0)}


def read_timeline(path):
    shots, settings = [], {"bpm": 120.0, "fade_in": 0.5, "fade_out": 1.0, "format": "film"}
    for number, line in enumerate(open(path, encoding="utf-8"), 1):
        line = line.split("#", 1)[0].strip() if not line.lstrip().startswith("#") else ""
        if not line:
            continue
        words = shlex.split(line)
        kind = words[0]
        try:
            if kind == "bpm":
                settings["bpm"] = float(words[1])
                continue
            if kind == "plate":  # on | off: the quest text's plate (PLATE)
                settings["plate"] = words[1]
                continue
            if kind == "style":  # plain (captions on a band) | hud (typed titles, the joins)
                settings["style"] = words[1]
                continue
            if kind == "format":  # film (16:9) | reel (9:16, a phone's)
                settings["format"] = words[1]
                continue
            if kind == "fade":
                settings["fade_" + words[1]] = float(words[2])
                continue
            if kind == "shot":
                shot, rest = Shot("shot", [words[1]], [float(words[2])], float(words[3])), words[4:]
            elif kind == "split":
                shot = Shot("split", words[1:3], [float(words[3]), float(words[4])], float(words[5]))
                rest = words[6:]
            elif kind in ("card", "title"):
                shot, rest = Shot(kind, [], [], float(words[1])), words[2:]
                if rest and rest[0] not in OPTIONS:
                    shot.text = rest.pop(0)
            else:
                raise ValueError("unknown line " + kind)
            while rest:
                option = rest.pop(0)
                if option == "speed":
                    shot.speeds.append((float(rest[0]), float(rest[1]), float(rest[2])))
                    rest = rest[3:]
                elif option == "flash":
                    shot.flash = True
                elif option == "dip":
                    shot.dip = True
                elif option == "low":
                    shot.low = True
                elif option == "gamma":
                    shot.gamma = float(rest.pop(0))
                elif option in ("music", "game"):
                    setattr(shot, option, float(rest.pop(0)))
                elif option == "caption":
                    shot.caption = rest.pop(0)
                elif option == "label":
                    shot.labels = [rest.pop(0), rest.pop(0)]
                elif option == "frame":
                    shot.frames = [int(rest.pop(0)), int(rest.pop(0))]
                elif option == "center":
                    shot.center = int(rest.pop(0))
                elif option == "zoom":  # zoom X Y F: from clip pixel X, Y, F times
                    shot.zoom = (int(rest[0]), int(rest[1]), float(rest[2]))
                    rest = rest[3:]
                elif option == "over":
                    shot.over = rest.pop(0)
                elif option == "noplate":
                    shot.noplate = True
                elif option == "dissolve":  # dissolve D: from the previous shot's clip, running on
                    shot.dissolve = float(rest.pop(0))
                elif option == "full":
                    shot.full = True
                elif option == "join":  # join KIND [D]: the transition into this shot (JOINS)
                    kind_ = rest.pop(0)
                    if kind_ not in JOINS:
                        raise ValueError("unknown join " + kind_)
                    length_ = JOINS[kind_][0]
                    if rest and re.fullmatch(r"[0-9.]+", rest[0]):
                        length_ = float(rest.pop(0))
                    shot.join = (kind_, length_)
                elif option == "halves":
                    shot.halves = [int(rest.pop(0)), int(rest.pop(0))]
                elif option == "snapout":
                    shot.snapout = True
                elif option == "tint":
                    shot.tint = rest.pop(0)
                elif option == "cover":  # cover X Y W H "TEXT": a HUD sign under a plate
                    shot.covers.append((int(rest[0]), int(rest[1]), int(rest[2]), int(rest[3]), rest[4]))
                    rest = rest[5:]
                else:
                    raise ValueError("unknown option " + option)
        except (IndexError, ValueError) as error:
            sys.exit(f"{path}:{number}: {error}")
        shots.append(shot)
    t = 0.0
    for shot in shots:
        shot.start = t
        t += shot.length
    return shots, settings, t


# ------------------------------------------------------------------- music


def music(shots, settings, total, out):
    """A 120 BPM bed in A minor: pad from the start, drums at the first
    cut, more at each section, a riser into the last shot, an impact on
    every cut, the pad's tail under the end card."""
    random.seed(4)
    n = int((total + 0.5) * RATE)
    left = array.array("f", bytes(4 * n))
    right = array.array("f", bytes(4 * n))
    beat = 60.0 / settings["bpm"]
    cuts = [s.start for s in shots[1:]]
    last = shots[-1].start if shots[-1].kind == "card" else total
    climax = shots[-2].start if len(shots) >= 2 and shots[-1].kind == "card" else total
    sections = sorted(cuts)

    def section(t):
        return sum(1 for c in sections if t >= c)

    def add(t0, samples, gain=1.0, pan=0.0):
        i0 = int(t0 * RATE)
        lg, rg = gain * math.sqrt((1 - pan) / 2), gain * math.sqrt((1 + pan) / 2)
        for k, v in enumerate(samples):
            i = i0 + k
            if 0 <= i < n:
                left[i] += v * lg
                right[i] += v * rg

    def kick():
        out, phase = [], 0.0
        for k in range(int(0.35 * RATE)):
            t = k / RATE
            f = 45 + 110 * math.exp(-t * 28)
            phase += 2 * math.pi * f / RATE
            out.append(math.sin(phase) * math.exp(-t * 9))
        return out

    def noise(length, decay, color=0.0):
        out, last_v = [], 0.0
        for k in range(int(length * RATE)):
            v = random.uniform(-1, 1)
            last_v = color * last_v + (1 - color) * v  # one pole: color 0 white
            out.append(last_v * math.exp(-k / RATE * decay))
        return out

    def hat():
        raw = noise(0.05, 70)
        return [raw[k] - (raw[k - 1] if k else 0.0) for k in range(len(raw))]  # high-passed

    def clap():
        return [v * (1.0 if k > RATE * 0.012 else 0.6) for k, v in enumerate(noise(0.18, 22, 0.35))]

    def impact():
        out, phase = [], 0.0
        body = noise(1.2, 3.5, 0.92)
        for k in range(int(1.2 * RATE)):
            t = k / RATE
            f = 38 + 60 * math.exp(-t * 6)
            phase += 2 * math.pi * f / RATE
            out.append(0.9 * math.sin(phase) * math.exp(-t * 2.6) + 0.5 * body[k])
        return out

    def riser(length):
        out, lp = [], 0.0
        for k in range(int(length * RATE)):
            x = k / (length * RATE)
            a = 0.02 + 0.9 * x * x
            lp += (0.02 + 0.6 * x * x) * (random.uniform(-1, 1) - lp)
            out.append(lp * a)
        return out

    def tone(freq, length, harmonics, attack, release, cutoff=1.0):
        out, lp = [], 0.0
        for k in range(int(length * RATE)):
            t = k / RATE
            v = sum(math.sin(2 * math.pi * freq * h * t) / h for h in range(1, harmonics + 1))
            env = min(1.0, t / attack) * min(1.0, (length - t) / release)
            lp += cutoff * (v - lp)
            out.append(lp * env)
        return out

    # A minor: Am F C G, a chord a bar (4 beats).
    chords = [(110.0, 130.81, 164.81), (87.31, 110.0, 130.81), (130.81, 164.81, 196.0), (98.0, 123.47, 146.83)]
    bar = 4 * beat
    kick_s, hat_s, clap_s, impact_s = kick(), hat(), clap(), impact()
    t = 0.0
    while t < total:
        chord = chords[int(t / bar) % 4]
        length = min(bar, total + 0.5 - t)
        tail = t >= last
        for i, f in enumerate(chord):  # the pad, a bar a chord
            add(t, tone(f, length + (1.5 if tail else 0.15), 4, 0.4, 0.6 if not tail else 2.5, 0.08),
                0.07 if tail else 0.055, (-0.4, 0.0, 0.4)[i])
        t += bar
    step = 0
    t = 0.0
    while t < last - 1e-6:
        s = section(t)
        sixteenth = step % 4
        on_beat = sixteenth == 0
        beat_no = (step // 4) % 4
        if s >= 1 and on_beat:
            add(t, kick_s, 0.5 + 0.1 * min(s, 5))  # louder at each section
        if (s >= 1 or t >= 1.0) and sixteenth == 2:  # the hook: a tick before the drums
            add(t, hat_s, 0.18 if s >= 1 else 0.1, 0.35)
        if t >= climax and sixteenth in (1, 3):
            add(t, hat_s, 0.10, -0.35)
        if s >= 3 and on_beat and beat_no in (1, 3):
            add(t, clap_s, 0.35)
        if s >= 1 and sixteenth in (0, 2):  # the bass, eighths on the root
            root = chords[int(t / bar) % 4][0] / 2
            octave = 2 if (s >= 3 and sixteenth == 2 and beat_no % 2) else 1
            add(t, tone(root * octave, beat / 2 * 0.9, 6, 0.005, 0.05, 0.12), 0.28)
        if t >= climax and t < last - beat:  # the arp over the last shot
            chord = chords[int(t / bar) % 4]
            f = chord[step % 3] * 2
            add(t, tone(f, beat / 4 * 0.8, 3, 0.003, 0.04, 0.3), 0.06, 0.5 if step % 2 else -0.5)
        step += 1
        t = step * beat / 4
    if shots[-1].kind == "card" and climax < last:
        add(last - 1.0, riser(1.0), 0.35)
    hud = settings.get("style", "plain") == "hud"
    for shot in shots[1:]:
        c = shot.start
        own = hud and shot.join[0] != "cut"  # a join with its own sound: a lighter hit under it
        add(c, impact_s, 0.8 if c == last else 0.3 if own else 0.55)
    if hud:
        sfx(shots, add, noise, tone, kick_s)
    # The master: soft clipped, peaks at -1 dBFS.
    peak = max(max(abs(v) for v in left), max(abs(v) for v in right)) or 1.0
    scale = 0.89 / math.tanh(1.2)
    frames = array.array("h")
    for k in range(n):
        frames.append(int(32767 * scale * math.tanh(1.2 * left[k] / peak)))
        frames.append(int(32767 * scale * math.tanh(1.2 * right[k] / peak)))
    with wave.open(out, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(frames.tobytes())
    print(out)


def sfx(shots, add, noise, tone, kick_s):
    """(style hud) The joins' and the titles' sounds, synthesised: a glitch's
    crushed stutter, a data burst's chatter, the scanner's sweep, the whip's
    rush of air, the two screens' clack, the titles' keys and lock tone."""

    def stutter(length):
        out = []
        for k in range(int(length * RATE)):
            t = k / RATE
            grain = int(t * 45)
            if grain % 3 == 2:
                out.append(0.0)
                continue
            f = (880, 1320, 660, 1760, 990)[grain % 5]
            square = 0.55 if int(t * f * 2) % 2 else -0.55
            crushed = round(random.uniform(-1, 1) * 3) / 3
            out.append((0.5 * crushed + 0.5 * square) * math.exp(-t * 5))
        return out

    def chatter(length):
        out, f = [], 800.0
        for k in range(int(length * RATE)):
            t = k / RATE
            if k % int(0.025 * RATE) == 0:
                f = random.uniform(300, 3200)
            square = 1.0 if int(t * f * 2) % 2 else -1.0
            out.append((0.6 * square + 0.25 * random.uniform(-1, 1)) * min(1.0, t / 0.01) * min(1.0, (length - t) / 0.03))
        return out

    def sweep(length):
        out, phase = [], 0.0
        for k in range(int(length * RATE)):
            x = k / (length * RATE)
            f = 300 * (2600 / 300) ** x
            phase += 2 * math.pi * f / RATE
            out.append((0.7 * math.sin(phase) + 0.15 * random.uniform(-1, 1)) * x ** 0.6 * min(1.0, (1 - x) / 0.05))
        return out

    def rush(length):
        out, lp1, lp2 = [], 0.0, 0.0
        for k in range(int(length * RATE)):
            x = k / (length * RATE)
            env = math.sin(math.pi * x) ** 2
            cut = 0.02 + 0.25 * env  # the band opens with the pan
            v = random.uniform(-1, 1)
            lp1 += cut * (v - lp1)
            lp2 += cut * 0.3 * (v - lp2)
            out.append((lp1 - lp2) * env * 2.5)
        return out

    def click(length=0.006):
        raw = noise(length, 300)
        return [raw[k] - (raw[k - 1] if k else 0.0) for k in range(len(raw))]

    click_s = click()
    for shot in shots:
        kind, d = shot.join
        t = shot.start
        if kind == "glitch":
            add(t - 0.1, stutter(0.3), 0.32)
        elif kind == "noise":
            add(t - 0.08, chatter(0.28), 0.12)
        elif kind == "breach":
            add(t, sweep(d), 0.16)
            add(t + d, click_s, 0.5)
        elif kind in ("whipl", "whipr"):
            # the air rushing past, panned the way the picture goes
            r = rush(d + 0.1)
            step = len(r) // 6
            for k in range(6):
                pan = (-0.8 + 0.32 * k) * (-1 if kind == "whipl" else 1)
                add(t - 0.05 + k * step / RATE, r[k * step:(k + 1) * step], 0.5, pan)
        elif kind == "snap":
            add(t + 0.03, click_s, 0.6, -0.6)
            add(t + 0.06, click_s, 0.6, 0.6)
            add(t + 0.7 * d, kick_s[:int(0.2 * RATE)], 0.45)
            add(t + 0.7 * d, click(0.012), 0.7)
        if shot.caption:
            a, dt, typed, lock, _ = hud_times(shot)
            for k, ch in enumerate(shot.caption):
                if ch != " ":
                    add(t + a + k * dt, click_s, 0.12, random.uniform(-0.3, 0.3))
            add(t + lock, tone(1320, 0.045, 2, 0.002, 0.01, 0.5), 0.05)
            add(t + lock + 0.05, tone(1760, 0.06, 2, 0.002, 0.02, 0.5), 0.05)


# ------------------------------------------------------------ placeholders

# Old screenshots of the passing scenarios each shot comes from, for the
# stand-ins (never published: labelled PLACEHOLDER on every frame).
STAND_INS = {
    "arrive": ["pair-world-skip-partner", "pair-world-join-partner"],
    "ride": ["pair-car-gunfight-guest-passenger", "proof-seated-partner"],
    "world-1-ours": ["pair-traffic-lights-1", "pair-world-skip"],
    "world-1-partner": ["pair-traffic-lights-1-partner", "pair-world-skip-partner"],
    "listen": ["pair-scene-look-3-partner", "pair-listen-vendor-1-partner"],
    "fight": ["pair-arms-mantis-drawn", "pair-combat-target"],
    "revive": ["pair-revive-host-down", "pair-revive-host-up"],
    "gunfight": ["pair-car-gunfight-driver-partner", "pair-car-gunfight-passenger"],
}


# The footage still to film (shots.txt, "Still to film"): its stand-in is a
# marked card saying what goes there, until a take of that name drops in.
TO_FILM = {
    "todo-fire": "THE FIGHT WITH REAL FIRE",
    "todo-ring": "THE CALL: ROOK'S SCREEN RINGING",
    "todo-optics": "HACKING THROUGH ROOK'S EYES",
    "todo-seathack": "QUICKHACKS FROM THE PASSENGER SEAT",
    "todo-pillion": "RIDING PILLION, LOOKING AROUND",
    "todo-faces": "NOVA AND ROOK, FACE TO FACE",
    "todo-revive": "ROOK REVIVES NOVA",
}


def find_screenshot(clip):
    keys = [k for k in STAND_INS if clip.startswith(k)]
    keys.sort(key=len, reverse=True)
    for key in keys:
        for stem in STAND_INS[key]:
            found = sorted(
                glob.glob(os.path.join(ROOT, ".cache/scenarios/*", stem + ".png"))
                + glob.glob(os.path.join(ROOT, "..", "*", ".cache/scenarios/*", stem + ".png"))
                + glob.glob(os.path.join(ROOT, ".claude/worktrees/*/.cache/scenarios/*", stem + ".png")),
                key=os.path.getmtime,
            )
            if found:
                return found[-1]
    return None


def fonts():
    caption = os.environ.get("SHOWCASE_FONT", "")
    title = os.environ.get("SHOWCASE_TITLE_FONT", "")
    if not (os.path.isfile(caption) and os.path.isfile(title)):
        sys.exit("fonts: SHOWCASE_FONT and SHOWCASE_TITLE_FONT (trailer.sh sets them)")
    return caption, title


def esc(text):
    """Text for drawtext's text= (inside single quotes in the graph)."""
    return text.replace("\\", "\\\\").replace("'", "’").replace(":", "\\:").replace("%", "\\%")


def run(command):
    print("+ " + " ".join(shlex.quote(c) for c in command[:8]) + (" ..." if len(command) > 8 else ""), flush=True)
    subprocess.run(command, check=True)


def duration_of(path):
    out = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", path],
                         capture_output=True, text=True).stdout.strip()
    return float(out or 0)


def placeholders(shots, directory):
    os.makedirs(directory, exist_ok=True)
    caption, _ = fonts()
    # Each stand-in as long as the furthest shot that cuts from its clip
    # (one clip cut into several shots: the call and the trade).
    needs = {}
    for shot in shots:
        for clip, start in zip(shot.clips, shot.ins):
            needs[clip] = max(needs.get(clip, 0.0), start + shot.source_length() + 2.0)
    for clip, length in needs.items():
        path = os.path.join(directory, clip + ".mkv")
        if os.path.exists(path) and duration_of(path) >= length - 0.1:
            continue
        todo = next((text for key, text in TO_FILM.items() if clip.startswith(key)), None)
        image = None if todo else find_screenshot(clip)
        label = f"drawtext=fontfile='{caption}':text='PLACEHOLDER  {esc(clip)}':x=w-tw-40:y=40:fontsize=34:fontcolor=white:box=1:boxcolor=red@0.75:boxborderw=12"
        if todo:
            # A marked card: what goes here, whose view, and its clock
            # running (so the joins can be judged on it).
            side = "ROOK'S VIEW" if "-partner" in clip else "NOVA'S VIEW" if "-ours" in clip else ""
            video = ["-f", "lavfi", "-i", f"color=c=0x101820:s={W}x{H}:r={FPS}:d={length:.2f}"]
            graph = (f"[0:v]drawgrid=w=120:h=120:t=1:c=0x2EE6C8@0.18,"
                     f"drawtext=fontfile='{caption}':text='%{{pts}}':x=w-tw-60:y=h-90:fontsize=36:fontcolor=0x2EE6C8,"
                     f"drawtext=fontfile='{caption}':text='TO FILM':x=(w-tw)/2:y=h/2-170:fontsize=60:fontcolor=white:box=1:boxcolor=0xC8283C@0.9:boxborderw=18,"
                     f"drawtext=fontfile='{caption}':text='{esc(todo)}':x=(w-tw)/2:y=h/2-30:fontsize=72:fontcolor=white,"
                     f"drawtext=fontfile='{caption}':text='{esc(side)}':x=(w-tw)/2:y=h/2+80:fontsize=44:fontcolor=0x2EE6C8,"
                     f"setsar=1,format=yuv420p[v]")
        elif image:
            # A slow push in on the still: a stand-in for the motion.
            video = ["-loop", "1", "-framerate", str(FPS), "-t", f"{length:.2f}", "-i", image]
            graph = (f"[0:v]scale=2112:1188,crop=1920:1080:x='96*t/{length:.2f}':y='54*t/{length:.2f}',"
                     f"setsar=1,format=yuv420p,{label}[v]")
        else:
            video = ["-f", "lavfi", "-i", f"testsrc2=size={W}x{H}:rate={FPS}:duration={length:.2f}"]
            graph = f"[0:v]format=yuv420p,{label}[v]"
        # The game's sound stand-in: a low noise bed, a tick each second.
        audio = ["-f", "lavfi", "-i",
                 f"anoisesrc=color=pink:amplitude=0.04:duration={length:.2f}:sample_rate={RATE}",
                 "-f", "lavfi", "-i",
                 f"sine=frequency=880:beep_factor=4:duration={length:.2f}:sample_rate={RATE}"]
        graph += ";[1:a][2:a]amix=inputs=2:weights='1 0.15':normalize=0,aformat=channel_layouts=stereo[a]"
        run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", *video, *audio,
             "-filter_complex", graph, "-map", "[v]", "-map", "[a]",
             "-c:v", "libx264", "-preset", "veryfast", "-crf", "20", "-r", str(FPS),
             "-threads", os.environ.get("SHOWCASE_THREADS", "4"), "-c:a", "flac", "-t", f"{length:.2f}", path])


# -------------------------------------------------------------------- edit

GRADE = "eq=contrast=1.06:saturation=1.08:gamma=0.98,colorbalance=rs=-0.02:bs=0.03:rh=0.02:bh=-0.02,vignette=angle=PI/6"
ACCENT = "0x2EE6C8"
# The reel (format reel): 9:16 for a phone. The app draws its own buttons
# over the top 250 px, the bottom 340 px and the right 120 px: text and
# faces stay out of them. The caption band over the panel, the panel (a
# shot, or a split's two halves stacked) under it.
# The tracked quest's HUD text in the game's 1920x1080 picture (measured
# on call-43: "RIDERS ON THE STORM / Meet with Panam."), x y w h.
PLATE = (1490, 322, 290, 96)
RW, RH = 1080, 1920
REEL_RIGHT = 120
REEL_MID = (RW - REEL_RIGHT) // 2
REEL_TEXT_W = 860
REEL_CAPTION_Y = 255
REEL_PANEL_Y = 420
REEL_HALF = 552
REEL_SEAM = 8
REEL_TAG_TIME = 2.0  # the name, small, at the top of the safe area for the first seconds

# ------------------------------------------------------------- style hud
# Titles that behave like a HUD (they type, flicker once and lock, corner
# marks and a thin line), and joins with their own look: a glitch (bands
# torn sideways, the colours split), a data-noise burst, a scanner wipe, a
# whip pan, the two screens snapping together (the split, the signature).
# Effects only on the joins and the titles: the clips' pictures between
# them are as filmed. All drawn here (no game graphics), no full-screen
# flash, at most one flicker a title.
YELLOW, RED = "0xF3E600", "0xFF3B4E"
TINTS = {"yellow": YELLOW, "cyan": ACCENT, "red": RED}
MONO_ADVANCE = 0.6  # IBM Plex Mono: every glyph 600/1000 of the size wide
HUD_READ = 1.2  # a title readable at least this long once locked


def mono_font():
    path = os.environ.get("SHOWCASE_MONO_FONT", "")
    if not os.path.isfile(path):
        sys.exit("fonts: SHOWCASE_MONO_FONT (trailer.sh sets it)")
    return path


def hud_times(shot):
    """A typed title's moments in its shot: typing from a, a letter each dt,
    typed, one flicker, locked at lock, gone at end."""
    n = max(len(shot.caption), 1)
    a = max(0.15, shot.join[1] + 0.05)
    dt = min(0.035, 0.45 / n)
    typed = a + n * dt
    lock = typed + 0.2
    end = min(shot.length - 0.12, lock + 2.0)
    return a, dt, typed, lock, end


def hud_title(shot, cx, y, size):
    """The shot's caption as a HUD title centred on cx, its top at y."""
    font = mono_font()
    text = shot.caption
    color = TINTS.get(shot.tint, YELLOW)
    a, dt, typed, lock, end = hud_times(shot)
    if end - lock < HUD_READ:
        print(f"edit: the title {text!r} is readable {end - lock:.2f} s once locked (under {HUD_READ} s)", file=sys.stderr)
    n = len(text)
    adv = MONO_ADVANCE * size
    x0 = round(cx - n * adv / 2)
    pad = 22
    bx, by, bw, bh = x0 - pad, round(y - 0.55 * pad), round(n * adv + 2 * pad), round(1.2 * size + 1.1 * pad)
    out = [f"drawbox=x={bx}:y={by}:w={bw}:h={bh}:color=0x07090c@0.62:t=fill:enable='between(t,{a:.3f},{end:.3f})'"]
    common = f"fontfile='{font}':x={x0}:y={y}:fontsize={size}:fontcolor={color}:shadowcolor=black@0.6:shadowx=2:shadowy=2"
    for k in range(1, n + 1):
        t0, t1 = a + (k - 1) * dt, a + k * dt
        on = f"enable='gte(t,{t0:.3f})*lt(t,{t1:.3f})'"
        out.append(f"drawtext={common}:text='{esc(text[:k])}':{on}")
        out.append(f"drawbox=x={round(x0 + k * adv)}:y={y}:w={round(adv * 0.6)}:h={size}:color={color}@0.9:t=fill:{on}")
    flick = f"not(between(t,{typed + 0.1:.3f},{typed + 0.166:.3f}))"
    out.append(f"drawtext={common}:text='{esc(text)}':enable='gte(t,{typed:.3f})*lt(t,{end:.3f})*{flick}'")
    locked = f"enable='between(t,{lock:.3f},{end:.3f})'"
    arm, th = 22, 3
    for px, py, dx, dy in ((bx, by, 1, 1), (bx + bw, by, -1, 1), (bx, by + bh, 1, -1), (bx + bw, by + bh, -1, -1)):
        out.append(f"drawbox=x={px if dx > 0 else px - arm}:y={py if dy > 0 else py - th}:w={arm}:h={th}:color={color}:t=fill:{locked}")
        out.append(f"drawbox=x={px if dx > 0 else px - th}:y={py if dy > 0 else py - arm}:w={th}:h={arm}:color={color}:t=fill:{locked}")
    out.append(f"drawbox=x={bx + arm + 10}:y={by + bh + 9}:w={max(0, bw - 2 * arm - 20)}:h=2:color={color}@0.7:t=fill:{locked}")
    out.append(f"drawbox=x={bx - 16}:y={by + 4}:w=6:h={bh - 8}:color={ACCENT}@0.9:t=fill:{locked}")
    return ",".join(out)


def hud_tag(text, x, y, size=34, color=ACCENT, enable=""):
    """A small name tag (a split half's): dark box, the name, a tinted line."""
    font = mono_font()
    w = round(len(text) * MONO_ADVANCE * size + 28)
    on = f":enable='{enable}'" if enable else ""
    return (f"drawbox=x={x}:y={y}:w={w}:h={size + 22}:color=0x07090c@0.75:t=fill{on},"
            f"drawbox=x={x}:y={y + size + 22}:w={w}:h=3:color={color}:t=fill{on},"
            f"drawtext=fontfile='{font}':text='{esc(text)}':x={x + 14}:y={y + 11}:fontsize={size}:fontcolor=white{on}")


def fract(e):
    return f"(({e})-floor({e}))"


def glitch_fx(t0, t1, head, seed):
    """Bands of the picture torn sideways and its colours split, from t0 to
    t1 (shot time): growing to the cut (the shot before), dying after it."""
    k = f"clip(({t1:.3f}-T)/{t1 - t0:.3f},0,1)" if head else f"clip((T-{t0:.3f})/{t1 - t0:.3f},0,1)"
    f = "floor(T*30+0.5)"
    band = f"floor(Y/(8+mod({f}*7+{seed},29)))"
    h = fract(f"sin({band}*12.9898+{f}*78.233+{seed})*43758.5453")
    o = f"if(gt({h},0.7),({h}-0.85)*900*{k},0)"
    sp = f"(4+14*{k})"
    return (f"format=gbrp,geq=r='r(X+{o}+{sp},Y)':g='g(X+{o},Y)':b='b(X+{o}-{sp},Y)'"
            f":enable='between(t,{t0:.3f},{t1:.3f})',format=yuv420p")


def data_fx(t0, t1, head, seed):
    """A data-noise burst from t0 to t1: blocks of the picture moved, some
    cells cyan, scan lines (no brighter on the whole: not a flash)."""
    f = "floor(T*30+0.5)"
    cell = f"(floor(X/48)*31+floor(Y/24)*17+{f}*101+{seed})"
    h = fract(f"sin({cell}*12.9898)*43758.5453")
    dx = f"({fract(f'sin({cell}*78.233)*24634.6345')}-0.5)*700"
    scan = "if(lt(mod(Y,4),1),0.55,1)"
    plane = {"r": ("0.3*r(X,Y)", "r"), "g": ("0.6*g(X,Y)+0.4*230", "g"), "b": ("0.6*b(X,Y)+0.4*200", "b")}
    parts = [f"{p}='if(gt({h},0.74),{c}(X+{dx},Y),if(gt({h},0.66),{tinted},{c}(X,Y)*{scan}))'" for p, (tinted, c) in plane.items()]
    return f"format=gbrp,geq={':'.join(parts)}:enable='between(t,{t0:.3f},{t1:.3f})',format=yuv420p"


def smooth(e):
    c = f"clip({e},0,1)"
    return f"({c}*{c}*(3-2*{c}))"


def breach_expr():
    """xfade (yuv444p): a scanner bar sweeps left to right, the next shot
    behind it; a cyan line, then a band of grid and cells fading out."""
    band = 240
    # No st()/ld(): xfade runs its expression on several threads at once,
    # and their registers are shared (the picture came out torn).
    d = f"({W + band}*{smooth('1-P')}-X)"
    w = f"(1-{d}/{band})"
    grid = "gt(lt(mod(X,48),2)+lt(mod(Y,48),2),0)"
    cell = fract(f"sin((floor(X/48)*17+floor(Y/48)*31+floor(P*10))*12.9898)*43758.5453")
    cyan = "if(eq(PLANE,0),163,if(eq(PLANE,1),142,49))"
    line = "if(eq(PLANE,0),210,if(eq(PLANE,1),142,49))"
    dim = f"if(eq(PLANE,0),B*(1-0.4*{w}),B)"
    inband = f"if({grid},B*(1-0.6*{w})+{cyan}*0.6*{w},if(gt({cell},0.9),B*(1-0.4*{w})+{cyan}*0.4*{w},{dim}))"
    return f"if(lt({d},0),A,if(lt({d},4),{line},if(lt({d},{band}),{inband},B)))"


def whip_expr(left):
    """xfade (yuv444p): a whip pan, the picture sliding left (or right),
    the next shot following it in, fastest in the middle."""
    o = f"{W}*{smooth('1-P')}"
    x = f"(X+{o})" if left else f"(X-{o})"  # no st()/ld(): see breach_expr
    if left:
        pick = "if(lt({x},W),a{p}({x},Y),b{p}({x}-W,Y))"
    else:
        pick = "if(gte({x},0),a{p}({x},Y),b{p}({x}+W,Y))"
    return f"if(eq(PLANE,0),{pick.format(p=0, x=x)},if(eq(PLANE,1),{pick.format(p=1, x=x)},{pick.format(p=2, x=x)}))"


def whip_blur(d):
    """The pan's motion blur over the join (shot time 0 to d)."""
    return (f",avgblur=sizeX=56:sizeY=1:enable='between(t,{0.18 * d:.3f},{0.82 * d:.3f})'"
            f",avgblur=sizeX=18:sizeY=1:enable='between(t,0,{0.18 * d:.3f})+between(t,{0.82 * d:.3f},{d:.3f})'")


def ease_back(e):
    """Out-back easing of e (0 to 1, a little past 1 before it settles)."""
    c = f"clip({e},0,1)"
    return f"(1+2.70158*pow({c}-1,3)+1.70158*pow({c}-1,2))"


def edit(shots, settings, total, clips, stand_ins, out):
    caption_font, title_font = fonts()
    os.makedirs(out, exist_ok=True)
    inputs, filters, vlabels, alabels = [], [], [], []

    def source(clip):
        for directory in (clips, stand_ins):
            path = os.path.join(directory, clip + ".mkv")
            if os.path.exists(path):
                if directory == stand_ins:
                    print(f"edit: {clip}: the placeholder", file=sys.stderr)
                return path
        sys.exit(f"edit: no clip {clip} in {clips} (nor a placeholder: trailer.sh placeholders)")

    def add_input(path):
        inputs.extend(["-i", path])
        return len(inputs) // 2 - 1

    def plate(path):
        """The save's tracked quest (its HUD text, top right: no command
        untracks it) under a plate naming whose view this is, as a caption;
        settings plate off: none. A framed split (a menu, frame X X) has
        no quest text and its own labels: none either."""
        if settings.get("plate", "on") == "off":
            return ""
        name = os.path.basename(path)
        who = "ROOK'S VIEW" if "-partner" in name else "NOVA'S VIEW" if "-ours" in name else ""
        if not who:
            return ""
        x, y, w, h = PLATE
        return (f",drawbox=x={x}:y={y}:w={w}:h={h}:color=0x07090c@0.88:t=fill"
                f",drawbox=x={x}:y={y + h - 4}:w={w}:h=4:color={ACCENT}@0.95:t=fill"
                f",drawtext=fontfile='{caption_font}':text='{esc(who)}':x={x}+({w}-tw)/2:y={y}+({h - 4}-th)/2:fontsize=38:fontcolor=white")

    def covers(shot):
        """A shot's HUD signs that say something untrue of the scene or
        only draw the eye (AUTODRIVE), each under a plate with its caption."""
        out = ""
        for x, y, w, h, text in shot.covers:
            out += (f",drawbox=x={x}:y={y}:w={w}:h={h}:color=0x07090c@0.88:t=fill"
                    f",drawbox=x={x}:y={y + h - 4}:w={w}:h=4:color={ACCENT}@0.95:t=fill")
            if text:
                out += (f",drawtext=fontfile='{caption_font}':text='{esc(text)}':x={x}+({w}-tw)/2:y={y}+({h - 4}-th)/2"
                        f":fontsize={min(38, h - 20)}:fontcolor=white")
        return out

    def zoom(shot):
        """zoom X Y F: the part of the clip from (X, Y), 1/F of its size,
        enlarged to the whole picture (after the plates, in clip pixels)."""
        if not shot.zoom:
            return ""
        x, y, f = shot.zoom
        cw, ch = round(W / f / 2) * 2, round(H / f / 2) * 2
        return f",crop={cw}:{ch}:{min(x, W - cw)}:{min(y, H - ch)},scale={W}:{H}"

    def pieces(index, start, shot, tag):
        """The clip's video and sound for the shot, piece by piece."""
        v_parts, a_parts, src = [], [], start
        # A clip shorter than the shot asks would shorten it, and every cut
        # after it would come early: its last frame held instead, said.
        path = inputs[2 * index + 1]
        have = float(subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration",
                                     "-of", "csv=p=0", path], capture_output=True, text=True,
                                    check=True).stdout.strip() or 0)
        need = start + shot.source_length()
        if have + 1e-3 < need:
            print(f"edit: {os.path.basename(path)} is {have:.2f} s, the shot needs it to {need:.2f} s: "
                  f"its last frame held {need - have:.2f} s", file=sys.stderr)
        for k, (_, length, factor) in enumerate(shot.pieces()):
            span = length * factor
            # A piece from past the clip's end has no frame to hold: the
            # last 0.1 s instead (said above).
            src = min(src, max(0.0, have - 0.1))
            v = f"{tag}v{k}"
            filters.append(f"[{index}:v]trim=start={src:.4f}:duration={span:.4f},setpts=(PTS-STARTPTS)/{factor},fps={FPS},"
                           f"tpad=stop_mode=clone:stop_duration={length:.4f},trim=duration={length:.4f},"
                           f"scale={W}:{H}:force_original_aspect_ratio=increase,crop={W}:{H},setsar=1{'' if shot.noplate or (shot.kind == 'split' and (shot.frames[0] is not None or hud)) else plate(path)}{covers(shot)}{zoom(shot)}[{v}]")
            a = f"{tag}a{k}"
            if factor >= 1.0:
                tempo = ",".join(["atempo=2.0"] * int(math.log(factor, 2)) + [f"atempo={factor / 2 ** int(math.log(factor, 2)):.4f}"])
                filters.append(f"[{index}:a]atrim=start={src:.4f}:duration={span:.4f},asetpts=PTS-STARTPTS,{tempo},"
                               f"aresample={RATE},aformat=channel_layouts=stereo,apad,atrim=duration={length:.4f}[{a}]")
            else:  # slowed: the bed carries it
                filters.append(f"anullsrc=r={RATE}:cl=stereo,atrim=duration={length:.4f}[{a}]")
            v_parts.append(f"[{v}]")
            a_parts.append(f"[{a}]")
            src += span
        if len(v_parts) == 1:
            return v_parts[0], a_parts[0]
        filters.append("".join(v_parts) + f"concat=n={len(v_parts)}:v=1:a=0[{tag}v]")
        filters.append("".join(a_parts) + f"concat=n={len(a_parts)}:v=0:a=1[{tag}a]")
        return f"[{tag}v]", f"[{tag}a]"

    def single(n_shot, shot, tag):
        """A single shot's video and sound; with dissolve D, the previous
        shot's clip runs on from where that shot left it and fades through
        black into this one over D s (a time jump said as one, not a glitch
        or a faster action)."""
        v, a = pieces(add_input(source(shot.clips[0])), shot.ins[0], shot, tag)
        kind, d = shot.join
        run_on = shot.dissolve if shot.dissolve > 0 else d if hud and kind in ("breach", "whipl", "whipr") else 0.0
        if run_on <= 0 or n_shot == 0:
            return v, a
        prev = shots[n_shot - 1]
        if prev.kind != "shot":
            print(f"edit: {shot.clips[0]}: a {kind} join needs a single shot before it, a hard cut instead", file=sys.stderr)
            return v, a
        tail = Shot("shot", prev.clips, prev.ins, run_on)
        tail.covers, tail.noplate, tail.zoom = prev.covers, prev.noplate, prev.zoom
        tv, ta = pieces(add_input(source(prev.clips[0])), prev.ins[0] + prev.source_length(), tail, f"{tag}t")
        filters.append(f"{ta}anullsink")
        if shot.dissolve > 0:
            filters.append(f"{tv}{v}xfade=transition=fadeblack:duration={shot.dissolve:.3f}:offset=0[{tag}x]")
            return f"[{tag}x]", a
        expr, blur = (breach_expr(), "") if kind == "breach" else (whip_expr(kind == "whipl"), whip_blur(d))
        filters.append(f"{tv}format=yuv444p[{tag}ta];{v}format=yuv444p[{tag}tb];"
                       f"[{tag}ta][{tag}tb]xfade=transition=custom:expr='{expr}':duration={d:.3f}:offset=0,format=yuv420p{blur}[{tag}x]")
        return f"[{tag}x]", a

    def caption(shot, chain):
        if not shot.caption:
            return chain
        if hud:
            return chain + "," + hud_title(shot, W // 2, H - 230 if shot.low else 104, min(56, int(1500 / (MONO_ADVANCE * len(shot.caption)))))
        # Off after 2.5 s: a caption says it once, then the picture plays.
        a = 0.25
        b = min(shot.length - 0.3, a + CAPTION_TIME)
        alpha = f"if(lt(t,{a + 0.2}),(t-{a})/0.2,if(gt(t,{b - 0.2}),({b}-t)/0.2,1))"
        # Top centre, inside the title safe area: the game's HUD keeps the
        # corners, its subtitles the bottom centre. 58 px: readable on a phone.
        y = H - 230 if shot.low else 110
        # On a dark band (readable over a lit sign), as in the reel.
        return (chain + f",drawtext=fontfile='{caption_font}':text='{esc(shot.caption)}':x=(w-tw)/2:y={y}:fontsize=58:fontcolor=white"
                f":alpha='{alpha}':shadowcolor=black@0.7:shadowx=3:shadowy=3:box=1:boxcolor=black@0.45:boxborderw=16"
                f":enable='between(t,{a},{b})'"
                f",drawbox=x=(iw-120)/2:y={y + 80}:w=120:h=6:color={ACCENT}@0.95:t=fill:enable='between(t,{a + 0.1},{b})'")

    reel = settings["format"] == "reel"
    hud = settings.get("style", "plain") == "hud"
    bg = "0x07090c"

    def snap_x(shot, sign, width):
        """(style hud) A split half's x: from off its side to its place (join
        snap), and out again over the last 0.35 s (snapout)."""
        travel = "0"
        if shot.join[0] == "snap":
            travel = f"(1-{ease_back(f't/{shot.join[1]:.3f}')})"
        if shot.snapout:
            travel += f"+{smooth(f'(t-{shot.length - 0.35:.3f})/0.35')}"
        return f"{sign}{width}*({travel})"

    def snapping(shot):
        return hud and (shot.join[0] == "snap" or shot.snapout)

    def locked(shot):
        """When a snapping split's halves are in place (its labels shown)."""
        a = shot.join[1] if shot.join[0] == "snap" else 0.0
        b = shot.length - 0.35 if shot.snapout else shot.length
        return f"between(t,{a:.3f},{b:.3f})"

    def reel_text(text, y, size, color="white", box=False):
        """A line centred on the reel's safe width (clear of the app's
        buttons on the right)."""
        boxed = ":box=1:boxcolor=black@0.5:boxborderw=14" if box else ""
        return (f"drawtext=fontfile='{caption_font}':text='{esc(text)}':x={REEL_MID}-tw/2:y={y}:fontsize={size}"
                f":fontcolor={color}:shadowcolor=black@0.8:shadowx=3:shadowy=3{boxed}")

    def reel_caption(shot, chain, box=False):
        """Large, the whole shot long (read without sound), in the band over
        the panel: one line, or two when long."""
        if not shot.caption:
            return chain
        if hud:
            band = (REEL_CAPTION_Y + 72, REEL_PANEL_Y) if shot.start < REEL_TAG_TIME else (REEL_CAPTION_Y, REEL_PANEL_Y)
            if shot.low and shot.full:
                band = (RH - 340 - (REEL_PANEL_Y - REEL_CAPTION_Y) - 20, RH - 340 - 20)
            size = min(66 if shot.start >= REEL_TAG_TIME else 54, int(REEL_TEXT_W / (MONO_ADVANCE * len(shot.caption))))
            return chain + "," + hud_title(shot, REEL_MID, round((band[0] + band[1] - 1.2 * size) / 2), size)
        words = shot.caption.split()
        lines = [shot.caption]
        tagged = shot.start < REEL_TAG_TIME  # under the name: one line, smaller
        if len(shot.caption) > 16 and len(words) > 1 and not tagged:
            best = min(range(1, len(words)), key=lambda k: abs(len(" ".join(words[:k])) - len(" ".join(words[k:]))))
            lines = [" ".join(words[:best]), " ".join(words[best:])]
        longest = max(len(line) for line in lines)
        size = min(84 if len(lines) == 1 else 64, int(REEL_TEXT_W / (0.6 * longest)))
        # low (a full-screen shot whose top matters, a menu's header): the
        # same band, just over the bottom the app covers.
        band = (REEL_CAPTION_Y, REEL_PANEL_Y)
        if tagged:
            # Under the name shown at the start (REEL_TAG_TIME).
            band = (REEL_CAPTION_Y + 72, REEL_PANEL_Y)
            size = min(size, 60)
        if shot.low and shot.full:
            band = (RH - 340 - (REEL_PANEL_Y - REEL_CAPTION_Y) - 20, RH - 340 - 20)
        top = band[0] + (band[1] - band[0] - len(lines) * size * 1.15) / 2
        for k, line in enumerate(lines):
            chain += "," + reel_text(line, int(top + k * size * 1.15), size, box=box)
        chain += f",drawbox=x={REEL_MID - 70}:y={band[1] - 14}:w=140:h=6:color={ACCENT}@0.95:t=fill"
        return chain

    def backdrop(v, centre, tag):
        """The phone screen around a panel: the same picture, blurred and
        darkened (no black half screen). Returns the picture to use and
        the backdrop's label."""
        filters.append(f"{v}split[{tag}u][{tag}k]")
        small = round(W * RH / H / 8) * 2  # the 9:16 fill at a quarter size, blurred there
        left = max(0, min(small - RW // 4, round(centre * RH / H / 4) - RW // 8))
        filters.append(f"[{tag}k]scale={small}:{RH // 4},crop={RW // 4}:{RH // 4}:{left}:0,boxblur=10:2,"
                       f"scale={RW}:{RH},eq=brightness=-0.1:saturation=0.85,setsar=1[{tag}bg]")
        return f"[{tag}u]", f"[{tag}bg]"

    for n_shot, shot in enumerate(shots):
        tag = f"s{n_shot}"
        if reel:
            if shot.kind in ("card", "title"):
                # The name and the link, readable for the card's whole length.
                y0 = 620
                card = (f"color=c={bg}:s={RW}x{RH}:r={FPS}:d={shot.length},format=yuv420p,"
                        f"drawtext=fontfile='{title_font}':text='{esc(shot.text if shot.kind == "card" and shot.text else "tandem")}'"
                        f":x={REEL_MID}-tw/2:y={y0}:fontsize=150:fontcolor=white,"
                        f"drawbox=x={REEL_MID - 180}:y={y0 + 200}:w=360:h=6:color={ACCENT}:t=fill,"
                        + reel_text(shot.text if shot.kind == "title" else "Co-op for Cyberpunk 2077", y0 + 250, 60) + ","
                        + reel_text("github.com/RPCU/tandem", y0 + 360, 58, ACCENT) + ","
                        + reel_text("Unofficial mod.", y0 + 520, 40, "0xb8c0c8") + ","
                        + reel_text("Needs the game and Phantom Liberty.", y0 + 575, 40, "0xb8c0c8") + ","
                        f"fade=in:st=0:d=0.3,setsar=1[{tag}v]")
                filters.append(card)
                filters.append(f"anullsrc=r={RATE}:cl=stereo,atrim=duration={shot.length}[{tag}a]")
            elif shot.kind == "split":
                # Stacked: Nova's screen above, Rook's below, each the
                # clip's whole width, a band trimmed off its top and bottom.
                halves, sounds = [], []
                lift = f"eq=gamma={shot.gamma:.2f}," if shot.gamma != 1.0 else ""
                # A framed half (a menu's rows) is taller: down to the
                # bottom band the app covers, no empty third under it.
                half = REEL_HALF if shot.frames[0] is None else 580
                for side, (clip, start) in enumerate(zip(shot.clips, shot.ins)):
                    v, a = pieces(add_input(source(clip)), start, shot, f"{tag}h{side}")
                    if side == 0:
                        v, back = backdrop(v, W // 2 if shot.frames[0] is None else shot.frames[0] + W // 4, tag)
                    if shot.frames[side] is None:
                        fit = f"scale={RW}:-2,crop={RW}:{REEL_HALF}"
                    else:
                        # frame X: a part of the screen (a menu's table)
                        # 1.5 times its size, from x X, a band from y 100.
                        cw = round(RW / 1.5)
                        ch = round(cw * half / RW)
                        x = max(0, min(W - cw, shot.frames[side]))
                        fit = f"crop={cw}:{ch}:{x}:100,scale={RW}:{half}"
                    filters.append(f"{v}{fit},{lift}{GRADE}[{tag}c{side}]")
                    halves.append(f"[{tag}c{side}]")
                    sounds.append(a)
                if snapping(shot):  # Nova's screen in from the left, Rook's from the right
                    chain = (f"{back}{halves[0]}overlay=x='{snap_x(shot, '-', RW)}':y={REEL_PANEL_Y}:eval=frame[{tag}b1];"
                             f"[{tag}b1]{halves[1]}overlay=x='{snap_x(shot, '', RW)}':y={REEL_PANEL_Y + half + REEL_SEAM}:eval=frame")
                else:
                    chain = (f"{back}{halves[0]}overlay=0:{REEL_PANEL_Y}[{tag}b1];"
                             f"[{tag}b1]{halves[1]}overlay=0:{REEL_PANEL_Y + half + REEL_SEAM}")
                if shot.dip:
                    chain += ",fade=in:st=0:d=0.25"
                for side, label in enumerate(shot.labels):
                    # Over the plate's place (the quest text, top right of
                    # each half), its own small text hidden; the box's right
                    # end under the app's buttons, no text there.
                    top = REEL_PANEL_Y + side * (half + REEL_SEAM) + 132
                    left = 800
                    if shot.frames[side] is not None:
                        # A framed half has no quest text: the name low
                        # left, on the table's empty grid.
                        top = REEL_PANEL_Y + side * (half + REEL_SEAM) + half - 92 - 8
                        left = 40
                    if hud:
                        chain += "," + hud_tag(label, left, top + 12, size=44, color=YELLOW if side else ACCENT,
                                               enable=locked(shot))
                        continue
                    chain += "," + (f"drawbox=x={left}:y={top}:w=220:h=92:color=0x07090c@0.92:t=fill,"
                                    f"drawbox=x={left}:y={top + 88}:w=220:h=4:color={ACCENT}@0.95:t=fill,"
                                    f"drawtext=fontfile='{caption_font}':text='{esc(label)}':x={left + 110}-tw/2:y={top}+(88-th)/2"
                                    f":fontsize=50:fontcolor=white")
                filters.append(reel_caption(shot, chain) + f",format=yuv420p,setsar=1[{tag}v]")
                filters.append(f"{sounds[0]}{sounds[1]}amix=inputs=2:weights='1 0.5':normalize=0[{tag}a]")
            else:
                v, a = single(n_shot, shot, tag)
                lift = f"eq=gamma={shot.gamma:.2f}," if shot.gamma != 1.0 else ""
                centre = W // 2 if shot.center is None else shot.center
                if shot.full:
                    # The whole phone screen, cropped around the action.
                    scaled = round(W * RH / H / 2) * 2
                    left = max(0, min(scaled - RW, round(centre * RH / H) - (RW - REEL_RIGHT) // 2))
                    chain = f"{v}scale={scaled}:{RH},crop={RW}:{RH}:{left}:0,{lift}{GRADE}"
                    if shot.flash:
                        chain += ",fade=in:st=0:d=0.15:color=white"
                    if shot.dip:
                        chain += ",fade=in:st=0:d=0.25"
                    chain = reel_caption(shot, chain, box=True)
                else:
                    # The panel (the splits' size), cropped around the action.
                    panel = 2 * REEL_HALF + REEL_SEAM
                    scaled = round(W * panel / H / 2) * 2
                    left = max(0, min(scaled - RW, round(centre * panel / H) - (RW - REEL_RIGHT) // 2))
                    v, back = backdrop(v, centre, tag)
                    chain = (f"{v}scale={scaled}:{panel},crop={RW}:{panel}:{left}:0,{lift}{GRADE}[{tag}p];"
                             f"{back}[{tag}p]overlay=0:{REEL_PANEL_Y}")
                    if shot.flash:
                        chain += ",fade=in:st=0:d=0.15:color=white"
                    if shot.dip:
                        chain += ",fade=in:st=0:d=0.25"
                    chain = reel_caption(shot, chain)
                filters.append(chain + f",format=yuv420p,setsar=1[{tag}v]")
                filters.append(f"{a}anull[{tag}a]")
            vlabels.append(f"[{tag}v]")
            alabels.append(f"[{tag}a]")
            continue
        if shot.kind == "title":
            # The opening card: the name, and its line under it.
            title = (f"color=c=0x07090c:s={W}x{H}:r={FPS}:d={shot.length},format=yuv420p,"
                     f"drawtext=fontfile='{title_font}':text='tandem':x=(w-tw)/2:y=(h-th)/2-70:fontsize=150:fontcolor=white,"
                     f"drawbox=x=(iw-360)/2:y=ih/2+40:w=360:h=6:color={ACCENT}:t=fill,"
                     f"drawtext=fontfile='{caption_font}':text='{esc(shot.text)}':x=(w-tw)/2:y=h/2+80:fontsize=56:fontcolor=white,"
                     f"fade=out:st={shot.length - 0.3:.3f}:d=0.3,setsar=1[{tag}v]")
            filters.append(title)
            filters.append(f"anullsrc=r={RATE}:cl=stereo,atrim=duration={shot.length}[{tag}a]")
            vlabels.append(f"[{tag}v]")
            alabels.append(f"[{tag}a]")
            continue
        if shot.kind == "card":
            card = (f"color=c=0x07090c:s={W}x{H}:r={FPS}:d={shot.length},format=yuv420p,"
                    f"drawtext=fontfile='{title_font}':text='{esc(shot.text or "tandem")}':x=(w-tw)/2:y=250:fontsize=130:fontcolor=white,"
                    f"drawbox=x=(iw-360)/2:y=440:w=360:h=6:color={ACCENT}:t=fill,"
                    f"drawtext=fontfile='{caption_font}':text='Co-op for Cyberpunk 2077':x=(w-tw)/2:y=500:fontsize=64:fontcolor=white,"
                    f"drawtext=fontfile='{caption_font}':text='github.com/RPCU/tandem':x=(w-tw)/2:y=620:fontsize=52:fontcolor={ACCENT},"
                    f"drawtext=fontfile='{caption_font}':text='Unofficial mod. Needs the game and Phantom Liberty.':x=(w-tw)/2:y=h-180:fontsize=38:fontcolor=0xb8c0c8,"
                    f"fade=in:st=0:d=0.35,setsar=1[{tag}v]")
            filters.append(card)
            filters.append(f"anullsrc=r={RATE}:cl=stereo,atrim=duration={shot.length}[{tag}a]")
            vlabels.append(f"[{tag}v]")
            alabels.append(f"[{tag}a]")
            continue
        if shot.kind == "split":
            halves, sounds = [], []
            # frame X X: a menu's totals line and item rows, stacked (Nova
            # above, Rook below), 85 % of the width, on the picture blurred.
            stacked = shot.frames[0] is not None
            band_w = round(W * 0.85 / 2) * 2
            band_h = round(165 * band_w / 700 / 2) * 2
            tops = (200, 200 + band_h + 24)
            for side, (clip, start) in enumerate(zip(shot.clips, shot.ins)):
                v, a = pieces(add_input(source(clip)), start, shot, f"{tag}h{side}")
                if stacked:
                    # 700 px from x X: the totals line (y 118, 40 tall) over
                    # the item rows (y 300, 125 tall), names whole.
                    x = max(0, min(W - 700, shot.frames[side]))
                    if side == 0:
                        filters.append(f"{v}split[{tag}r0][{tag}k]")
                        filters.append(f"[{tag}k]scale=480:270,boxblur=10:2,scale={W}:{H},eq=brightness=-0.1:saturation=0.85,setsar=1[{tag}bg]")
                        v = f"[{tag}r0]"
                    filters.append(f"{v}split[{tag}s{side}a][{tag}s{side}b];[{tag}s{side}a]crop=700:40:{x}:118[{tag}t{side}];"
                                   f"[{tag}s{side}b]crop=700:125:{x}:300[{tag}w{side}];"
                                   f"[{tag}t{side}][{tag}w{side}]vstack=inputs=2,scale={band_w}:{band_h},setsar=1[{tag}c{side}]")
                else:
                    x = W // 4 if shot.halves[side] is None else max(0, min(W // 2, shot.halves[side]))
                    filters.append(f"{v}crop={W // 2}:{H}:{x}:0[{tag}c{side}]")
                halves.append(f"[{tag}c{side}]")
                sounds.append(a)
            lift = f"eq=gamma={shot.gamma:.2f}," if shot.gamma != 1.0 else ""
            if stacked:
                left = (W - band_w) // 2
                chain = (f"[{tag}bg]{halves[0]}overlay={left}:{tops[0]}[{tag}o1];"
                         f"[{tag}o1]{halves[1]}overlay={left}:{tops[1]},{lift}{GRADE}")
            elif snapping(shot):
                # The signature: the two screens slide in from their sides
                # and lock together (a cyan seam as they meet), on a grid.
                filters.append(f"color=c={bg}:s={W}x{H}:r={FPS}:d={shot.length:.3f},drawgrid=w=96:h=96:t=1:c={ACCENT}@0.10,"
                               f"format=yuv420p,setsar=1[{tag}bg]")
                d = shot.join[1] if shot.join[0] == "snap" else 0.0
                chain = (f"[{tag}bg]{halves[0]}overlay=x='{snap_x(shot, '-', W // 2)}':y=0:eval=frame[{tag}o1];"
                         f"[{tag}o1]{halves[1]}overlay=x='{W // 2}+{snap_x(shot, '', W // 2)}':y=0:eval=frame,{lift}{GRADE}"
                         f",drawbox=x={W // 2 - 3}:y=0:w=6:h={H}:color=black:t=fill:enable='{locked(shot)}'"
                         f",drawbox=x={W // 2 - 3}:y=0:w=6:h={H}:color={ACCENT}:t=fill:enable='between(t,{0.7 * d:.3f},{d + 0.2:.3f})'")
            else:
                chain = f"{''.join(halves)}hstack=inputs=2,{lift}{GRADE},drawbox=x={W // 2 - 3}:y=0:w=6:h={H}:color=black:t=fill"
            if shot.dip:
                chain += ",fade=in:st=0:d=0.25"
            for side, label in enumerate(shot.labels):
                if stacked:  # right of each band's totals line (its empty end)
                    chain += (f",drawtext=fontfile='{caption_font}':text='{esc(label)}':x={(W + band_w) // 2 - 24}-tw:y={tops[side] + 30}:fontsize=36"
                              f":fontcolor=white:shadowcolor=black@0.7:shadowx=2:shadowy=2")
                    continue
                if hud:  # a name tag low left on each screen, shown once they are in place
                    chain += "," + hud_tag(label, side * W // 2 + 48, H - 150, color=YELLOW if side else ACCENT, enable=locked(shot))
                    continue
                chain += (f",drawtext=fontfile='{caption_font}':text='{esc(label)}':x={side * W // 2}+({W // 2}-tw)/2:y={H - 110}:fontsize=34"
                          f":fontcolor=white:shadowcolor=black@0.7:shadowx=2:shadowy=2")
            filters.append(caption(shot, chain) + f",format=yuv420p,setsar=1[{tag}v]")
            # The host's sound, the partner's under it (the same moment).
            filters.append(f"{sounds[0]}{sounds[1]}amix=inputs=2:weights='1 0.5':normalize=0[{tag}a]")
        else:
            v, a = single(n_shot, shot, tag)
            lift = f"eq=gamma={shot.gamma:.2f}," if shot.gamma != 1.0 else ""
            chain = f"{v}{lift}{GRADE}"
            if shot.flash:
                chain += ",fade=in:st=0:d=0.15:color=white"
            if shot.dip:
                chain += ",fade=in:st=0:d=0.25"
            if shot.over:
                # The name over the picture, a dark band under it; gone by 2.3 s.
                on = "enable='lt(t,2.3)'"
                fade = "alpha='if(gt(t,1.9),(2.3-t)/0.4,1)'"
                chain += (f",drawbox=x=0:y=ih/2-170:w=iw:h=300:color=0x07090c@0.55:t=fill:{on}"
                          f",drawtext=fontfile='{title_font}':text='tandem':x=(w-tw)/2:y=h/2-150:fontsize=150:fontcolor=white:{fade}:{on}"
                          f",drawtext=fontfile='{caption_font}':text='{esc(shot.over)}':x=(w-tw)/2:y=h/2+40:fontsize=56:fontcolor=white:{fade}:{on}")
            filters.append(caption(shot, chain) + f",format=yuv420p,setsar=1[{tag}v]")
            filters.append(f"{a}anull[{tag}a]")
        vlabels.append(f"[{tag}v]")
        alabels.append(f"[{tag}a]")

    if hud:  # the hard-cut joins: the shot before torn into its end, this one out of its start
        for n_shot, shot in enumerate(shots):
            kind, d = shot.join
            if n_shot == 0 or kind not in ("glitch", "noise"):
                continue
            fx = glitch_fx if kind == "glitch" else data_fx
            prev = shots[n_shot - 1]
            tail = JOINS[kind][1]
            filters.append(f"{vlabels[n_shot - 1]}{fx(prev.length - tail, prev.length, False, n_shot)}[j{n_shot}t]")
            vlabels[n_shot - 1] = f"[j{n_shot}t]"
            filters.append(f"{vlabels[n_shot]}{fx(0.0, d, True, n_shot)}[j{n_shot}h]")
            vlabels[n_shot] = f"[j{n_shot}h]"
    fade_in, fade_out = settings["fade_in"], settings["fade_out"]
    # The reel says what it is from its first frame: the name, small, at
    # the top of the safe area (the title card only comes at the end).
    tag = ""
    if reel:
        tag = (f"drawtext=fontfile='{title_font}':text='tandem':x={REEL_MID}-tw/2:y={REEL_CAPTION_Y + 6}:fontsize=52"
               f":fontcolor=white:shadowcolor=black@0.8:shadowx=2:shadowy=2:box=1:boxcolor=black@0.45:boxborderw=10"
               f":alpha='if(gt(t,{REEL_TAG_TIME - 0.3}),({REEL_TAG_TIME}-t)/0.3,1)':enable='lt(t,{REEL_TAG_TIME})',")
    filters.append("".join(vlabels) + f"concat=n={len(vlabels)}:v=1:a=0,format=yuv420p,{tag}"
                   + (f"fade=in:st=0:d={fade_in}," if fade_in > 0 else "")  # fade in 0: a hard start on the picture
                   + f"fade=out:st={total - fade_out:.3f}:d={fade_out}[video]")
    # The game's sound, shot by shot at its gain.
    gains = "+".join(f"{s.game}*between(t,{s.start:.3f},{s.start + s.length:.3f})" for s in shots)
    filters.append("".join(alabels) + f"concat=n={len(alabels)}:v=0:a=1,volume='0.8*({gains})':eval=frame[game]")
    music_gains = "+".join(f"{s.music}*between(t,{s.start:.3f},{s.start + s.length:.3f})" for s in shots)
    bed = os.path.join(out, "bed.wav")
    music(shots, settings, total, bed)
    bed_index = add_input(bed)
    filters.append(f"[game]asplit=2[game1][game2]")
    filters.append(f"[{bed_index}:a]atrim=duration={total:.3f},volume='0.6*({music_gains})':eval=frame[bed]")
    filters.append("[game1][bed]amix=inputs=2:normalize=0:duration=first[mixed]")
    for label in ("mixed", "game2"):
        filters.append(f"[{label}]afade=in:st=0:d={max(fade_in, 0.02)},afade=out:st={total - fade_out:.3f}:d={fade_out}[{label}f]")
    graph = ";\n".join(filters)
    with open(os.path.join(out, "graph.txt"), "w", encoding="utf-8") as f:
        f.write(graph + "\n")
    master = os.path.join(out, "master.mkv")
    # One pass for the picture (both versions share it), the two mixes
    # kept lossless; then each mix to -14 LUFS (two passes of loudnorm).
    # SHOWCASE_THREADS (4): the laptop's heavy-command slots allow 4.
    threads = os.environ.get("SHOWCASE_THREADS", "4")
    # One decoding thread per clip: some twenty clips at once.
    decoded = [x for k in range(0, len(inputs), 2) for x in ("-threads", "1", inputs[k], inputs[k + 1])]
    run(["ffmpeg", "-hide_banner", "-loglevel", "warning", "-y", "-filter_complex_threads", threads, *decoded,
         "-/filter_complex", os.path.join(out, "graph.txt"),
         "-map", "[video]", "-map", "[mixedf]", "-map", "[game2f]",
         "-c:v", "libx264", "-preset", os.environ.get("SHOWCASE_PRESET", "slow"), "-crf", "16",
         "-profile:v", "high", "-pix_fmt", "yuv420p", "-r", str(FPS),
         "-threads", threads, "-c:a", "flac", "-t", f"{total:.3f}", master])
    base = os.environ.get("SHOWCASE_NAME", "tandem-0.4.0-trailer")
    for stream, name in ((1, base + ".mp4"), (2, base + "-nomusic.mp4")):
        measured = subprocess.run(
            ["ffmpeg", "-hide_banner", "-nostats", "-i", master, "-map", f"0:{stream}",
             "-af", "loudnorm=I=-14:TP=-1:LRA=11:print_format=json", "-f", "null", "-"],
            check=True, capture_output=True, text=True).stderr
        m = json.loads(measured[measured.rindex("{"):measured.rindex("}") + 1])
        loudnorm = (f"loudnorm=I=-14:TP=-1:LRA=11:measured_I={m['input_i']}:measured_TP={m['input_tp']}"
                    f":measured_LRA={m['input_lra']}:measured_thresh={m['input_thresh']}:offset={m['target_offset']}:linear=true")
        run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-i", master,
             "-map", "0:v", "-map", f"0:{stream}", "-c:v", "copy",
             "-af", f"{loudnorm},aresample={RATE}", "-c:a", "aac", "-b:a", "192k",
             "-movflags", "+faststart", os.path.join(out, name)])
        print(os.path.join(out, name))


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    verb, args = sys.argv[1], sys.argv[2:]
    timeline = os.environ.get("SHOWCASE_TIMELINE", os.path.join(HERE, "timeline.txt"))
    shots, settings, total = read_timeline(timeline)
    if verb == "cuts":
        for shot in shots:
            print(f"{shot.start:6.2f} {shot.kind:5} {' '.join(shot.clips) or '-'} {shot.caption}")
        print(f"{total:6.2f} end")
    elif verb == "music":
        music(shots, settings, total, args[0] if args else os.path.join(ROOT, ".cache/showcase/out/bed.wav"))
    elif verb == "placeholders":
        placeholders(shots, args[0] if args else os.path.join(ROOT, ".cache/showcase/placeholders"))
    elif verb == "edit":
        options = {"--clips": ".cache/showcase/clips", "--placeholders": ".cache/showcase/placeholders",
                   "--out": ".cache/showcase/out"}
        while args:
            key = args.pop(0)
            if key not in options or not args:
                sys.exit("edit [--clips DIR] [--placeholders DIR] [--out DIR]")
            options[key] = args.pop(0)
        paths = {k: v if os.path.isabs(v) else os.path.join(ROOT, v) for k, v in options.items()}
        edit(shots, settings, total, paths["--clips"], paths["--placeholders"], paths["--out"])
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
