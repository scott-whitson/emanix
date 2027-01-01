#!/usr/bin/env python3
"""Grade every emanix palette (lib/palettes.json) on what the theme generators
in lib/themes.nix depend on. Reads the palettes as JSON on stdin; the
`palette-colour` flake check runs it.

  nix eval --json --impure --expr \
    '(import ./lib/themes.nix { pkgs = import <nixpkgs> {}; }).palettes' \
    | python3 tests/theme-colour.py

Every palette: all 26 slots, all distinct, ordered ramps, a legible cursor.
au-* palettes: APCA body-text contrast inside a wide window.
high-contrast-* palettes: every accent at WCAG AAA against the base.
"""

import json
import math
import re
import sys

ANSI_ACCENTS = ["red", "green", "yellow", "blue", "pink", "teal"]
TEXT_RAMP = ["text", "subtext1", "subtext0", "overlay2", "overlay1", "overlay0"]
ACCENTS = [
    "rosewater", "flamingo", "pink", "mauve", "red", "maroon", "peach",
    "yellow", "green", "teal", "sky", "sapphire", "blue", "lavender",
]
ALL_SLOTS = ACCENTS + TEXT_RAMP + [
    "surface2", "surface1", "surface0", "base", "mantle", "crust",
]
# The slots a high-contrast palette must hold at AAA against its base.
AAA_SLOTS = ACCENTS + ["text", "subtext1", "subtext0", "overlay0"]
AAA = 7.0

# au-themes' pairwise separation gate (CIEDE2000, test-determinism-1to1.el).
# The cursor is held to the same distance from the colours it is drawn on.
MIN_DE00 = 8.0

# Wide enough to catch only a text role that is near-invisible on the canvas.
# au-themes calibrates the real body-text band.
APCA_MIN, APCA_MAX = 30.0, 95.0

# au-themes exempts Parchment from the separation gate: it is monochrome by design.
SEPARATION_EXEMPT_FAMILIES = {"parchment"}


def rgb(hex_str):
    h = hex_str.lstrip("#")
    return [int(h[i : i + 2], 16) / 255.0 for i in (0, 2, 4)]


def _srgb_to_lin(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def luminance(hex_str):
    """WCAG 2.1 relative luminance."""
    r, g, b = (_srgb_to_lin(c) for c in rgb(hex_str))
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def wcag_ratio(a, b):
    la, lb = luminance(a), luminance(b)
    hi, lo = max(la, lb), min(la, lb)
    return (hi + 0.05) / (lo + 0.05)


def lightness(hex_str):
    """HSL lightness, the quantity the ramps are ordered by."""
    r, g, b = rgb(hex_str)
    return (max(r, g, b) + min(r, g, b)) / 2.0 * 100.0


def screen_y(hex_str):
    """APCA screen luminance (apca-w3 `sRGBtoY`): a pure 2.4 power, no linear toe."""
    r, g, b = rgb(hex_str)
    return 0.2126729 * r**2.4 + 0.7151522 * g**2.4 + 0.0721750 * b**2.4


def apca(text_hex, bg_hex):
    """APCA 0.0.98G-4g Lc, after apca-w3 0.1.9. Negative means light on dark."""
    blk_thrs, blk_clmp = 0.022, 1.414
    txt_y, bg_y = screen_y(text_hex), screen_y(bg_hex)
    if min(txt_y, bg_y) < 0.0 or max(txt_y, bg_y) > 1.1:
        return 0.0
    txt_c = txt_y if txt_y > blk_thrs else txt_y + (blk_thrs - txt_y) ** blk_clmp
    bg_c = bg_y if bg_y > blk_thrs else bg_y + (blk_thrs - bg_y) ** blk_clmp
    if abs(bg_c - txt_c) < 0.0005:
        return 0.0
    if bg_c > txt_c:
        sapc = (bg_c**0.56 - txt_c**0.57) * 1.14
        return 0.0 if sapc < 0.1 else (sapc - 0.027) * 100.0
    sapc = (bg_c**0.65 - txt_c**0.62) * 1.14
    return 0.0 if sapc > -0.1 else (sapc + 0.027) * 100.0


def _rgb_to_xyz(h):
    r, g, b = (_srgb_to_lin(c) for c in rgb(h))
    return (
        r * 0.4124564 + g * 0.3575761 + b * 0.1804375,
        r * 0.2126729 + g * 0.7151522 + b * 0.0721750,
        r * 0.0193339 + g * 0.1191920 + b * 0.9503041,
    )


def _lab(h):
    x, y, z = _rgb_to_xyz(h)
    xn, yn, zn = 0.95047, 1.0, 1.08883

    def f(t):
        return t ** (1 / 3) if t > (6 / 29) ** 3 else t / (3 * (6 / 29) ** 2) + 4 / 29

    fx, fy, fz = f(x / xn), f(y / yn), f(z / zn)
    return 116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz)


