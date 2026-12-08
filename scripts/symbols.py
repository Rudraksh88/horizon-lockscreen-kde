#!/usr/bin/env python3
"""Generate the greeter's SF Symbols glyphs from a local sfsymbols-svg export
(https://github.com/brendanballon/sfsymbols-svg).

Apple's symbols are not redistributed with Horizon: the build reads them from
your copy and writes white, tightly framed SVGs next to the greeter. Each
output's viewBox is the glyph's own outline, so the greeter sizes a glyph by
its visible height. `wifi.1` to `wifi.3` are the Wi-Fi symbol's dot and arcs,
each framed like the whole symbol, so they stack into signal levels."""
import argparse
from pathlib import Path
import re
import sys

SYMBOLS = [
    "keyboard", "wifi", "wifi.slash", "wifi.exclamationmark", "power",
    "battery.0percent", "battery.100percent", "bolt.fill",
    "checkmark", "chevron.left", "chevron.right", "arrow.right.circle.fill",
    "arrow.left.circle.fill", "lock.fill", "person.fill", "person.2.fill",
]
# Symbols split into their subpaths, framed like the whole symbol.
SPLIT = {"wifi": ["wifi.1", "wifi.2", "wifi.3"]}

PATH = re.compile(r"<path[^>]*\sd='([^']*)'", re.S)
SIZE = re.compile(r"<svg[^>]*width='([0-9.]+)px'[^>]*height='([0-9.]+)px'")
TOKEN = re.compile(r"[MLQCZ]|-?[0-9.]+(?:e-?[0-9]+)?")


def subpaths(d):
    """The path's subpaths, each a list of (command, points)."""
    tokens = TOKEN.findall(d)
    paths, current, i = [], [], 0
    arity = {"M": 1, "L": 1, "Q": 2, "C": 3, "Z": 0}
    while i < len(tokens):
        command = tokens[i]
        i += 1
        if command not in arity:
            raise ValueError(f"unsupported path token {command!r}")
        points = []
        for _ in range(arity[command]):
            points.append((float(tokens[i]), float(tokens[i + 1])))
            i += 2
        if command == "M" and current:
            paths.append(current)
            current = []
        current.append((command, points))
        if command == "Z":
            paths.append(current)
            current = []
    if current:
        paths.append(current)
    return paths


def outline_points(path):
    """Points along the outline: ends, and each curve sampled finely enough for
    its bounding box."""
    last = (0.0, 0.0)
    for command, points in path:
        if command in ("M", "L"):
            last = points[0]
            yield last
        elif command == "Q":
            (cx, cy), end = points
            for step in range(1, 17):
                t = step / 16
                u = 1 - t
                yield (u * u * last[0] + 2 * u * t * cx + t * t * end[0],
                       u * u * last[1] + 2 * u * t * cy + t * t * end[1])
            last = end
        elif command == "C":
            (ax, ay), (bx, by), end = points
            for step in range(1, 17):
                t = step / 16
                u = 1 - t
                yield (u ** 3 * last[0] + 3 * u * u * t * ax + 3 * u * t * t * bx + t ** 3 * end[0],
                       u ** 3 * last[1] + 3 * u * u * t * ay + 3 * u * t * t * by + t ** 3 * end[1])
            last = end


def render(path_data, height, box):
    # The export flips y about the canvas; the viewBox is in the flipped frame.
    x0, y0, x1, y1 = box
    return (f"<svg xmlns='http://www.w3.org/2000/svg' version='1.1' viewBox='{x0:.3f} {y0:.3f} {x1 - x0:.3f} {y1 - y0:.3f}' "
            f"width='{x1 - x0:.3f}' height='{y1 - y0:.3f}'>\n"
            f"<g fill-rule='nonzero' transform='scale(1,-1) translate(0,-{height})'>\n"
            f"<path fill='#ffffff' stroke='#ffffff' stroke-width='1.0' d='{path_data}'/>\n</g>\n</svg>\n")


def frame(paths, height):
    points = [(x, height - y) for path in paths for x, y in outline_points(path)]
    # Half the stroke the export draws round each outline.
    return (min(p[0] for p in points) - 0.5, min(p[1] for p in points) - 0.5,
            max(p[0] for p in points) + 0.5, max(p[1] for p in points) + 0.5)


def serialize(path):
    return " ".join(command + " " + " ".join(f"{x},{y}" for x, y in points) for command, points in path)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="the export's symbols/ directory")
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    missing = []
    for name in SYMBOLS:
        source = args.source / f"{name}.svg"
        if not source.is_file():
            missing.append(name)
            continue
        text = source.read_text()
        height = SIZE.search(text).group(2)
        data = " ".join(PATH.findall(text))
        paths = subpaths(data)
        box = frame(paths, float(height))
        (args.output / f"{name}.svg").write_text(render(data, height, box))
        for index, part in enumerate(SPLIT.get(name, [])):
            (args.output / f"{part}.svg").write_text(render(serialize(paths[index]), height, box))
    if missing:
        sys.exit(f"SF Symbols missing from {args.source}: {', '.join(missing)}")


if __name__ == "__main__":
    main()
