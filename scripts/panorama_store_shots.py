"""Panoramic App Store screenshots: one continuous scene across all frames, with a waterline that rises
from the first frame to the last, oversized tilted phones, and UI cards pulled out of the app.

Raw captures (1320 x 2868) come from the `store-screenshots` branch. Renders the whole strip as one HTML
page with Playwright, then cuts it into frames: 6.9" (1320 x 2868) and 6.3" (1206 x 2622).

Usage: python scripts/panorama_store_shots.py <raw_dir> <out_dir>
"""

from __future__ import annotations

import math
import pathlib
import random
import sys

from PIL import Image

ROOT = pathlib.Path(__file__).resolve().parents[1]
FONTS = {
    "Serif": ROOT / "Tideline/Resources/Fonts/InstrumentSerif-Regular.ttf",
    "SerifItalic": ROOT / "Tideline/Resources/Fonts/InstrumentSerif-Italic.ttf",
    "Display": pathlib.Path("/usr/share/fonts/opentype/inter/InterDisplay-Black.otf"),
    "InterSemi": pathlib.Path("/usr/share/fonts/opentype/inter/Inter-SemiBold.otf"),
    "InterMedium": pathlib.Path("/usr/share/fonts/opentype/inter/Inter-Medium.otf"),
    "InterBold": pathlib.Path("/usr/share/fonts/opentype/inter/Inter-Bold.otf"),
}
FW, FH = 1320, 2868

ABYSS, TRENCH, LINE, LINE_STRONG = "#04070C", "#0A1220", "#1C2A40", "#2A3A55"
BONE, MIST, FAINT = "#ECE8DF", "#A9B1BF", "#7A859A"
TIDE, SIGNAL, SHORE = "#4FE3D2", "#FF9A70", "#FFB08A"

# Each frame: headline (two lines: heavy sans, then serif italic accent), subtitle, phone and floating cards.
FRAMES = [
    dict(kicker="Above Water · AI job forecast", h1="Is your job", h2="above water?",
         sub="See which parts of your week AI can already do on its own.",
         shot="01-island.png", phone=(0, 960, -3, 0.77)),
    dict(kicker="Every task, its own tide", h1="Every task", h2="has a date.",
         sub="When the water reaches it, why, and what would keep it dry.",
         shot="03-task-detail.png", phone=(0, 960, 3, 0.77)),
    dict(kicker="The Atlas · 923 occupations", h1="923 jobs.", h2="One tide.",
         sub="Look up any job's typical week against the same water as yours.",
         shot="13-atlas-software.png", fallback="05-atlas.png", phone=(0, 960, -3, 0.77)),
    dict(kicker="Tide duel", h1="A new duel", h2="every day.",
         sub="Two tasks, one tide: which stays dry longer? Same five rounds for everyone.",
         shot="09-duel.png", fallback="07-scan.png", phone=(0, 960, 3, 0.77)),
    dict(kicker="Above Water Pro", h1="Plan your", h2="climb.",
         sub="Move hours to higher ground and watch your share of underwater work fall.",
         shot="04-planner.png", phone=(0, 960, -3, 0.77)),
    dict(kicker="Above Water Pro", h1="Watch the", h2="tide come in.",
         sub="Your week, month by month to 2030, under Drift, Trend and FOOM.",
         shot="06-forecast-pro.png", phone=(0, 960, 3, 0.77)),
    dict(kicker="Logbook", h1="Chart the", h2="whole map.",
         sub="Milestones, a weekly check-in and every island you've opened.",
         shot="11-logbook.png", fallback="08-checkin.png", phone=(0, 960, -3, 0.77)),
]
N = len(FRAMES)
PW = FW * N


def water_y(x: float) -> float:
    """The waterline rises across the strip: low on the first frame, high on the last."""
    t = x / PW
    base = 2260 - 1180 * (t ** 1.15)
    return base + 14 * math.sin(2 * math.pi * x / 760) + 6 * math.sin(2 * math.pi * x / 233 + 1.3)


def water_path(offset: float = 0, bottom: float = FH + 10) -> str:
    pts = [f"{x:.0f},{water_y(x) + offset:.1f}" for x in range(0, PW + 21, 20)]
    return f"M0,{bottom} L" + " L".join(pts) + f" L{PW},{bottom} Z"


