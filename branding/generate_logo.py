"""Generates the Core360 logo SVGs (full logo with wordmark + icon-only).

Run:  python branding/generate_logo.py
Everything is plain geometry (no fonts), so the output renders identically everywhere.
"""
import math
from pathlib import Path

OUT = Path(__file__).parent
NAVY, NAVY_LIGHT, INK = "#0A1128", "#16204A", "#0A1128"
# Clockwise ring gradient: teal -> violet -> warm amber (6 stops for 5 segments).
STOPS = ["#2DD4BF", "#3B9CF2", "#6366F1", "#9B5CF6", "#E0729B", "#F7A928"]
GAP_DEG = 5.0
START_DEG = -126.0  # segment 0 is centred at the top (-90 deg)

# Symbols in local coords (~44px box), drawn as navy cut-out strokes. Order = clockwise from top.
SYMBOLS = [
    ("life", "M-16 16 C-16 -8 0 -20 18 -20 C18 0 6 16 -16 16 Z M-16 16 L4 -4"),           # leaf
    ("health", "M-23 0 H-11 L-5 -14 L4 14 L10 0 H23"),                                   # pulse
    ("finance", "M-14 15 V5 M0 15 V-4 M14 15 V-14"),                                     # rising bars
    ("dev", "M-9 -14 L-22 0 L-9 14 M9 -14 L22 0 L9 14 M4 -17 L-4 17"),                   # </>
    ("career", "M0 18 V-16 M-12 -4 L0 -16 L12 -4"),                                      # up arrow
]


def pt(cx, cy, r, deg):
    a = math.radians(deg)
    return cx + r * math.cos(a), cy + r * math.sin(a)


def ring(cx, cy, r, width, sym_scale, prefix):
    defs, body = [], []
    for i in range(5):
        a0 = START_DEG + i * 72 + GAP_DEG / 2
        a1 = START_DEG + (i + 1) * 72 - GAP_DEG / 2
        (x0, y0), (x1, y1) = pt(cx, cy, r, a0), pt(cx, cy, r, a1)
        gid = f"{prefix}seg{i}"
        defs.append(
            f'<linearGradient id="{gid}" gradientUnits="userSpaceOnUse" x1="{x0:.1f}" y1="{y0:.1f}" '
            f'x2="{x1:.1f}" y2="{y1:.1f}"><stop offset="0" stop-color="{STOPS[i]}"/>'
            f'<stop offset="1" stop-color="{STOPS[i + 1]}"/></linearGradient>'
        )
        body.append(
            f'<path d="M{x0:.1f} {y0:.1f} A{r} {r} 0 0 1 {x1:.1f} {y1:.1f}" fill="none" '
            f'stroke="url(#{gid})" stroke-width="{width}"/>'
        )
        mx, my = pt(cx, cy, r, START_DEG + i * 72 + 36)
        name, d = SYMBOLS[i]
        body.append(
            f'<path aria-label="{name}" d="{d}" transform="translate({mx:.1f} {my:.1f}) scale({sym_scale})" '
            f'fill="none" stroke="{INK}" stroke-opacity="0.82" stroke-width="7" '
            f'stroke-linecap="round" stroke-linejoin="round"/>'
        )
    return defs, body


def core(cx, cy, r, prefix):
    defs = [
        f'<radialGradient id="{prefix}glow"><stop offset="0" stop-color="#B9A8FF" stop-opacity="0.55"/>'
        f'<stop offset="0.55" stop-color="#7C6CF6" stop-opacity="0.18"/>'
        f'<stop offset="1" stop-color="#7C6CF6" stop-opacity="0"/></radialGradient>',
        f'<radialGradient id="{prefix}core" cx="0.42" cy="0.38" r="0.65"><stop offset="0" stop-color="#FFFFFF"/>'
        f'<stop offset="0.35" stop-color="#E6E1FF"/><stop offset="1" stop-color="#8676F4"/></radialGradient>',
    ]
    body = [
        f'<circle cx="{cx}" cy="{cy}" r="{r * 1.75:.0f}" fill="url(#{prefix}glow)"/>',
        f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="url(#{prefix}core)"/>',
    ]
    return defs, body


def background(prefix):
    return (
        [f'<radialGradient id="{prefix}bg" cx="0.5" cy="0.42" r="0.75"><stop offset="0" stop-color="{NAVY_LIGHT}"/>'
         f'<stop offset="1" stop-color="{NAVY}"/></radialGradient>'],
        [f'<rect width="1024" height="1024" fill="url(#{prefix}bg)"/>'],
    )


