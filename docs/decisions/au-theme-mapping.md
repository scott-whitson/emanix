# Mapping au-themes onto emanix's 26 slots

Adopted 2026-11-28. `lib/au.nix` reads the 18 palettes from
[au-themes](https://github.com/szymonwilczek/au-themes) (GPL-3.0-or-later,
pinned at `d42e424`) and maps them onto the 26 Catppuccin-named colour slots
the generators in `lib/themes.nix` index by name. `tests/theme-colour.py`
gates the result as the `palette-colour` flake check.

## Why a mapping and not a rename

The obvious approach is to line the two vocabularies up by name: `green` takes
au's `green`, `red` takes au's `red`, and so on. That produces collisions
rather than a palette, because **au's ramp role names carry no stable hue**.

Measured across all 18 themes, for the same role name:

| role | hue range across the 18 themes |
| --- | --- |
| `red-faint` | 0° – 213° (the whole wheel) |
| `green` | 24° – 198° (includes both cyan and orange) |
| `blue` | 27° – 332° (includes orange and purple) |
| `bg-main`, `bg-dim`, `fg-main` | stable — L 84 light / 5–7 dark |

`au-salina-night`'s `green` is `#199a94`, a teal. Its `green-warmer` is
`#a97248`, an orange-brown. Its `green-cooler` is `#a8545e`, a red-brown. The
ramps are perceptual-adjacency choices, not hue families: au spreads hues
across ramp roles on purpose so neighbouring tokens differ, which is the
mechanism behind its isoluminance and colour-blindness separation gates.

What au *does* guarantee is separation between its **semantic** roles
(`keyword`, `string`, `type`, ...). The accent table is therefore authored
against those, and the six ANSI accents are drawn from six roles verified
mutually distinct in all 18 themes.

## au aliases role names onto each other

This is the trap the mapping has to survive. Measured:

| relationship | themes |
| --- | --- |
| `variable` == `fg-var` | 18 / 18 |
| `variable-use` == `fg-main` | 18 / 18 |
| `accent-3` == `constant` | 18 / 18 |
| `property` == `fg-alt` | 11 / 18 |
| `accent-0` == `warning` | 9 / 18 |
| `type` == `fg-alt` | 5 / 18 |
| `warning` == `keyword` | 2 / 18 (both yerba themes) |

Only twelve semantic roles are entirely free of an alias onto the neutral
pool, and fourteen accent slots need filling, so the alias is unavoidable
somewhere. `mkPalette` resolves it in favour of the accent: accents are placed
first and the neutral pool gives up any role whose colour an accent already
took. The pool is 17 roles and at least 12 distinct colours survive even in
the worst theme, against the 11 the non-accent slots need.

Getting this backwards is invisible in review and obvious in use. The first
version of this mapping put `maroon` on `variable` and `lavender` on
`property`, which meant every au palette shipped a text slot duplicating an
accent slot, and `au-mysterium`'s `green` was the same hex as its `subtext0`
— corrupting two ANSI table indices. No gate caught it, because the gate
compared surfaces with surfaces and accents with accents.

au also aliases its *surface* roles to each other: `bg-dim` and `bg-inactive`
are the same hex in salina-night (`#161c1c`) and in whispergrove-day
(`#c1c3bb`). Ordering surfaces by lightness therefore hands the same colour
to two slots unless duplicates are removed, which would make btop's
`selected_bg` and `meter_bg` identical.

## Rejected: ordering the neutral ramp by weighted sRGB

`lib/au.nix` sorts the neutral pool by HSL lightness. A weighted sRGB sum
(`0.2126r + 0.7152g + 0.0722b`) was tried first and rejected: it disagrees
with HSL on saturated roles, and `fg-alt`/`fg-var` are teals and blues in
several au themes rather than greys. The result was a text ramp that was
monotonic in the sum and visibly wrong on screen.

The honest limitation of the shipped sort is that HSL lightness is a proxy,
not perceptual lightness, and it is the same metric `tests/theme-colour.py`
measures with — so the script's monotonicity gates cannot catch an ordering
the sort gets wrong. A saturated role and a grey of equal HSL lightness are
treated as equally prominent. Sorting by true relative luminance is the fix;
it needs a piecewise approximation of the sRGB transfer function, because Nix
has no exponent operator and `builtins.pow` does not exist.

## Open: Emacs renders modus syntax, not au's

The six non-Emacs generators render the mapped colours. Emacs does not.
`emanix-theme.el` derives 11 modus palette overrides from `colors.toml`
(`bg-main`, `fg-main`, the tab bar, the mode line), and the au palettes name
`modus-vivendi`/`modus-operandi` as their host theme. Emacs therefore draws
au's background and foreground with modus's own syntax colours, so under
`au-salina-night` the terminal and Emacs disagree on every token colour.

Exit condition: emit a modus `common-palette-overrides` alist built from au's
ramp into each theme directory next to `colors.toml`, and have
`emanix-theme.el` prefer it when present. `lib/au.nix` reads that ramp
already; nothing exports it today. Until then the au palettes are
terminal-and-tooling themes, not full replacements for `catppuccin-mocha`.
