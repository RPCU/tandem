"""marks.py VIDEO [FPS [START LEN]]: scan a finished cut (or a clip), every frame at FPS
(10) at full size, for the partner-marker faults of the filming builds before
rc-041f (#1133): the raw "{0, number, 0}M" text under the name, and a name
label shown twice. Template matching (marks/*.png, cut from 1920x1080 clips) on
a yellowness / cyan-ness image, each template at several magnifications since
a cut scales its shots (zooms, reel crops, framed splits). Prints the spans
with raw text, doubled labels, near-misses (raw 0.60-0.70) to look at by eye,
and the best scores. A step of the check list before a cut is called final,
beside looking at every shot at full size: it finds only these marks."""
import os
import subprocess
import sys

import cv2
import numpy as np

MARKS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "marks")
FFMPEG = os.environ["FFMPEG"]
# A cut shows its shots from 0.9 (a reel's panel) to 2.3 times (a framed
# menu) their size; under 0.77 the marks are too small to tell from the
# boss bar's letters (false hits at 0.55, 2026-12-24).
MAGS = [0.77, 0.9, 1.0, 1.12, 1.27, 1.45, 1.65, 1.9, 2.2, 2.55, 2.9]


def yellow(img):
    b, g, r = [c.astype(np.int16) for c in cv2.split(img)]
    return np.clip((r + g) // 2 - b, 0, 255).astype(np.uint8)


def cyan(img):
    b, g, r = [c.astype(np.int16) for c in cv2.split(img)]
    return np.clip((g + b) // 2 - r, 0, 255).astype(np.uint8)


BASE = {
    # name: (template, channel, threshold); raw.png: call-58-partner at 12.4 s,
    # rook-label.png: boss-78-ours at 3.0 s, nova-label.png: call-58-partner.
    "raw": (cv2.imread(f"{MARKS}/raw.png"), yellow, 0.70),
    "Rook-label": (cv2.imread(f"{MARKS}/rook-label.png"), yellow, 0.75),
    "NOVA-label": (cv2.imread(f"{MARKS}/nova-label.png"), cyan, 0.75),
}
TEMPLATES = []  # (name, mag, template channel, fn, thr)
for name, (img, fn, thr) in BASE.items():
    for m in MAGS:
        t = cv2.resize(img, None, fx=m, fy=m, interpolation=cv2.INTER_AREA if m < 1 else cv2.INTER_CUBIC)
        TEMPLATES.append((name, m, fn(t), fn, thr))


def peaks(score, thr, w, h):
    out = []
    s = score.copy()
    while True:
        _, mx, _, loc = cv2.minMaxLoc(s)
        if mx < thr:
            return out
        out.append((loc, mx))
        x, y = loc
        s[max(0, y - h):y + h, max(0, x - w):x + w] = 0


def spans(times, step):
    if not times:
        return "none"
    out, a, b = [], times[0], times[0]
    for t in times[1:]:
        if t - b > step * 1.5:
            out.append((a, b))
            a = t
        b = t
    out.append((a, b))
    return ", ".join(f"{a:.1f}-{b + step:.1f} s" for a, b in out)


def main():
    video = sys.argv[1]
    fps = float(sys.argv[2]) if len(sys.argv) > 2 else 10.0
    start = float(sys.argv[3]) if len(sys.argv) > 4 else 0.0
    span = ["-t", sys.argv[4]] if len(sys.argv) > 4 else []
    probe = subprocess.run([os.path.join(os.path.dirname(FFMPEG), "ffprobe"), "-v", "error", "-select_streams", "v:0",
                            "-show_entries", "stream=width,height", "-of", "csv=p=0", video],
                           capture_output=True, text=True, check=True).stdout.strip().split(",")
    w, h = int(probe[0]), int(probe[1])
    proc = subprocess.Popen([FFMPEG, "-v", "error", "-threads", "4", "-ss", f"{start}", "-i", video, *span, "-vf", f"fps={fps}",
                             "-f", "rawvideo", "-pix_fmt", "bgr24", "-"], stdout=subprocess.PIPE)
    n = 0
    raw, maybe, dbl, best = [], [], [], {}
    where = []
    while True:
        buf = proc.stdout.read(w * h * 3)
        if len(buf) < w * h * 3:
            break
        img = np.frombuffer(buf, np.uint8).reshape(h, w, 3)
        t = start + n / fps
        chans = {}
        hit, near = None, False
        for name, m, tp, fn, thr in TEMPLATES:
            ch = chans.setdefault(fn.__name__, fn(img))
            if tp.shape[0] > h or tp.shape[1] > w:
                continue
            score = cv2.matchTemplate(ch, tp, cv2.TM_CCOEFF_NORMED)
            mx = float(score.max())
            key = name
            if mx > best.get(key, (0, 0))[0]:
                best[key] = (mx, m)
            if name == "raw":
                if mx >= thr and (hit is None or mx > hit[1]):
                    _, _, _, loc = cv2.minMaxLoc(score)
                    hit = (m, mx, loc)
                elif 0.60 <= mx < thr:
                    near = True
            else:
                found = peaks(score, thr, tp.shape[1], tp.shape[0])
                if len(found) > 1:
                    dbl.append((t, name, m, [f[0] for f in found]))
        if hit:
            raw.append(t)
            where.append((t, hit))
        elif near:
            maybe.append(t)
        n += 1
    proc.wait()
    step = 1 / fps
    print(f"{os.path.basename(video)} {w}x{h}: {n} frames at {fps:g} fps")
    print(f"  raw text: {spans(raw, step)} ({len(raw)} frames)")
    for t, (m, mx, loc) in sorted(where, key=lambda w: -w[1][1])[:12]:  # the surest first
        print(f"    raw at {t:.1f} s, mag {m}, score {mx:.2f}, x {loc[0]} y {loc[1]}")
    dt = sorted(set(d[0] for d in dbl))
    print(f"  doubled label: {spans(dt, step)} ({len(dt)} frames)")
    for t, name, m, locs in dbl[:10]:
        print(f"    {name} twice at {t:.1f} s, mag {m}: {locs[:4]}")
    print(f"  near-misses (raw 0.60-0.70, look): {spans(maybe, step)}")
    print("  best " + " ".join(f"{k}={v[0]:.2f}@{v[1]}" for k, v in best.items()), flush=True)


main()
