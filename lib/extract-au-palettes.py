#!/usr/bin/env python3
"""
extract-au-palettes.py — read au-themes' elisp palettes into JSON.

Usage:
    extract-au-palettes.py <au-themes-dir> [output.json]

au-themes (https://github.com/szymonwilczek/au-themes, GPL-3.0-or-later)
defines each theme in a file `au-<family>-<variant>-theme.el` as two
quoted alists:

    (defconst au-themes-salina-night-palette-partial
      '((bg-main "#101414") (red "#ba483e") ...))

    (defconst au-themes-salina-night-palette-mappings-partial
      '((keyword green-cooler) (string red-warmer) ...))

The first holds the concrete colours, keyed by modus ramp role names.
The second names the syntax roles au actually calibrates (keyword, string,
type, ...) and points each at one ramp role. `modus-themes-generate-palette`
resolves the second through the first at load time; this script does the
same resolution in Python so emanix can consume the result as data instead
of shipping an Emacs dependency in its evaluation path.

Output is a JSON object keyed by theme name:

    {"au-salina-night": {
       "variant": "dark",
       "ramp":  {"bg-main": "#101414", "red": "#ba483e", ...},
       "roles": {"keyword": "#a8545e", "string": "#80644f", ...}}}

`ramp` is verbatim from the partial. `roles` is the mappings partial
resolved through `ramp`, with any entry that points at an unknown ramp
role dropped rather than emitted as a dangling name.

Run at build time by lib/au.nix. Also safe to run by hand.
"""

import json
import re
import sys
from pathlib import Path

RAMP_DEFCONST = "-palette-partial"
MAPPING_DEFCONST = "-palette-mappings-partial"

# au 0.4.4 ships 18 themes. Asserted rather than inferred: if upstream adds,
# removes or renames a theme, or changes the elisp shape so a file no longer
# parses, the run must fail loudly instead of quietly substituting a smaller
# palette set that still builds.
EXPECTED_THEMES = 18

# Matches (defconst <name> and captures the name, so the two alists in a
# theme file can be told apart. Both defconsts end in "-partial", and the
# mappings one also contains "-mappings", so ordering matters.
DEFCONST_RE = re.compile(r"\(defconst\s+([a-z0-9-]+)")
PAIR_RE = re.compile(r"\(([a-z0-9-]+)\s+(?:\"(#[0-9a-fA-F]{6})\"|([a-z0-9-]+))\)")


def quoted_list(text: str, start: int) -> str:
    """Return the body of the quoted list beginning at or after START.

    START is the index of the `'` before an opening paren. Returns the text
    between the outer parens, or "" if no balanced list is found. Elisp
    comments inside the list are stripped first so a `;` note containing a
    paren cannot unbalance the count.
    """
    open_at = text.find("(", start)
    if open_at == -1:
        return ""
    depth = 0
    for i in range(open_at, len(text)):
        ch = text[i]
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
            if depth == 0:
                return text[open_at + 1 : i]
    return ""


def strip_comments(body: str) -> str:
    """Drop `;`-to-end-of-line comments. au writes prose inside its alists."""
    return "\n".join(line.split(";", 1)[0] for line in body.splitlines())


def defconst_body(text: str, wanted_suffix: str) -> str:
    """Return the quoted alist body of the defconst whose name ends with
    WANTED_SUFFIX.

    A theme file defines `...-palette-partial` and
    `...-palette-mappings-partial`; the latter also ends with
    "-partial", so callers pass "-palette-mappings-partial" and
    "-palette-partial" and this picks the first name that matches exactly.
    """
    for m in DEFCONST_RE.finditer(text):
        name = m.group(1)
        if wanted_suffix == RAMP_DEFCONST:
            # Exclude the mappings defconst, which also ends in -partial.
            if not name.endswith(RAMP_DEFCONST) or name.endswith(MAPPING_DEFCONST):
                continue
        elif not name.endswith(wanted_suffix):
            continue
        return strip_comments(quoted_list(text, m.end()))
    return ""