def wordmark(baseline=884):
    """Monoline rounded wordmark: 'Core' heavy, '360' lighter. Returns (defs, body)."""
    top_cap, xh = baseline - 120, baseline - 88
    heavy, light = 26, 15
    parts = []  # (path, ink_left, ink_right) in local x where 0 is letter origin
    # C
    r = 60
    ex, ey = 60 + r * math.cos(math.radians(45)), (baseline - 60) - r * math.sin(math.radians(45))
    ey2 = (baseline - 60) + r * math.sin(math.radians(45))
    parts.append(("heavy", lambda x: f"M{x + ex:.1f} {ey:.1f} A{r} {r} 0 1 0 {x + ex:.1f} {ey2:.1f}", 60 - r - 13, ex + 13))
    # o
    parts.append(("heavy", lambda x: f"M{x - 44} {baseline - 44} a44 44 0 1 0 88 0 a44 44 0 1 0 -88 0", -57, 57))
    # r
    parts.append(("heavy", lambda x: f"M{x} {baseline} V{baseline - 40} A44 44 0 0 1 {x + 44} {xh}", -13, 57))
    # e
    c45 = 44 * math.cos(math.radians(45))
    parts.append(("heavy", lambda x: f"M{x - 44} {baseline - 44} H{x + 44} A44 44 0 1 0 {x + c45:.1f} {baseline - 44 + c45:.1f}", -57, 57))
    # 3
    tr, br, mid = 29, 31, top_cap + 58
    t0 = pt(0, top_cap + tr, tr, 200)
    b1 = pt(0, baseline - br, br, 160)
    parts.append(("light", lambda x: f"M{x + t0[0]:.1f} {t0[1]:.1f} A{tr} {tr} 0 1 1 {x} {mid} "
                  f"A{br} {br} 0 1 1 {x + b1[0]:.1f} {b1[1]:.1f}", -37, 39))
    # 6
    parts.append(("light", lambda x: f"M{x + 22} {top_cap + 6} Q{x - 31} {top_cap + 30} {x - 31} {baseline - 31} "
                  f"M{x + 31} {baseline - 31} a31 31 0 1 0 -62 0 a31 31 0 1 0 62 0", -39, 39))
    # 0
    parts.append(("light", lambda x: f"M{x + 32} {baseline - 60} a32 60 0 1 0 -64 0 a32 60 0 1 0 64 0", -40, 40))

    gap, word_gap = 16, 26
    widths = [p[3] - p[2] for p in parts]
    total = sum(widths) + gap * (len(parts) - 2) + word_gap
    x = 512 - total / 2
    heavy_paths, light_paths, l3, r0 = [], [], None, None
    for i, (kind, fn, left, right) in enumerate(parts):
        origin = x - left
        (heavy_paths if kind == "heavy" else light_paths).append(fn(origin))
        if i == 4:
            l3 = x
        x += right - left
        r0 = x
        x += word_gap if i == 3 else gap
    defs = [f'<linearGradient id="wm" gradientUnits="userSpaceOnUse" x1="{l3:.0f}" y1="0" x2="{r0:.0f}" y2="0">'
            f'<stop offset="0" stop-color="{STOPS[0]}"/><stop offset="0.5" stop-color="{STOPS[3]}"/>'
            f'<stop offset="1" stop-color="{STOPS[5]}"/></linearGradient>']
    common = 'fill="none" stroke-linecap="round" stroke-linejoin="round"'
    body = [
        f'<path d="{" ".join(heavy_paths)}" {common} stroke="#F2F5FF" stroke-width="{heavy}"/>',
        f'<path d="{" ".join(light_paths)}" {common} stroke="url(#wm)" stroke-width="{light}"/>',
    ]
    return defs, body


def svg(defs, body, title):
    return (
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024" '
        f'role="img" aria-label="{title}"><title>{title}</title><defs>{"".join(defs)}</defs>{"".join(body)}</svg>\n'
    )


def build(cx, cy, r, width, core_r, sym_scale, prefix, with_bg=True):
    d, b = [], []
    if with_bg:
        bd, bb = background(prefix)
        d += bd; b += bb
    cd, cb = core(cx, cy, core_r, prefix)
    rd, rb = ring(cx, cy, r, width, sym_scale, prefix)
    return d + cd + rd, b + cb + rb


# Full logo: mark + wordmark
d, b = build(512, 418, 226, 80, 104, 1.08, "l")
wd, wb = wordmark()
(OUT / "core360_logo.svg").write_text(svg(d + wd, b + wb, "Core360"), encoding="utf-8")

# App icon (full bleed, navy background)
d, b = build(512, 512, 300, 96, 136, 1.35, "i")
(OUT / "core360_icon.svg").write_text(svg(d, b, "Core360 icon"), encoding="utf-8")

# Adaptive-icon foreground (transparent, content inside the 66% safe zone)
d, b = build(512, 512, 250, 80, 112, 1.12, "f", with_bg=False)
(OUT / "core360_icon_foreground.svg").write_text(svg(d, b, "Core360 icon foreground"), encoding="utf-8")
print("written to", OUT)
