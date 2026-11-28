#!/usr/bin/env python3
"""
theme-colour.py — grade every emanix palette on the properties the theming
contract depends on.

Usage:
  nix eval --json --impure --expr \
    '(import ./lib/themes.nix { pkgs = import <nixpkgs> {}; }).palettes' \
    | python3 tests/theme-colour.py

Reads palettes as JSON on stdin, the same way tests/contrast-check.py does,
and is run from `nix flake check` (the `palette-colour` check in flake.nix).

WHY THIS EXISTS. lib/au.nix maps au-themes' 18 palettes onto emanix's 26
slot names. Three ways that mapping can silently produce a broken theme, none
of which a build failure catches:

  * two slots resolve to the same colour, so a cursor vanishes into its own
    text or two ANSI colours become one;
  * the neutral ramp stops being monotonic, so a "dimmer" text slot renders
    brighter than the one above it;
  * the whole palette drifts out of a readable contrast band while every
    individual slot still looks plausible.

The first two are asserted structurally. The third is measured with APCA
(the perceptually-uniform contrast metric au-themes itself calibrates
against) and CIEDE2000 (the colour-difference formula its separation gates
use), so emanix is graded by the same standards as upstream rather than by
WCAG 2.1 alone.

Gates are split in two, because the palettes are not:
  - STRUCTURAL gates (slot count, monotonic ramps, cursor legibility) apply
    to every palette. They encode what emanix's generators need.
  - PERCEPTUAL gates (APCA band, accent separation) apply to au-* palettes.
    Catppuccin is deliberately excluded and is knowingly below some of these
    — see tests/contrast-check.py, which skips it for the same reason.
"""

import json
import math
import sys

# ── the contract lib/themes.nix's generators depend on ──────────────────
ANSI_ACCENTS = ["red", "green", "yellow", "blue", "pink", "teal"]
TEXT_RAMP = ["text", "subtext1", "subtext0", "overlay2", "overlay1", "overlay0"]
SURFACE_RAMP = ["base", "mantle", "crust", "surface0", "surface1", "surface2"]
ALL_SLOTS = [
    "rosewater", "flamingo", "pink", "mauve", "red", "maroon", "peach",
    "yellow", "green", "teal", "sky", "sapphire", "blue", "lavender",
    "text", "subtext1", "subtext0", "overlay2", "overlay1", "overlay0",
    "surface2", "surface1", "surface0", "base", "mantle", "crust",
]

# ── gates ───────────────────────────────────────────────────────────────
# au's pairwise gate, from `test-determinism-1to1.el` ("Pairwise Separation
# Check (CIEDE2000 dE00 >= 8.0)"). The 10.0 quoted in au's cross-family
# module is an informational value, not a gate — two themes that pass au's
# own suite sit at 8.6 and 9.1 against it.
MIN_ACCENT_DE00 = 8.0
# 8.0 is the same threshold, for the same reason: it is where an accent stops
# being tellable from what it is drawn on. A cursor is read at speed against
# moving text, so it needs at least what a syntax pair needs, and there is no
# source for a stricter number.
MIN_CURSOR_DE00 = 8.0

# A floor and ceiling wide enough to catch the mapping picking a role that
# is near-invisible on the canvas, and nowhere near tight enough to
# re-litigate au's calibration. au holds dark body text to APCA Lc 46..62
# and light to 58..85; perseida-night sits at 33.2 under au's own numbers
# (its canvas is the darkest in the collection and au drops the floor to 37
# for an optically black one). Reproducing that band faithfully would mean
# porting au's reflected-ambient panel model to grade a palette au already
# grades, so this reports au's band and gates on the wide window instead.
APCA_SANITY_MIN = 30.0
APCA_SANITY_MAX = 95.0

# au's families released before the all-pairs separation gate and still
# exempt from it, transcribed from `au-test-strict-families` in au-themes'
# tests/test-palette-extractor.el. Parchment is "almost monochrome ...
# italics and brightness instead of colour" by design, so its syntax colours
# sit close together on purpose. Duplicated here rather than derived, so
# that if au retunes Parchment this line is the one thing to delete.
SEPARATION_EXEMPT_FAMILIES = {"parchment"}