def parse_alist(body: str) -> tuple[dict, dict]:
    """Parse `(key "hex")` and `(key other-key)` pairs into two dicts.

    Returns (hex_entries, alias_entries). JSON has no symbol type, so the
    two are separated here and rejoined by the caller once aliases can be
    resolved against hex entries.
    """
    hexes, aliases = {}, {}
    for key, hexval, alias in PAIR_RE.findall(body):
        if hexval:
            hexes[key] = hexval.lower()
        elif alias:
            aliases[key] = alias
    return hexes, aliases


def parse_variant(text: str) -> str | None:
    """Return "dark" or "light" from the modus-themes-theme declaration.

    au declares polarity explicitly:
      (modus-themes-theme 'au-salina-night 'au-themes "desc" 'dark 'palette ...)
    Falls back to None when the declaration is absent, which the caller
    treats as an error rather than guessing from colour brightness — a
    wrong polarity inverts ansiSlots and renders a light theme unreadable.
    """
    m = re.search(r"\(modus-themes-theme\s+'\S+\s+'\S+\s+\"[^\"]*\"\s+'(light|dark)", text)
    return m.group(1) if m else None


def extract(path: Path) -> tuple:
    """Return (name, record) for one au theme file, or (None, reason)."""
    text = path.read_text(encoding="utf-8")
    name = path.name[: -len("-theme.el")]

    variant = parse_variant(text)
    if variant is None:
        return None, "no modus-themes-theme polarity declaration"

    ramp_body = defconst_body(text, RAMP_DEFCONST)
    if not ramp_body:
        return None, "no palette-partial defconst"

    ramp, _ = parse_alist(ramp_body)
    if not ramp:
        return None, "palette-partial is empty"

    map_body = defconst_body(text, MAPPING_DEFCONST)
    # The mappings alist holds aliases, not hex literals, so it lands in the
    # second slot of parse_alist's return.
    _, alias_map = parse_alist(map_body) if map_body else ({}, {})

    # Resolve each syntax role through the ramp. A mapping whose target is
    # neither a ramp role nor another mapping is dropped: au's shared
    # `au-themes-palette-common` points some roles at modus's own names,
    # which are not in the partial and have no single hex here.
    roles = {}
    for role, target in alias_map.items():
        seen = set()
        while target in alias_map and target not in ramp and target not in seen:
            seen.add(target)
            target = alias_map[target]
        if target in ramp:
            roles[role] = ramp[target]

    return name, {"variant": variant, "ramp": ramp, "roles": roles}


def main() -> int:
    if len(sys.argv) < 2:
        print((__doc__ or "").strip(), file=sys.stderr)
        return 2

    src = Path(sys.argv[1])
    if not src.is_dir():
        print(f"extract-au-palettes: {src} is not a directory", file=sys.stderr)
        return 2

    files = sorted(src.glob("au-*-theme.el"))
    if not files:
        print(f"extract-au-palettes: no au-*-theme.el under {src}", file=sys.stderr)
        return 2

    out, problems = {}, []
    for path in files:
        name, record = extract(path)
        if name is None:
            problems.append(f"{path.name}: {record}")
            continue
        out[name] = record

    for p in problems:
        print(f"extract-au-palettes: skipped {p}", file=sys.stderr)
    if len(out) != EXPECTED_THEMES:
        print(
            f"extract-au-palettes: parsed {len(out)} themes, expected "
            f"{EXPECTED_THEMES}; got {sorted(out)}",
            file=sys.stderr,
        )
        return 1

    text = json.dumps(out, indent=2, sort_keys=True) + "\n"
    if len(sys.argv) > 2:
        Path(sys.argv[2]).write_text(text, encoding="utf-8")
    else:
        sys.stdout.write(text)
    return 0


if __name__ == "__main__":
    sys.exit(main())
