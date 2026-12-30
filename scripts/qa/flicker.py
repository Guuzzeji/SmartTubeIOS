#!/usr/bin/env python3
"""Finds flicker in a simulator recording: colour, text or layout that changes and
snaps back within a few frames (A, B, A). A normal transition (A to B) is not reported.

  scripts/qa/flicker.py <recording.mp4> [out-dir]   # default out-dir: flicker/ beside the video
  scripts/qa/flicker.py --self-test

Prints one line per event and saves its before/flash/after frames. Events are leads, not
verdicts: playing video and fast scrolling also match, so look at the frames.
"""
import shutil
import subprocess
import sys
from collections import deque
from pathlib import Path

FPS = 60
W, H = 60, 130  # comparison grid; one cell is about 7 pt
WINDOW = 12  # frames (0.2 s) within which a change must snap back to count
CHANGE = 24  # 0-255 step of a colour channel that counts as a change
SAME = 8  # largest difference that still counts as "back to the original"
MIN_CELLS = 6  # ignore smaller spots, such as a text cursor


def flashes(frames):
    """Yields (before, flash, after, cells, box) with frame indexes and a grid box."""
    window = deque()  # (index, frame) of the last distinct frames; repeats are collapsed
    for i, frame in enumerate(frames):
        if window and frame == window[-1][1]:
            continue
        window.append((i, frame))
        # Keep the newest frame older than the window: it was on screen until the next one.
        while len(window) > 2 and window[1][0] < i - WINDOW:
            window.popleft()
        if len(window) < 3:
            continue
        for k in range(len(window) - 2, 0, -1):
            before, (j, flash) = window[k - 1][1], window[k]
            if i - j > WINDOW:
                break
            cells = {
                n // 3
                for n, (a, b, c) in enumerate(zip(before, flash, frame))
                if abs(a - b) > CHANGE and abs(a - c) <= SAME
            }
            if len(cells) >= MIN_CELLS:
                xs, ys = [c % W for c in cells], [c // W for c in cells]
                yield j - 1, j, i, len(cells), (min(xs), min(ys), max(xs) + 1, max(ys) + 1)
                break


def merge(events):
    """Joins events that overlap in time; keeps the frames of the largest one."""
    merged = []
    for event in events:
        if merged and event[1] - merged[-1][1] <= WINDOW:
            best = max(merged[-1][0], event, key=lambda e: e[3])
            merged[-1] = (best, event[2])
        else:
            merged.append((event, event[2]))
    return [event for event, _ in merged]


def read_frames(video):
    size = W * H * 3
    cmd = ["ffmpeg", "-loglevel", "error", "-i", str(video), "-vf", f"fps={FPS},scale={W}:{H}:flags=area"]
    with subprocess.Popen([*cmd, "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], stdout=subprocess.PIPE) as proc:
        while len(frame := proc.stdout.read(size)) == size:
            yield frame
    if proc.returncode:
        sys.exit(f"ffmpeg failed on {video}")


def self_test():
    def screen(value, rows=range(0)):
        return bytes(value if n // 3 // W in rows else 200 for n in range(W * H * 3))

    base, flash, other = screen(0), screen(20, range(10, 14)), screen(90, range(10, 14))
    assert len(merge(flashes([base] * 30 + [flash] + [base] * 30))) == 1, "one-frame flash"
    assert len(merge(flashes([base] * 30 + [flash, other] + [base] * 30))) == 1, "flash of two states"
    assert len(merge(flashes(([base] * 30 + [flash] * 2) * 2 + [base]))) == 2, "two separate flashes"
    assert not merge(flashes([base] * 30 + [other] * 30)), "plain change"
    assert not merge(flashes([base] * 30 + [other] * 30 + [base] * 30)), "slow there-and-back"
    fade = [screen(200 - 5 * n, range(10, 14)) for n in range(30)]
    assert not merge(flashes(fade)), "fade"
    print("ok")


def main():
    if sys.argv[1:] == ["--self-test"]:
        return self_test()
    if len(sys.argv) not in (2, 3):
        sys.exit(__doc__)
    video = Path(sys.argv[1])
    out = Path(sys.argv[2]) if len(sys.argv) == 3 else video.parent / "flicker"
    out.mkdir(parents=True, exist_ok=True)
    for old in out.glob("flash-*.png"):
        old.unlink()
    events = merge(flashes(read_frames(video)))
    for n, (before, flash, after, cells, (x0, y0, x1, y1)) in enumerate(events, 1):
        area = f"x {x0 * 100 // W}-{x1 * 100 // W}%, y {y0 * 100 // H}-{y1 * 100 // H}%"
        print(f"[flicker] {n:02d} at {flash / FPS:.2f}s for {after - flash} frame(s), {area}, {cells} cells")
    # One decode for every frame, so many events do not mean many ffmpeg runs.
    wanted = sorted({f for event in events for f in event[:3]})
    if wanted:
        select = "+".join(f"eq(n\\,{f})" for f in wanted)
        subprocess.run(
            ["ffmpeg", "-loglevel", "error", "-y", "-i", str(video), "-vf", f"fps={FPS},select={select},scale=402:-1",
             "-fps_mode", "passthrough", str(out / "raw-%04d.png")], check=True)
        raw = dict(zip(wanted, sorted(out.glob("raw-*.png"))))
        for n, event in enumerate(events, 1):
            for f, name in zip(event, ("a-before", "b-flash", "c-after")):
                shutil.copy(raw[f], out / f"flash-{n:02d}-{name}.png")
        for path in raw.values():
            path.unlink()
    print(f"[flicker] {len(events)} event(s); frames: {out}")


if __name__ == "__main__":
    main()
