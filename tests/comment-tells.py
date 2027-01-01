#!/usr/bin/env python3
"""Report the marks of machine-written prose in comments and documents.

Usage: comment-tells.py FILE...

Each finding is `path:line: id: text`. A line that holds `tell-ok` is exempt,
and so is the line after it. The exit status is 1 when there is a finding.
"""
import os
import re
import sys

# Rules for every comment and every Markdown line.
PROSE = {
    "vocabulary": r"\b(additionally|crucial|delve|enhance[sd]?|intricate|pivotal|showcase|tapestry"
                  r"|testament|vibrant|utili[sz]e[sd]?|leverag(e[sd]?|ing)|facilitate[sd]?"
                  r"|seamless(ly)?|robust|comprehensive|furthermore|moreover)\b",
    "fancy-is": r"\b(serves? as|stands? as|boasts?)\b",
    "ing-clause": r", (ensuring|highlighting|reflecting|showcasing|enabling|allowing|making it) ",
    "not-just": r"\bnot (only|merely)\b.*\bbut\b",
    "dash": r"—| -- (?=[a-z])",
    "arrow": r"→|->|=>",
    "emoji": r"[\u2600-\u27bf\U0001f300-\U0001faff]",
    "filler": r"\b(basically|simply|just|really|actually|essentially|in order to|it is worth|please note)\b",
}

# Rules for comments only.
COMMENT = {
    "narration": r"^(this (function|module|file|code|block|section|helper|script) |here we |now we |we (now|then|first) "
                 r"|note that |let's |first,|finally,)",
    "history": r"\b(previously|formerly|was (removed|renamed|moved|replaced|added))\b",
    "label": r"\b(NOTE|IMPORTANT|NB|WARNING):",
    "banner": r"[=─═*~#-]{6,}",
    "step": r"^(step \d|\d+[.)] )",
}
UPPER = {"label"}

MARKER = {"nix": "#", "sh": "#", "py": "#", "yml": "#", "el": ";"}
MAX_BLOCK = 15


def kind(path):
    ext = path.rsplit(".", 1)[-1] if "." in path.rsplit("/", 1)[-1] else ""
    if ext in MARKER or ext == "md":
        return ext
    try:
        with open(path, encoding="utf-8") as f:
            return "sh" if f.readline().startswith("#!") else None
    except (OSError, UnicodeDecodeError):
        return None


def comment(line, marker):
    """The comment text of LINE, or None. A marker inside a string can match."""
    m = re.search(r"(^|\s)" + re.escape(marker) + r"+(\s|$)", line)
    return None if m is None or line.startswith("#!") else line[m.end():].strip()


def scan(path):
    k = kind(path) if os.path.isfile(path) else None
    if k is None:
        return
    with open(path, encoding="utf-8") as f:
        lines = f.read().splitlines()
    rules = dict(PROSE, **({} if k == "md" else COMMENT))
    if k == "md":
        del rules["arrow"]
    block = 0
    fenced = False
    for n, line in enumerate(lines, 1):
        if k == "md" and line.lstrip().startswith("```"):
            fenced = not fenced
            continue
        if fenced or "tell-ok" in line or (n > 1 and "tell-ok" in lines[n - 2]):
            continue
        # Code in a document is not prose.
        text = re.sub(r"`[^`]*`", "", line) if k == "md" else comment(line, MARKER[k])
        if k != "md":
            block = block + 1 if text is not None and line.lstrip().startswith(MARKER[k]) else 0
            if block == MAX_BLOCK + 1:
                yield n, "long-block", f"more than {MAX_BLOCK} comment lines in a row"
        if not text:
            continue
        for rule, pattern in rules.items():
            if re.search(pattern, text, 0 if rule in UPPER else re.IGNORECASE):
                yield n, rule, text[:90]


def main(paths):
    found = 0
    for path in paths:
        for n, rule, text in scan(path):
            print(f"{path}:{n}: {rule}: {text}")
            found += 1
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
