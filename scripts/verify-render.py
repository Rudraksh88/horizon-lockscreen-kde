#!/usr/bin/env python3
"""Run with an OpenGL-capable display, or under xvfb-run with Mesa llvmpipe."""
from pathlib import Path
import os
import subprocess
import tempfile

from PIL import Image, ImageChops, ImageDraw

PROJECT = Path(__file__).resolve().parents[1]
APP = PROJECT / "build/horizon-preview"
CAPTURES = PROJECT / "captures"
CAPTURES.mkdir(exist_ok=True)
ENV = os.environ | {
    "QT_LOGGING_RULES": "*.debug=false;*.info=true;*.warning=true;*.critical=true",
}


def run(*args, expected=0):
    result = subprocess.run([str(APP), *args], env=ENV, text=True,
                            capture_output=True, timeout=18)
    if result.returncode != expected:
        raise AssertionError(f"{args}: exit {result.returncode}\n{result.stderr}")
    for error in ("ReferenceError", "TypeError", "Binding loop", "Cannot assign", "Failed to load"):
        if error in result.stderr:
            raise AssertionError(result.stderr)
    return result


for position, name in ((0, "desktop"), (0.36, "transition"), (0.68, "settling"), (1, "locked")):
    run("--progress", str(position), "--capture", str(CAPTURES / f"{name}.png"))

run("--progress", "0.36", "--flat", "--capture", str(CAPTURES / "flat.png"))
run("--progress", "1", "--studio", "--capture", str(CAPTURES / "studio.png"))

desktop = Image.open(CAPTURES / "desktop.png").convert("RGB")
mid = Image.open(CAPTURES / "transition.png").convert("RGB")
locked = Image.open(CAPTURES / "locked.png").convert("RGB")
assert ImageChops.difference(desktop, mid).getbbox(), "Transition did not change the rendered scene"
assert ImageChops.difference(mid, locked).getbbox(), "Lock endpoint did not change the scene"
assert ImageChops.difference(mid, Image.open(CAPTURES / "flat.png").convert("RGB")).getbbox(), "Horizon toggle had no effect"

# An entirely different source wallpaper must leave the locked frame identical.
# This checks the actual shader endpoint, not a second copy of its formula.
# Render the shader alone: glyph batching can introduce 1–2 LSB differences
# in text antialiasing when the source scene changes, unrelated to the mask.
with tempfile.TemporaryDirectory(prefix="horizon-render-") as directory:
    alternate = Path(directory) / "alternate.png"
    Image.new("RGB", (1280, 800), "#ff00ff").save(alternate)
    capture = Path(directory) / "locked.png"
    baseline = Path(directory) / "baseline.png"
    run("--progress", "1", "--background-only", "--capture", str(baseline))
    run("--progress", "1", "--background-only", "--wallpaper", str(alternate), "--capture", str(capture))
    alternate_locked = Image.open(capture).convert("RGB")
    difference = ImageChops.difference(Image.open(baseline).convert("RGB"), alternate_locked)
    if difference.getbbox() is not None:
        alternate_locked.save(CAPTURES / "endpoint-alternate.png")
        difference.save(CAPTURES / "endpoint-difference.png")
        raise AssertionError(f"Locked endpoint differs: bounds={difference.getbbox()}, extrema={difference.getextrema()}")
    # Verify that the source texture is actually present before the transition.
    run("--progress", "0", "--wallpaper", str(alternate), "--capture", str(capture))
    assert ImageChops.difference(desktop, Image.open(capture).convert("RGB")).getbbox(), "Desktop source was not rendered"

run("--exercise")
run("--progress", "2", expected=2)
run("--progress", "nan", expected=2)
run("--wallpaper", "/nonexistent/horizon-wallpaper.png", expected=2)

sheet = Image.new("RGB", (1280, 872), "#0b111b")
draw = ImageDraw.Draw(sheet)
for index, (name, label) in enumerate((("desktop", "DESKTOP"), ("transition", "BLUR + RECEDE"), ("settling", "HORIZON WIPE"), ("locked", "LOCKSCREEN"))):
    x, y = (index % 2) * 640, (index // 2) * 436
    frame = Image.open(CAPTURES / f"{name}.png").convert("RGB").resize((640, 400), Image.Resampling.LANCZOS)
    sheet.paste(frame, (x, y + 36))
    draw.text((x + 18, y + 12), label, fill="#99adc5")
sheet.save(CAPTURES / "sequence.png")
print("PASS: GPU frames, horizon toggle, opaque lock endpoint, source rendering, animation reversal, reduced motion, CLI validation")
