# Font symbol coverage

**Applies to** the symbol-fontset block in `emacs/config.el`.

## Decision

Map the Private Use Areas to Symbols Nerd Font Mono, from the frame hooks.

## Why the ranges are explicit

<!-- tell-ok -->
Ordinary Unicode symbols (⏵ ⏸ ⏺ ✻ ✦) fall back through fontconfig to
`pkgs.noto-fonts`. Icon glyphs do not: the top bar draws battery, volume and
network from the Material Design set at U+F0000–U+FFFFD, and Emacs's fallback
does not reach the Private Use Areas. Without the ranges, U+F0079 resolves to
no font.

The Mono variant is required. The proportional "Symbols Nerd Font" breaks the
character grid of a monospace top bar.

## Why the frame hooks

The daemon has no frame at startup. A new frame realizes the default face into
a fresh fontset that does not carry rules applied at load time, so the glyphs
render as empty boxes after every restart. The calls are idempotent.

## Media-control characters

No font draws the media-control characters at the 9px cell, so font selection
cannot fix their advance width. The display table in `config.el` handles them.