def ciede2000(h1, h2):
    """CIEDE2000 colour difference, kL=kC=kH=1."""
    l1, a1, b1 = _lab(h1)
    l2, a2, b2 = _lab(h2)
    c1, c2 = math.hypot(a1, b1), math.hypot(a2, b2)
    cbar = (c1 + c2) / 2
    g = 0.5 * (1 - math.sqrt(cbar**7 / (cbar**7 + 25**7))) if cbar else 0.5
    a1p, a2p = (1 + g) * a1, (1 + g) * a2
    c1p, c2p = math.hypot(a1p, b1), math.hypot(a2p, b2)

    def hue(a, b):
        if a == 0 and b == 0:
            return 0.0
        return math.degrees(math.atan2(b, a)) % 360

    h1p, h2p = hue(a1p, b1), hue(a2p, b2)
    dlp = l2 - l1
    dcp = c2p - c1p
    if c1p * c2p == 0:
        dhp = 0.0
    elif abs(h2p - h1p) <= 180:
        dhp = h2p - h1p
    elif h2p - h1p > 180:
        dhp = h2p - h1p - 360
    else:
        dhp = h2p - h1p + 360
    dHp = 2 * math.sqrt(c1p * c2p) * math.sin(math.radians(dhp / 2))

    lbarp = (l1 + l2) / 2
    cbarp = (c1p + c2p) / 2
    if c1p * c2p == 0:
        hbarp = h1p + h2p
    elif abs(h1p - h2p) <= 180:
        hbarp = (h1p + h2p) / 2
    elif h1p + h2p < 360:
        hbarp = (h1p + h2p + 360) / 2
    else:
        hbarp = (h1p + h2p - 360) / 2

    t = (
        1
        - 0.17 * math.cos(math.radians(hbarp - 30))
        + 0.24 * math.cos(math.radians(2 * hbarp))
        + 0.32 * math.cos(math.radians(3 * hbarp + 6))
        - 0.20 * math.cos(math.radians(4 * hbarp - 63))
    )
    dtheta = 30 * math.exp(-(((hbarp - 275) / 25) ** 2))
    rc = 2 * math.sqrt(cbarp**7 / (cbarp**7 + 25**7))
    sl = 1 + (0.015 * (lbarp - 50) ** 2) / math.sqrt(20 + (lbarp - 50) ** 2)
    sc = 1 + 0.045 * cbarp
    sh = 1 + 0.015 * cbarp * t
    rt = -math.sin(math.radians(2 * dtheta)) * rc

    return math.sqrt(
        (dlp / sl) ** 2
        + (dcp / sc) ** 2
        + (dHp / sh) ** 2
        + rt * (dcp / sc) * (dHp / sh)
    )

def check_structure(name, colors, fail):
    """True when every slot is present, so the other checks can index freely."""
    missing = [s for s in ALL_SLOTS if s not in colors]
    extra = [s for s in colors if s not in ALL_SLOTS]
    if missing:
        fail(f"{name}: missing slots {missing}")
    if extra:
        fail(f"{name}: unexpected slots {extra}")
    bad = False
    for slot, value in colors.items():
        if not (isinstance(value, str) and re.fullmatch(r"#[0-9a-fA-F]{6}", value)):
            fail(f"{name}.{slot}: not a #rrggbb colour: {value!r}")
            bad = True
    return not (missing or bad)


def family(theme_name):
    """au-salina-night -> salina. Non-au names return the whole string."""
    parts = theme_name.split("-")
    return parts[1] if len(parts) > 2 and parts[0] == "au" else theme_name