def surface_path() -> str:
    return "M" + " L".join(f"{x:.0f},{water_y(x):.1f}" for x in range(0, PW + 21, 20))


def stars() -> str:
    rng = random.Random(7)
    out = []
    for _ in range(420):
        x = rng.uniform(0, PW)
        y = rng.uniform(0, water_y(x) - 60)
        r = rng.choice([1.2, 1.6, 2.2, 3.0])
        o = rng.uniform(0.08, 0.35)
        out.append(f'<circle cx="{x:.0f}" cy="{y:.0f}" r="{r}" fill="{BONE}" opacity="{o:.2f}"/>')
    return "".join(out)


def contours() -> str:
    """Topographic rings of a half-drowned island, straddling frames 1 and 2."""
    rng = random.Random(3)
    cx, cy = FW * 1.0, water_y(FW) + 40
    out = []
    for i in range(9):
        rx, ry = 980 - i * 100, 330 - i * 34
        pts = []
        for k in range(73):
            a = 2 * math.pi * k / 72
            wob = 1 + 0.06 * math.sin(3 * a + i) + 0.04 * math.sin(5 * a + rng.random())
            pts.append(f"{cx + rx * wob * math.cos(a):.0f},{cy + ry * wob * math.sin(a):.0f}")
        out.append(f'<path d="M{" L".join(pts)} Z" fill="none" stroke="{TIDE}" stroke-width="3" '
                   f'opacity="{0.10 + i * 0.025:.3f}"/>')
    return "".join(out)


def card(x, y, w, body, rot=0, z=6, pad="44px 52px"):
    return (f'<div class="card" style="left:{x}px;top:{y}px;width:{w}px;transform:rotate({rot}deg);'
            f'z-index:{z};padding:{pad}">{body}</div>')


def task_row(name, status, color, hollow=False):
    dot = (f'<span class="dot" style="border:6px solid {color};background:transparent"></span>' if hollow
           else f'<span class="dot" style="background:{color}"></span>')
    return (f'<div class="task">{dot}<div><div class="tname">{name}</div>'
            f'<div class="tstat">{status}</div></div></div>')


def extras(i: int) -> str:
    x0 = i * FW
    if i == 0:
        return (card(x0 + 70, 2060, 560,
                     f'<div class="big">38<span class="pct">%</span></div>'
                     f'<div class="label">of the week underwater</div>', rot=-3, z=8)
                + card(x0 + 720, 1640, 500,
                       f'<div class="row"><span class="dot" style="background:{TIDE}"></span>15 h under</div>'
                       f'<div class="row"><span class="dot" style="background:{SHORE}"></span>3 h shoreline</div>'
                       f'<div class="row"><span class="dot" style="background:{SIGNAL}"></span>22 h high ground</div>',
                       rot=4, z=8))
    if i == 1:
        return card(x0 + 40, 1980, 760,
                    task_row("Launch copy", "Underwater since Nov 2025", TIDE, hollow=True)
                    + task_row("Sales decks", "Shoreline · floods ~Dec 2026", SHORE)
                    + task_row("Exec alignment", "Dry until ~Mar 2029", SIGNAL),
                    rot=-3, z=8, pad="34px 44px")
    if i == 2:
        return (card(x0 + 700, 1500, 560,
                     f'<div class="kick">Most underwater</div><div class="job">Software Developers</div>'
                     f'<div class="share" style="color:{TIDE}">91%</div>', rot=5, z=8)
                + card(x0 + 60, 2180, 560,
                       f'<div class="kick">Highest ground</div><div class="job">Electricians</div>'
                       f'<div class="share" style="color:{SIGNAL}">13%</div>', rot=-4, z=8))
    if i == 3:
        squares = "".join(f'<span class="sq" style="background:{c}"></span>'
                          for c in (TIDE, TIDE, SIGNAL, TIDE, TIDE))
        return card(x0 + 640, 2140, 620,
                    f'<div class="kick">Today’s duel</div><div class="grid">{squares}</div>'
                    f'<div class="score">4<span>/5</span></div>', rot=5, z=8)
    if i == 4:
        return card(x0 + 60, 2040, 640,
                    f'<div class="kick">Share of the week underwater</div>'
                    f'<div class="pair"><span>38%</span><span class="arrow">→</span>'
                    f'<span style="color:{TIDE}">19%</span></div><div class="label">scan → plan</div>',
                    rot=-4, z=8)
    if i == 5:
        return card(x0 + 60, 2150, 620,
                    f'<div class="kick">Feb 2028 · Trend</div><div class="big">83<span class="pct">%</span></div>'
                    f'<div class="label">of the week underwater</div>', rot=-3, z=8)
    if i == 6:
        return card(x0 + 60, 2240, 1200,
                    f'<div class="kick">Built on O*NET · 19,000+ task statements</div>'
                    f'<div class="job" style="font-size:54px">No account. No tracking.</div>'
                    f'<div class="label">No email, no name, no ads. Your logbook stays on your phone.</div>',
                    rot=-2, z=8)
    return ""