# ── colour maths ────────────────────────────────────────────────────────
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
    """HSL lightness. Mirrors lib/au.nix, which orders the neutral ramp by
    the same quantity, so a palette this script calls monotonic is one the
    mapper also ordered monotonically."""
    r, g, b = rgb(hex_str)
    return (max(r, g, b) + min(r, g, b)) / 2.0 * 100.0


def screen_y(hex_str):
    """APCA estimated screen luminance Ys (apca-w3 `sRGBtoY`).

    A pure 2.4 power with NO IEC 61966-2-1 linear toe. Getting this wrong
    is the usual reason a ported APCA disagrees with the reference by a few
    Lc, so it is called out here and in au-themes' own copy.
    """
    r, g, b = rgb(hex_str)
    return 0.2126729 * r**2.4 + 0.7151522 * g**2.4 + 0.0721750 * b**2.4


def apca(text_hex, bg_hex):
    """APCA 0.0.98G-4g Lc. Signed: negative means light-on-dark.

    Constants and control flow follow apca-w3 0.1.9 as au-themes transcribes
    it in tests/test-palette-extractor.el (`rf-apca-from-luminance`). Note
    the two offsets are 0.1 gates that then subtract 0.027, NOT 0.027 gates;
    the near-zero branch differs and that is easy to get wrong.
    """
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


def body_text_lc_band(variant, bg_hex):
    """au's body-text APCA band for a canvas, from `rf-base-text-lc-band`.

    au calibrates dark-mode body text to a moderate 46..62 to limit edge
    irradiation, deliberately below APCA Bronze (75 body / 60 content).
    Light canvases need 58, or 48 on a subdued one, and are capped at 85.

    One simplification: au drops the dark floor to 37 on an "optically
    black" canvas, detected through its reflected-ambient panel model
    (Oklab chroma plus a fraction of the display's physical floor). This
    uses APCA's own soft-black clamp threshold instead, which is the part
    of that model this gate actually needs.
    """
    if variant == "light":
        return (48.0 if luminance(bg_hex) < 0.420 else 58.0, 85.0)
    if screen_y(bg_hex) < 0.022:
        return (37.0, 62.0)
    return (46.0, 62.0)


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


# ── checks ──────────────────────────────────────────────────────────────
def check_structure(name, palette, fail):
    colors = palette.get("colors", {})
    missing = [s for s in ALL_SLOTS if s not in colors]
    extra = [s for s in colors if s not in ALL_SLOTS]
    if missing:
        fail(f"{name}: missing slots {missing}")
    if extra:
        fail(f"{name}: unexpected slots {extra}")
    for slot, value in colors.items():
        if not (isinstance(value, str) and len(value) == 7 and value[0] == "#"):
            fail(f"{name}.{slot}: not a #rrggbb colour: {value!r}")
            continue
        try:
            int(value[1:], 16)
        except ValueError:
            fail(f"{name}.{slot}: not hexadecimal: {value!r}")


def family(theme_name):
    """au-salina-night -> salina. Non-au names return the whole string."""
    parts = theme_name.split("-")
    return parts[1] if len(parts) > 2 and parts[0] == "au" else theme_name


