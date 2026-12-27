#!/usr/bin/env python3
"""Draws how many test requests each version gets right. Every version has to get the same ones.

python3 progress.py                reads progress.json next to this file
python3 progress.py OTHER.json     reads another file

For a new version, add a line under "points" and run this again. It writes progress.svg for light pages and progress-dark.svg for dark ones.
"""
import json, math, sys
from datetime import date
from html import escape
from pathlib import Path

HERE = Path(__file__).resolve().parent
WIDTH, HEIGHT, LEFT, RIGHT, TOP, BOTTOM = 600, 338, 0, 584, 98, 272
SMALL, TEXT, BIG = 18, 21, 40  # A phone shows the picture at a little over half its size, so 18 is the smallest that can still be read there.
FONT = "-apple-system, BlinkMacSystemFont, 'Segoe UI', 'Noto Sans', Helvetica, Arial, sans-serif"
LOOKS = {
    "progress.svg": {"paper": "#ffffff", "ink": "#1f2328", "soft": "#59636e", "grid": "#d1d9e0", "line": "#168868", "below": "#e3f1ed"},
    "progress-dark.svg": {"paper": "#0d1117", "ink": "#f0f6fc", "soft": "#9198a1", "grid": "#3d444d", "line": "#1db58a", "below": "#0f2525"},
}


def wide(text):
    """About how much room a small text takes. Nothing here can measure the real letters."""
    return sum(0.33 if c in "fijlrt .,-'" else 0.62 for c in text) * SMALL


def drop(x, y, body=10.5):
    """The app's drop of light, with its round part on the point."""
    tip, high = body * 0.2, body * 1.73
    lean = (body - tip) / high
    side = math.sqrt(1 - lean * lean)
    low, up = y - body * lean, y - high - tip * lean
    return (f"M{x - body * side:.1f} {low:.1f}L{x - tip * side:.1f} {up:.1f}A{tip:.1f} {tip:.1f} 0 0 1 {x + tip * side:.1f} {up:.1f}"
            f"L{x + body * side:.1f} {low:.1f}A{body} {body} 0 1 1 {x - body * side:.1f} {low:.1f}Z")


def draw(data, look):
    points = data["points"]
    last = len(points) - 1
    if last < 1: sys.exit("A line needs two versions.")
    days = [date.fromisoformat(p["date"]) for p in points]
    dates = [f"{d:%b} {d.day if days[0].year == days[-1].year else d.year}" for d in days]
    names, rights = [str(p["version"]) for p in points], [p["right"] for p in points]
    gap = (RIGHT - LEFT - 10) / last
    xs, ys = [RIGHT - gap * (last - i) for i in range(last + 1)], [BOTTOM - (BOTTOM - TOP) * right / max(rights) for right in rights]  # The floor is zero, so twice as much right is twice as high.

    def text(x, y, words, size=SMALL, color="soft", anchor="start", more=""):
        return f'<text x="{x:.1f}" y="{y:.1f}" font-size="{size}" fill="{look[color]}" text-anchor="{anchor}"{more}>{escape(words)}</text>'

    def label(i):
        """Where the name of a version goes: under its point, or up to the edge for the first and the last. And the room it takes there."""
        room = max(wide(names[i]), wide(dates[i]))
        if i == 0: return LEFT, "start", LEFT, LEFT + room
        if i == last: return WIDTH, "end", WIDTH - room, WIDTH
        return xs[i], "middle", xs[i] - room / 2, xs[i] + room / 2

    # As many versions get their name as fit, evenly spaced and counted back from the newest.
    for step in range(1, last + 1):
        named = [0, *reversed(range(last, 0, -step))]
        if len(named) > 2 and label(named[1])[2] - label(0)[3] < SMALL: del named[1]
        if all(label(b)[2] - label(a)[3] >= SMALL for a, b in zip(named, named[1:])): break

    # The first number stands below the line, or above it where the line is too low for that.
    near = [ys[0] + (ys[1] - ys[0]) * min(52 / gap, 1), *(y for x, y in zip(xs, ys) if x < xs[0] + 52)]
    isBelow = max(near) + 26 < BOTTOM - 5
    start = max(near) + 26 if isBelow else min(near) - 13
    bold, halo = ' font-weight="600"', f' stroke="{look["below" if isBelow else "paper"]}" stroke-width="6" stroke-linejoin="round" paint-order="stroke"'
    title = "Right next steps on our test bench"
    line = "L".join(f"{x:.1f} {y:.1f}" for x, y in zip(xs, ys))
    parts = [
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {WIDTH} {HEIGHT}" width="{WIDTH}" height="{HEIGHT}" font-family="{FONT}" role="img" aria-labelledby="name more">',
        f'<title id="name">{title}</title>',
        f'<desc id="more">{escape(f"{names[0]}: {rights[0]}. {names[-1]}: {rights[-1]}.")}</desc>',
        '<defs><linearGradient id="drop" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#7be37a"/><stop offset=".5" stop-color="#1db58a"/><stop offset="1" stop-color="#0b6fa8"/></linearGradient></defs>',
        text(0, 33, title, TEXT, "ink", more=bold), text(0, 60, "Draft numbers" if data.get("draft") else ""),
        text(WIDTH, 35, str(rights[-1]), BIG, "ink", "end", bold), text(WIDTH, 60, f"up from {rights[0]}", anchor="end"),
    ]
    parts.append(f'<path d="M{xs[0]:.1f} {BOTTOM}L{line}L{xs[-1]:.1f} {BOTTOM}Z" fill="{look["below"]}"/>')
    # The floor, and where it started, so the way up can be seen at the end.
    parts.append(f'<path d="M{LEFT} {BOTTOM}H{WIDTH}" stroke="{look["grid"]}"/>')
    parts.append(f'<path d="M{xs[0]:.1f} {ys[0]:.1f}H{WIDTH}" stroke="{look["soft"]}" stroke-dasharray="2 5"/>')
    parts.append(f'<path d="M{line}" fill="none" stroke="{look["line"]}" stroke-width="3" stroke-linejoin="round" stroke-linecap="round"/>')
    for i in range(last):
        # Closer together, the dots would hide the line. Then only the versions with a name have one.
        if gap >= 28 or i in named: parts.append(f'<circle cx="{xs[i]:.1f}" cy="{ys[i]:.1f}" r="5" fill="{look["line"]}" stroke="{look["paper"]}" stroke-width="2"/>')
    parts += [f'<path d="{drop(xs[-1], ys[-1])}" fill="url(#drop)" stroke="{look["paper"]}" stroke-width="4" paint-order="stroke" stroke-linejoin="round"/>',
              text(xs[0] + 8, start, str(rights[0]), TEXT, more=halo)]
    for i in named:
        x, anchor, _, _ = label(i)
        parts += [f'<path d="M{xs[i]:.1f} {BOTTOM}v6" stroke="{look["soft"]}"/>', text(x, BOTTOM + 30, names[i], color="ink", anchor=anchor), text(x, BOTTOM + 54, dates[i], anchor=anchor)]
    return "\n".join([*parts, "</svg>\n"])


data = json.loads(Path(sys.argv[1] if len(sys.argv) > 1 else HERE / "progress.json").read_text())
for name, look in LOOKS.items():
    (HERE / name).write_text(draw(data, look))
    print(f"{name}: {len(data['points'])} versions, the newest gets {data['points'][-1]['right']} right")
