"""python3 kit/sheets.py <model>: lays the rendered frames out as one labelled PNG per sheet."""

import json
import sys
from pathlib import Path

from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from kit import common  # noqa: E402

PAD, LABEL = 6, 16


def cell(frames, item):
    image = Image.open(frames / item["file"]).convert("RGB")
    zoom = item.get("zoom", 1)
    return image.resize((image.width * zoom, image.height * zoom), Image.NEAREST)


def sheet(frames, rows, path):
    images = [[(cell(frames, item), item["label"]) for item in row] for row in rows]
    widths = [sum(max(i.width, 110) + PAD for i, _ in row) + PAD for row in images]
    heights = [max(i.height for i, _ in row) + LABEL + PAD for row in images]
    canvas = Image.new("RGB", (max(widths), sum(heights) + PAD), (32, 32, 36))
    draw = ImageDraw.Draw(canvas)
    y = PAD
    for row, height in zip(images, heights):
        x = PAD
        for image, label in row:
            draw.text((x, y), label, fill=(235, 235, 235))
            canvas.paste(image, (x, y + LABEL))
            x += max(image.width, 110) + PAD
        y += height
    canvas.save(path)
    print("sheet:", path)


def main():
    out = common.REVIEW / common.check_name(sys.argv[1])
    frames = out / "frames"
    manifest = json.loads((frames / "manifest.json").read_text())
    for name in ("turntable", "animations", "target"):
        (out / f"{name}.png").unlink(missing_ok=True)
    for name, rows in manifest.items():
        sheet(frames, rows, out / f"{name}.png")


if __name__ == "__main__":
    main()