def check_separation(name, colors, fail):
    """The six ANSI accents must stay apart from each other, and the cursor
    from the colours it is drawn on top of.

    The accent half is skipped for families au exempts; the cursor half is
    not, because a cursor drawn in its own text colour is a bug in any
    palette, monochrome or not.
    """
    if family(name) not in SEPARATION_EXEMPT_FAMILIES:
        for i, a in enumerate(ANSI_ACCENTS):
            for b in ANSI_ACCENTS[i + 1 :]:
                d = ciede2000(colors[a], colors[b])
                if d < MIN_ACCENT_DE00:
                    fail(
                        f"{name}: ANSI {a}/{b} only {d:.1f} dE00 apart "
                        f"({colors[a]} vs {colors[b]}); need {MIN_ACCENT_DE00}"
                    )
    for other in ("text", "base"):
        d = ciede2000(colors["rosewater"], colors[other])
        if d < MIN_CURSOR_DE00:
            fail(
                f"{name}: cursor (rosewater) only {d:.1f} dE00 from {other} "
                f"({colors['rosewater']} vs {colors[other]}); need {MIN_CURSOR_DE00}"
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

    # Surfaces are two ladders, not one ramp, and neither is checked for
    # direction. Catppuccin and the high-contrast palettes put mantle and
    # crust BELOW the canvas (recessed chrome) and surface0..2 ABOVE it;
    # the au-mapped ones put both above, because au's bg-dim/bg-alt sit on
    # that side. Both conventions are valid and `ansiSlots` only needs the
    # steps ordered, so a single six-slot ramp would fail half the palettes
    # for no reason.
    for ladder in (["base", "mantle", "crust"], ["surface0", "surface1", "surface2"]):
        lv = [lightness(colors[s]) for s in ladder]
        if not _monotonic(lv):
            fail(
                f"{name}: {'/'.join(ladder)} is not an ordered ladder: "
                + " ".join(f"L{v:.1f}" for v in lv)
            )

    # text must actually stand off the canvas
    if wcag_ratio(colors["text"], colors["base"]) < 4.5:
        fail(
            f"{name}: text/base only "
            f"{wcag_ratio(colors['text'], colors['base']):.2f}:1, below WCAG AA 4.5:1"
        )


def ansi_slots(variant):
    """The slot indices a terminal actually reads, in order.

    A transcription of `ansiSlots` in lib/themes.nix. It is NOT the same set
    as ANSI_ACCENTS: the greys at indices 0, 7, 8 and 15 come from
    surface1/surface2 and subtext0/subtext1, so an accent that collides with
    a text slot corrupts the ANSI table even though the six accents are
    mutually distinct. That is exactly how `green` == `subtext0` survived
    the first version of this check.
    """
    accents = ANSI_ACCENTS
    if variant == "light":
        return ["subtext1", *accents, "surface2", "subtext0", *accents, "surface1"]
    return ["surface1", *accents, "subtext0", "surface2", *accents, "subtext1"]


def check_distinct(name, palette, colors, fail):
    """No two of the 26 slots may hold the same colour, and the ANSI table
    in particular must be 16 distinct entries.

    Distinctness across the WHOLE palette, not per group. au aliases roles
    freely, so a mapping that looks right group by group can still have an
    accent land on a text slot — and the first version of this script, which
    only compared surfaces with surfaces and accents with accents, reported
    "all gates pass" while every au palette shipped a duplicated slot.
    """
    groups = {}
    for slot, value in colors.items():
        groups.setdefault(value, []).append(slot)
    for value, slots in sorted(groups.items()):
        if len(slots) > 1:
            fail(f"{name}: slots share a colour: {', '.join(sorted(slots))} = {value}")

    # Deduplicated first: `ansiSlots` repeats the six accents at indices 1-6
    # and 9-14 on purpose (there are no brighter variants), so a naive scan
    # of the 16 entries reports six phantom collisions in every palette and
    # hides the real one. What must be distinct is the ten DIFFERENT slots
    # the table draws from.
    distinct_slots = list(dict.fromkeys(ansi_slots(palette.get("variant"))))
    groups = {}
    for slot in distinct_slots:
        groups.setdefault(colors[slot], []).append(slot)
    for value, slots in sorted(groups.items()):
        if len(slots) > 1:
            fail(
                f"{name}: ANSI slots {' and '.join(sorted(slots))} are the same "
                f"colour {value}"
            )


def check_apca(name, variant, colors, fail, notes):
    lc = abs(apca(colors["text"], colors["base"]))
    lo, hi = body_text_lc_band(variant, colors["base"])
    notes.append(f"{name}: APCA text/base Lc {lc:5.1f}  (au band {lo:.0f}-{hi:.0f})")
    if not (APCA_SANITY_MIN <= lc <= APCA_SANITY_MAX):
        fail(
            f"{name}: APCA text/base Lc {lc:.1f} outside the sane window "
            f"{APCA_SANITY_MIN:.0f}-{APCA_SANITY_MAX:.0f} (au band {lo:.0f}-{hi:.0f})"
        )


def main():
    palettes = json.load(sys.stdin)
    failures, notes = [], []

    def fail(msg):
        failures.append(msg)

    for name, palette in sorted(palettes.items()):
        colors = palette.get("colors", {})
        check_structure(name, palette, fail)
        if any(s not in colors for s in ALL_SLOTS):
            continue  # structure already failed; the rest would be noise
        check_distinct(name, palette, colors, fail)
        check_separation(name, colors, fail)
        check_monotonic(name, palette, colors, fail)
        if name.startswith("au-"):
            check_apca(name, palette.get("variant"), colors, fail, notes)

    for n in notes:
        print(n)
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