def page(raw: pathlib.Path) -> str:
    font_faces = "".join(f'@font-face{{font-family:"{k}";src:url("file://{v}");}}' for k, v in FONTS.items())
    frames = []
    for i, f in enumerate(FRAMES):
        x0 = i * FW
        shot = raw / f["shot"]
        if not shot.exists():
            shot = raw / f["fallback"]
        px, py, rot, scale = f["phone"]
        frames.append(f'''
        <div class="head" style="left:{x0 + 96}px">
          <div class="kicker">{f["kicker"]}</div>
          <div class="h1">{f["h1"]}</div>
          <div class="h2">{f["h2"]}</div>
          <div class="sub">{f["sub"]}</div>
        </div>
        <div class="phone" style="left:{x0 + px}px;top:{py}px;transform:rotate({rot}deg) scale({scale})">
          <img src="file://{shot}"/>
        </div>
        {extras(i)}''')
    return f'''<!doctype html><html><head><meta charset="utf-8"><style>
    {font_faces}
    html,body{{margin:0;background:{ABYSS};}}
    #strip{{position:relative;width:{PW}px;height:{FH}px;overflow:hidden;}}
    svg{{position:absolute;left:0;top:0}}
    .head{{position:absolute;top:200px;width:1130px;z-index:3}}
    .kicker{{font-family:InterSemi;font-size:38px;letter-spacing:.2em;text-transform:uppercase;color:{TIDE}}}
    .h1{{font-family:Display;font-size:176px;line-height:.92;letter-spacing:-.035em;text-transform:uppercase;
         color:{BONE};margin-top:34px}}
    .h2{{font-family:SerifItalic;font-size:212px;line-height:.95;letter-spacing:-.01em;color:{TIDE};margin-top:4px}}
    .sub{{font-family:InterMedium;font-size:48px;line-height:1.3;color:{MIST};margin-top:30px;max-width:1040px}}
    .phone{{position:absolute;width:{FW}px;height:{FH}px;transform-origin:50% 0;z-index:5;border-radius:200px;
            box-shadow:0 0 0 28px #0B0E13,0 0 0 34px #2B3546,0 80px 160px 40px rgba(0,0,0,.6)}}
    .phone img{{width:100%;height:100%;border-radius:200px;display:block}}
    .card{{position:absolute;background:rgba(10,18,32,.94);border:3px solid {LINE_STRONG};border-radius:52px;
           box-shadow:0 40px 90px rgba(0,0,0,.55);color:{BONE};font-family:InterSemi;box-sizing:border-box}}
    .big{{font-family:Serif;font-size:220px;line-height:.9;color:{BONE}}}
    .big .pct{{font-size:110px;color:{TIDE};vertical-align:top;margin-left:6px}}
    .label{{font-family:InterMedium;font-size:40px;color:{MIST};margin-top:10px}}
    .kick{{font-family:InterSemi;font-size:30px;letter-spacing:.16em;text-transform:uppercase;color:{FAINT}}}
    .job{{font-family:InterBold;font-size:50px;margin-top:14px}}
    .share{{font-family:Serif;font-size:150px;line-height:1;margin-top:6px}}
    .row{{font-size:44px;display:flex;align-items:center;gap:22px;margin:10px 0}}
    .dot{{width:30px;height:30px;border-radius:50%;display:inline-block;flex:none;box-sizing:border-box}}
    .task{{display:flex;gap:26px;align-items:flex-start;margin:18px 0}}
    .task .dot{{margin-top:14px}}
    .tname{{font-family:InterBold;font-size:48px}}
    .tstat{{font-family:InterMedium;font-size:36px;color:{MIST};margin-top:4px}}
    .grid{{display:flex;gap:18px;margin-top:22px}}
    .sq{{width:84px;height:84px;border-radius:18px}}
    .score{{font-family:Serif;font-size:150px;line-height:1;margin-top:18px}}
    .score span{{color:{TIDE};font-size:90px}}
    .pair{{font-family:Serif;font-size:150px;line-height:1;margin-top:14px;display:flex;gap:30px;align-items:center}}
    .arrow{{font-size:90px;color:{FAINT}}}
    .pills{{display:flex;gap:16px}}
    .pill{{font-family:InterSemi;font-size:42px;padding:20px 34px;border-radius:999px;border:3px solid {LINE_STRONG};
           color:{MIST}}}
    .pill.on{{border-color:{TIDE};color:{TIDE};background:rgba(79,227,210,.1)}}
    .foot{{position:absolute;top:{FH - 150}px;z-index:9;font-family:InterSemi;font-size:36px;color:{MIST};
           letter-spacing:.04em}}
    .front{{z-index:7;pointer-events:none}}
    </style></head><body><div id="strip">
    <svg width="{PW}" height="{FH}" viewBox="0 0 {PW} {FH}" style="z-index:1">
      <defs>
        <linearGradient id="sky" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stop-color="#0C1626"/><stop offset=".6" stop-color="{ABYSS}"/>
        </linearGradient>
        <linearGradient id="deep" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stop-color="#0E4A52"/><stop offset=".35" stop-color="#072A33"/>
          <stop offset="1" stop-color="#020B10"/>
        </linearGradient>
        <filter id="glow" x="-5%" y="-50%" width="110%" height="200%"><feGaussianBlur stdDeviation="14"/></filter>
      </defs>
      <rect width="{PW}" height="{FH}" fill="url(#sky)"/>
      {stars()}
      {contours()}
      <path d="{water_path()}" fill="url(#deep)"/>
      <path d="{water_path(60)}" fill="#020B10" opacity=".35"/>
      <path d="{surface_path()}" fill="none" stroke="{TIDE}" stroke-width="22" opacity=".35" filter="url(#glow)"/>
      <path d="{surface_path()}" fill="none" stroke="{TIDE}" stroke-width="7"/>
    </svg>
    {"".join(frames)}
    <svg class="front" width="{PW}" height="{FH}" viewBox="0 0 {PW} {FH}" style="position:absolute;z-index:7">
      <path d="{water_path()}" fill="#0E4A52" opacity=".16"/>
      <path d="{surface_path()}" fill="none" stroke="{TIDE}" stroke-width="5" opacity=".9"/>
    </svg>
    </div></body></html>'''


def main():
    raw, out = pathlib.Path(sys.argv[1]).resolve(), pathlib.Path(sys.argv[2]).resolve()
    out.mkdir(parents=True, exist_ok=True)
    html = out / "strip.html"
    html.write_text(page(raw), encoding="utf-8")

    from playwright.sync_api import sync_playwright
    with sync_playwright() as p:
        browser = p.chromium.launch()
        tab = browser.new_page(viewport={"width": PW, "height": FH}, device_scale_factor=1)
        tab.goto(f"file://{html}")
        tab.wait_for_timeout(600)
        tab.screenshot(path=str(out / "strip.png"), clip={"x": 0, "y": 0, "width": PW, "height": FH})
        browser.close()

    strip = Image.open(out / "strip.png").convert("RGB")
    for i in range(N):
        frame = strip.crop((i * FW, 0, (i + 1) * FW, FH))
        frame.save(out / f"{i + 1:02d}-6.9.png")
        frame.resize((1206, 2622), Image.LANCZOS).save(out / f"{i + 1:02d}-6.3.png")
    strip.resize((PW // 6, FH // 6), Image.LANCZOS).save(out / "preview.jpg", quality=85)
    print(f"{N} frames in {out}")


if __name__ == "__main__":
    main()
