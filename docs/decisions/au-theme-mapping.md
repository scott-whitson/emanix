# Mapping au-themes onto emanix's 26 slots

The 18 `au-*` palettes in `lib/palettes.json` are
[au-themes](https://github.com/szymonwilczek/au-themes) (GPL-3.0-or-later,
revision `d42e424`) mapped onto the 26 Catppuccin-named slots that the
generators in `lib/themes.nix` index by name. `tests/theme-colour.py` gates the
result as the `palette-colour` flake check. The file is committed data: nothing
regenerates it. Apply the rules below when you map a new au revision.

## Map by semantic role, never by colour name

au's ramp role names carry no stable hue. Across the 18 themes:

| role | hue range |
| --- | --- |
| `red-faint` | 0° – 213° |
| `green` | 24° – 198° (includes cyan and orange) |
| `blue` | 27° – 332° (includes orange and purple) |
| `bg-main`, `bg-dim`, `fg-main` | stable |

au guarantees separation only between its semantic roles (`keyword`, `string`,
`type`, ...). The accent slots take those, and the six ANSI accents come from
six roles that are mutually distinct in all 18 themes.

## au aliases role names onto each other

| relationship | themes |
| --- | --- |
| `variable` == `fg-var` | 18 / 18 |
| `variable-use` == `fg-main` | 18 / 18 |
| `accent-3` == `constant` | 18 / 18 |
| `property` == `fg-alt` | 11 / 18 |
| `accent-0` == `warning` | 9 / 18 |
| `type` == `fg-alt` | 5 / 18 |
| `warning` == `keyword` | 2 / 18 (both yerba themes) |

Place the accents first. The neutral slots then give up any role whose colour
an accent took. In the other order a text slot duplicates an accent slot, and
two ANSI indices show the same colour.

au also aliases surface roles: `bg-dim` and `bg-inactive` are the same hex in
salina-night and in whispergrove-day. Remove duplicates before you order the
surfaces by lightness.

## Order the neutral ramp by HSL lightness

A weighted sRGB sum (`0.2126r + 0.7152g + 0.0722b`) disagrees with HSL on
saturated roles, and `fg-alt` and `fg-var` are teals and blues in several
themes. The text ramp it produced was visibly wrong.

HSL lightness is a proxy for perceptual lightness, and `tests/theme-colour.py`
measures with the same metric, so its monotonicity gates cannot catch an
ordering that the sort gets wrong.

## Emacs: one generator, no elisp per theme

`lib/themes.nix`'s `modus` generator writes the whole Modus palette of a theme
as `emacs-overrides.el`, from the same 26 slots. `emanix-theme.el` reads that
file. Modus is the host theme, so no theme package is needed.

- The generator sets only the base of each of the six chromatic families.
  Modus derives `-warmer`, `-cooler` and `-faint`. Accent slots carry no hue
  for a mapped palette, so filling `red-cooler` from `maroon` gave a blue under
  au-salina-night.
- The generator writes list entries, `(role "#rrggbb")`.
