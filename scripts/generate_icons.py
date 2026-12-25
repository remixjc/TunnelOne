#!/usr/bin/env python3
# /// script
# dependencies = ["pillow>=11", "resvg-py>=0.2"]
# ///
"""Render the website SVG for macOS and Windows with uv run scripts/generate_icons.py."""
from io import BytesIO
import json
from pathlib import Path
from PIL import Image
from resvg_py import svg_to_bytes

root = Path(__file__).resolve().parents[1]
app = root / "Sources/WireGuardApp"
assets = app / "UI/macOS/Assets.xcassets"
source = (root / "website/assets/icon.svg").read_bytes()
(app / "Resources/TunnelOneUI/icon.svg").write_bytes(source)


def render(svg, size):
    data = svg_to_bytes(svg_string=svg, width=size * 4, skip_system_fonts=True)
    return Image.open(BytesIO(data)).convert("RGBA").resize((size, size), Image.Resampling.LANCZOS)


def icon(size, inset=0):
    image = Image.new("RGBA", (size, size))
    image.alpha_composite(render(source.decode(), size - inset * 2), (inset, inset))
    return image


icons = assets / "AppIcon.appiconset"
for item in json.loads((icons / "Contents.json").read_text())["images"]:
    size = int(float(item["size"].split("x")[0]) * float(item["scale"].rstrip("x")))
    icon(size, round(size * 0.09)).save(icons / item["filename"])

sizes = [(s, s) for s in (16, 20, 24, 32, 40, 48, 64, 128, 256)]
icon(256).save(root / "Windows/TunnelOne.Windows/app.ico", sizes=sizes,
               append_images=[icon(s) for s, _ in sizes[:-1]])

# At 22 pt, inset both tails and widen the gap so the lanes remain
# distinguishable without color. Light the lanes first, then the arrow.
status_paths = (
    "M8 64Q27 42 48 38Q59 36 68 29L76 37Q68 44 52 48Q30 56 15 84Z",
    "M26 88C28 65 49 55 64 48Q74 43 79 37L85 44C65 59 45 61 44 88Z",
    "M55 14H92V51Z",
)
for state, opacity in {
    "": (1, 1, 1), "Dimmed": (.46, .46, .46),
    "Dot1": (1, .25, .25), "Dot2": (1, 1, .25), "Dot3": (1, 1, 1)
}.items():
    directory = assets / f"StatusBarIcon{state}.imageset"
    for item in json.loads((directory / "Contents.json").read_text())["images"]:
        size = 22 * int(item["scale"].rstrip("x"))
        shapes = "".join(f'<path d="{d}" opacity="{alpha}"/>' for d, alpha in zip(status_paths, opacity))
        svg = f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">{shapes}</svg>'
        render(svg, size).save(directory / item["filename"])
print("Rendered TunnelOne icons for macOS and Windows.")
