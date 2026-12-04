"""Composes the App Store screenshots (6.9", 1320 x 2868) from raw simulator captures.

Raw captures come from the `store-screenshots` branch (.github/workflows/store-screenshots.yml).

Usage: python scripts/compose_store_shots.py <raw_dir> <out_dir>
"""

from __future__ import annotations

import pathlib
import sys

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = pathlib.Path(__file__).resolve().parents[1]
SERIF = ROOT / "Tideline/Resources/Fonts/InstrumentSerif-Regular.ttf"
SERIF_ITALIC = ROOT / "Tideline/Resources/Fonts/InstrumentSerif-Italic.ttf"
SANS = "/usr/share/fonts/opentype/inter/Inter-Regular.otf"
MONO = "/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf"

W, H = 1320, 2868
ABYSS = (4, 7, 12)
TIDE = (79, 227, 210)
BONE = (236, 232, 223)
MIST = (201, 206, 216)
FRAME = (31, 42, 58)

# (raw file, kicker, headline line 1, line 2 before accent, accent word, line 2 after accent, subtitle)
SHOTS = [
    ("01-island.png", "ABOVE WATER", "Your week,", "as an ", "island", ".",
     "Every task as terrain, with today's waterline drawn through it."),
    ("03-task-detail.png", "EVERY TASK UP CLOSE", "Why it stands", "", "there", ".",
     "What lifts it, when it floods, and what would keep it dry."),
    ("05-atlas.png", "ATLAS", "Every job is", "an ", "island", ".",
     "Look up 900+ occupations against the same tide as yours."),
    ("04-planner.png", "ABOVE WATER PRO", "Plan your", "", "climb", ".",
     "With Pro: move hours to higher ground and watch your horizon."),
    ("06-forecast-pro.png", "ABOVE WATER PRO", "Watch the", "", "tide", " come in.",
     "With Pro: forecast to 2030 under Drift, Trend and FOOM."),
    ("08-checkin.png", "WEEK BY WEEK", "Log your", "", "week", ".",
     "One minute a week: where your hours went, and how the island moved."),
    ("02-reveal.png", "YOUR WATERLINE", "How much is", "", "underwater", "?",
     "The share of your hours AI can already do end to end."),
]


def wrap(draw: ImageDraw.ImageDraw, text: str, font: ImageFont.FreeTypeFont, width: int) -> list[str]:
    lines, line = [], ""
    for word in text.split():
        trial = f"{line} {word}".strip()
        if draw.textlength(trial, font=font) <= width:
            line = trial
        else:
            lines.append(line)
            line = word
    return lines + [line]


def compose(raw: pathlib.Path, spec: tuple) -> Image.Image:
    _, kicker, line1, pre, accent, post, subtitle = spec
    canvas = Image.new("RGB", (W, H), ABYSS)

    # Soft tide glow behind the device.
    glow = Image.new("RGB", (W, H), ABYSS)
    ImageDraw.Draw(glow).ellipse((60, 1100, W - 60, 2500), fill=(10, 52, 56))
    canvas = Image.blend(canvas, glow.filter(ImageFilter.GaussianBlur(220)), 1.0)
    draw = ImageDraw.Draw(canvas)

    mono = ImageFont.truetype(MONO, 30)
    serif = ImageFont.truetype(str(SERIF), 156)
    serif_i = ImageFont.truetype(str(SERIF_ITALIC), 156)
    sans = ImageFont.truetype(SANS, 46)

    x = 110
    draw.text((x, 170), " ".join(kicker).replace("   ", "    "), font=mono, fill=TIDE)
    draw.text((x, 230), line1, font=serif, fill=BONE)
    y2 = 230 + 165
    cx = x
    for text, font, color in ((pre, serif, BONE), (accent, serif_i, TIDE), (post, serif, BONE)):
        if text:
            draw.text((cx, y2), text, font=font, fill=color)
            cx += draw.textlength(text, font=font)
    y = y2 + 215
    for line in wrap(draw, subtitle, sans, W - 2 * x):
        draw.text((x, y), line, font=sans, fill=MIST)
        y += 62

    # Device: the raw capture, rounded and framed, bleeding off the bottom edge.
    shot = Image.open(raw).convert("RGB")
    dw = 1010
    dh = round(shot.height * dw / shot.width)
    shot = shot.resize((dw, dh), Image.LANCZOS)
    radius, border = 92, 8
    top = max(y + 70, 900)
    left = (W - dw) // 2
    frame = Image.new("RGB", (dw + 2 * border, dh + 2 * border), FRAME)
    fmask = Image.new("L", frame.size, 0)
    ImageDraw.Draw(fmask).rounded_rectangle((0, 0, frame.width - 1, frame.height - 1), radius + border, fill=255)
    canvas.paste(frame, (left - border, top - border), fmask)
    smask = Image.new("L", shot.size, 0)
    ImageDraw.Draw(smask).rounded_rectangle((0, 0, dw - 1, dh - 1), radius, fill=255)
    canvas.paste(shot, (left, top), smask)
    return canvas


def main() -> None:
    raw_dir, out_dir = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
    out_dir.mkdir(parents=True, exist_ok=True)
    for i, spec in enumerate(SHOTS, 1):
        out = out_dir / f"{i:02d}-{spec[0].split('-', 1)[1]}"
        compose(raw_dir / spec[0], spec).save(out, optimize=True)
        print(out)


if __name__ == "__main__":
    main()