def check_separation(name, colors, fail):
    """The six ANSI accents stay apart, and the cursor stays apart from the
    text and the base. The exemption covers the accents only."""
    if family(name) not in SEPARATION_EXEMPT_FAMILIES:
        for i, a in enumerate(ANSI_ACCENTS):
            for b in ANSI_ACCENTS[i + 1 :]:
                d = ciede2000(colors[a], colors[b])
                if d < MIN_DE00:
                    fail(
                        f"{name}: ANSI {a}/{b} only {d:.1f} dE00 apart "
                        f"({colors[a]} vs {colors[b]}); need {MIN_DE00}"
                    )
    for other in ("text", "base"):
        d = ciede2000(colors["rosewater"], colors[other])
        if d < MIN_DE00:
            fail(
                f"{name}: cursor (rosewater) only {d:.1f} dE00 from {other} "
                f"({colors['rosewater']} vs {colors[other]}); need {MIN_DE00}"
            )


def _monotonic(values):
    deltas = [b - a for a, b in zip(values, values[1:], strict=False)]
    return all(d > -1e-9 for d in deltas) or all(d < 1e-9 for d in deltas)


def check_monotonic(name, palette, colors, fail):
    """The text ramp must recede, and the two surface ladders must be
    ordered ladders of distinct values."""
    variant = palette.get("variant")
    if variant not in ("dark", "light"):
        fail(f"{name}: variant is {variant!r}, expected 'dark' or 'light'")
        return

    tl = [(s, lightness(colors[s])) for s in TEXT_RAMP]
    for (s1, v1), (s2, v2) in zip(tl, tl[1:], strict=False):
        if variant == "dark" and v1 < v2 - 1e-9:
            fail(f"{name}: text ramp not monotonic: {s1} L{v1:.1f} < {s2} L{v2:.1f}")
        if variant == "light" and v1 > v2 + 1e-9:
            fail(f"{name}: text ramp not monotonic: {s1} L{v1:.1f} > {s2} L{v2:.1f}")

    # Two ladders with no required direction: some palettes put mantle and
    # crust below the base, others above it.
    for ladder in (["base", "mantle", "crust"], ["surface0", "surface1", "surface2"]):
        lv = [lightness(colors[s]) for s in ladder]
        if not _monotonic(lv):
            fail(
                f"{name}: {'/'.join(ladder)} is not an ordered ladder: "
                + " ".join(f"L{v:.1f}" for v in lv)
            )

    # text must stand off the canvas
    if wcag_ratio(colors["text"], colors["base"]) < 4.5:
        fail(
            f"{name}: text/base only "
            f"{wcag_ratio(colors['text'], colors['base']):.2f}:1, below WCAG AA 4.5:1"
        )


def check_distinct(name, colors, fail):
    """No two slots hold the same colour, so the ANSI table is distinct too."""
    groups = {}
    for slot, value in colors.items():
        groups.setdefault(value, []).append(slot)
    for value, slots in sorted(groups.items()):
        if len(slots) > 1:
            fail(f"{name}: slots share a colour: {', '.join(sorted(slots))} = {value}")


def check_apca(name, colors, fail):
    lc = abs(apca(colors["text"], colors["base"]))
    print(f"{name}: APCA text/base Lc {lc:5.1f}")
    if not (APCA_MIN <= lc <= APCA_MAX):
        fail(f"{name}: APCA text/base Lc {lc:.1f} outside {APCA_MIN:.0f}-{APCA_MAX:.0f}")


def check_aaa(name, colors, fail):
    for slot in AAA_SLOTS:
        r = wcag_ratio(colors[slot], colors["base"])
        if r < AAA:
            fail(f"{name}.{slot}: {r:.2f}:1 against base, below WCAG AAA {AAA}:1")


def main():
    palettes = json.load(sys.stdin)
    failures = []
    fail = failures.append

    for name, palette in sorted(palettes.items()):
        colors = palette.get("colors", {})
        if not check_structure(name, colors, fail):
            continue
        check_distinct(name, colors, fail)
        check_separation(name, colors, fail)
        check_monotonic(name, palette, colors, fail)
        if name.startswith("au-"):
            check_apca(name, colors, fail)
        if name.startswith("high-contrast-"):
            check_aaa(name, colors, fail)

    print(f"\ngraded {len(palettes)} palettes")
    if failures:
        print(f"\n{len(failures)} FAILURES:", file=sys.stderr)
        for f in failures:
            print("  " + f, file=sys.stderr)
        return 1
    print("all gates pass")
    return 0


if __name__ == "__main__":
    sys.exit(main())
