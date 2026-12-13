{ pkgs, lib ? pkgs.lib }:

# Maps au-themes' 18 palettes (github.com/szymonwilczek/au-themes, GPL-3.0-or-later,
# pinned at d42e424) onto the 26 Catppuccin-named slots lib/themes.nix's
# generators index by name. lib/extract-au-palettes.py reads au's elisp as data.
#
# Three rules, all gated by tests/theme-colour.py via flake.nix's
# `palette-colour` check: accents come from au's SEMANTIC roles rather than its
# ramp roles and are placed before the neutral pool, which then gives up any
# role an accent would duplicate; the neutral ramp is derived by distance from
# the canvas, because the correct ordering flips polarity; and no two of the 26
# slots may hold the same colour.
#
# The measurements behind those rules, the rejected alternatives, and the known
# gap where Emacs still renders modus syntax, are in
# docs/decisions/au-theme-mapping.md.

let
  # Pinned so a rebuild cannot silently take a new au release.
  auSrc = pkgs.fetchFromGitHub {
    owner = "szymonwilczek";
    repo = "au-themes";
    rev = "d42e42436ecb4990e6462704ebf3ab234820d5c9";
    hash = "sha256-Dtxl5xaqRTO0UDDxy0wf1f1p4v0ugW7B51xpLp6u+7E=";
  };

  # Regenerates lib/au-palettes.json from au-themes. Evaluation reads the
  # committed copy instead of this, because reading a derivation's output
  # forces a build during evaluation (import-from-derivation) and
  # `nix flake check --no-build` cannot build — so the gate could never pass.
  # The `palette-freshness` check diffs this against the committed file, so
  # the two cannot drift.
  #
  # To refresh after bumping the rev above, from the repository root:
  #
  #   cp "$(nix-build --no-out-link -E '
  #     (import ./lib/au.nix { pkgs = import <nixpkgs> {}; }).regenerate')" \
  #     lib/au-palettes.json
  #
  # flake.nix's palette-freshness check fails until the file matches.
  auJson = pkgs.runCommand "emanix-au-palettes.json" { } ''
    ${pkgs.python3}/bin/python3 ${./extract-au-palettes.py} ${auSrc} $out
  '';

  au = builtins.fromJSON (builtins.readFile ./au-palettes.json);

  # ── colour maths ────────────────────────────────────────────────────
  # HSL lightness, used only to ORDER roles relative to the canvas.
  #
  # A gamma-corrected relative luminance would be the textbook choice, but
  # Nix has no exponent operator and `builtins.pow` does not exist, and HSL
  # lightness is what tests/theme-colour.py measures with, so the two agree
  # by construction — which also means the script's monotonicity gates cannot
  # catch an ordering this sort gets wrong. A weighted sRGB sum was tried
  # first and rejected: it disagrees with HSL on saturated roles (`fg-alt`
  # and `fg-var` are teals and blues in several au themes, not greys), which
  # produced a text ramp monotonic in the sum and visibly wrong on screen.
  #
  # Do not reuse this to measure contrast. tests/theme-colour.py does that
  # properly, run by the `palette-colour` check in flake.nix.
  channels = hex:
    let s = lib.removePrefix "#" hex;
    in {
      r = lib.fromHexString (builtins.substring 0 2 s);
      g = lib.fromHexString (builtins.substring 2 2 s);
      b = lib.fromHexString (builtins.substring 4 2 s);
    };

  lightness = hex:
    let
      c = channels hex;
      hi = lib.max c.r (lib.max c.g c.b);
      lo = lib.min c.r (lib.min c.g c.b);
    in
    (hi + lo) / 2.0;

  # ── role resolution ─────────────────────────────────────────────────
  # au exposes the concrete colours under `ramp` (bg-main, red-warmer, ...)
  # and the calibrated syntax names under `roles` (keyword, string, ...).
  # Either may be referenced below; ramp wins on a name that appears in both.
  resolve = t: role: t.ramp.${role} or t.roles.${role} or null;

  withLuminance = t: roles:
    let
      entries = map (r: { name = r; value = resolve t r; }) roles;
      present = lib.filter (x: x.value != null) entries;
    in
    map (x: x // { l = lightness x.value; }) present;

  canvas = t: resolve t "bg-main";

  # Roles ordered most-prominent-first: brightest for a dark theme, darkest
  # for a light one, and only ever counted on the side of the canvas they
  # are supposed to sit on. Reversing this list gives nearest-to-canvas
  # first, which is the surface ordering.
  byProminence = t: roles:
    let
      canvasL = lightness (canvas t);
      xs = withLuminance t roles;
      away = lib.filter (x: x.l > canvasL) xs;
      near = lib.filter (x: x.l < canvasL) xs;
      ascending = lib.sort (a: b: a.l < b.l);
    in
    if t.variant == "dark"
    then lib.reverseList (ascending away)
    else ascending near;

  # au ALIASES its roles — `variable` resolves to the same hex as `fg-var`
  # in all 18 themes, `property` to `fg-alt` in 11, `type` to `fg-alt` in 5.
  # So
  # the accent table cannot be chosen to be disjoint from the neutral pool
  # (only twelve roles are, and fourteen accent slots need filling), and the
  # neutral pool cannot simply be trusted to avoid the accents. Whichever
  # side loses the race, the loser must pick a different colour, and the
  # side that can do so without changing meaning is the neutral one: a
  # text slot one step dimmer is unremarkable, whereas an accent silently
  # collapsing onto text is the bug this whole file exists to avoid.
  #
  # au also aliases its SURFACE roles to each other — `bg-dim` and
  # `bg-inactive` are the same hex in salina-night (#161c1c) and in
  # whispergrove-day (#c1c3bb) — so ordering by lightness alone hands the
  # same hex to two slots. That is invisible in one app and obvious in btop,
  # where `selected_bg` and `meter_bg` would be the same colour. Keep the
  # first (most extreme) occurrence of each value and drop the rest.
  distinctByValue = xs:
    let
      go = seen: acc: rest:
        if rest == [ ] then
          acc
        else
          let
            x = builtins.head rest;
            more = builtins.tail rest;
          in
          if builtins.elem x.value seen
          then go seen acc more
          else go (seen ++ [ x.value ]) (acc ++ [ x ]) more;
    in
    go [ ] [ ] xs;

  zipSlots = names: values:
    lib.listToAttrs (lib.zipListsWith (n: v: { name = n; value = v.value; }) names values);

  # ── the tables ──────────────────────────────────────────────────────
  # emanix slot <- au SEMANTIC role. Verified mutually distinct in all 18
  # themes; see tests/theme-colour.py, which fails if that stops holding.
  # The roles are not chosen for their names — au's `type` is a teal in
  # salina-night — but for the separation au's own test suite guarantees
  # between them, which is what emanix's ANSI slots actually need.
  # Roles deliberately NOT in this table, all measured rather than assumed:
  #
  #   accent-0..3  au aliases them onto other roles: `accent-3` resolves to
  #                the same hex as `constant` in 18 of 18 themes, `accent-0`
  #                to the same as `warning` in 9.
  #   warning      equals `keyword` in both yerba themes.
  #   variable-use au defines it AS `fg-main`, in all 18 themes, so it is
  #                the text colour under another name.
  #   identifier   likewise resolves into the neutral ramp.
  #
  # `variable` (== fg-var in 18/18) and `property` (== fg-alt in 11/18) DO
  # appear below and DO alias the neutral pool. They are kept because only 12
  # roles are entirely free of that alias and there are 14 accent slots, so
  # the alias is unavoidable somewhere; mkPalette resolves it in favour of
  # the accent, and the pool is wide enough to absorb the loss.
  #
  # Any edit here must keep all 14 mutually distinct in every theme;
  # tests/theme-colour.py fails when it does not.
  accentRoles = {
    red = "err";
    green = "type";
    yellow = "constant";
    blue = "fnname";
    pink = "keyword";
    teal = "string";
    mauve = "preprocessor";
    maroon = "variable";
    peach = "number";
    sky = "bracket";
    sapphire = "operator";
    lavender = "property";
    # rosewater is emanix's cursor and selection colour, so it takes the
    # role with the highest worst-case contrast against the canvas of the 14
    # (3.73:1, against whispergrove-morning, the dimmest theme). `bracket`
    # was the worst at 2.75:1. Nothing else in the set is measured this way.
    rosewater = "builtin";
    flamingo = "fg-link";
  };

  # Prominent text first. All are au ramp roles, all neutral, and all
  # present in every theme.
  textRoles = [
    "fg-main"
    "fg-var"
    "fg-alt"
    "fg-dim"
    "fg-line-number-inactive"
    "border"
  ];
  textSlots = [ "text" "subtext1" "subtext0" "overlay2" "overlay1" "overlay0" ];

  # Text and surfaces draw from ONE pool, not two. au's themes alias heavily
  # enough that neither pool is reliably big enough alone — parchment-night
  # resolves its six text roles to five distinct colours — and because
  # `distinctByValue` drops aliases before the slots are filled, a short pool
  # silently produces a palette with a missing surface rather than an error
  # at the point of the mistake. `checkSlots` catches it, but only after the
  # fact; sharing the pool means the twelve neutrals an emanix palette needs
  # come from sixteen candidate roles instead of six plus ten.
  neutralRoles = textRoles ++ surfaceRoles;

  # Surfaces, unordered here — byProminence decides. `bg-popup` and the
  # diff backgrounds are deliberately absent: the former sits on the wrong
  # side of the canvas in light themes, the latter are chromatic.
  # More roles than there are surface slots, on purpose: distinctByValue
  # removes au's aliases, and this pool is what is left to draw from. If it
  # ever runs short, `checkSlots` fails the evaluation rather than rendering
  # a palette with a missing surface.
  surfaceRoles = [
    "bg-hl-line"
    "bg-dim"
    "bg-inactive"
    "bg-popup"
    "bg-alt"
    "bg-active"
    "bg-hover"
    "bg-hover-secondary"
    "bg-completion"
    "bg-mode-line-active"
  ];
  surfaceSlots = [ "mantle" "crust" "surface0" "surface1" "surface2" ];

  # Slots an emanix palette needs beyond the fourteen accents:
  # 6 text + 5 surface. `base` is the canvas itself, not a pool member.
  neutralSlots = 11;

  mkPalette = name: t:
    let
      accents = lib.mapAttrs (_: role: resolve t role) accentRoles;
      accentValues = lib.attrValues accents;
      # Accents are placed first and win their colours; the neutral pool then
      # gives up any role that would repeat one. This is what keeps the
      # `maroon`/`lavender` aliases above from turning into duplicated text
      # slots, and it costs nothing where there is no alias: the pool is
      # 17 roles and 12 of them survive even in the worst theme.
      ordered = distinctByValue (
        lib.filter (x: !(builtins.elem x.value accentValues)) (byProminence t neutralRoles)
      );
      textSlice = lib.take 6 ordered;
      # `ordered` runs most-prominent-first, so its tail is what sits nearest
      # the canvas — exactly the surface ordering, nearest first.
      surfaceSlice = lib.take 5 (lib.reverseList ordered);
    in
    {
      variant = t.variant;
      # Host theme for Emacs. au's own themes are a NonGNU ELPA package
      # emanix does not depend on, so Emacs today loads modus and applies
      # only the base/text/surface overrides emanix-theme.el derives from
      # colors.toml. Those overrides cover 11 modus roles, so Emacs renders
      # plain modus syntax for every au palette. Making Emacs match the
      # terminal needs a modus override alist generated from au's ramp, which
      # nothing emits yet — see the note in lib/themes.nix.
      emacsTheme = if t.variant == "dark" then "modus-vivendi" else "modus-operandi";
      colors = accents
        // zipSlots textSlots textSlice
        // zipSlots surfaceSlots surfaceSlice
        // { base = canvas t; };
      # What the slices above left unused, and how many distinct colours they
      # had to choose from. Both are diagnostics: nothing renders them, but
      # checkSlots reports them when a theme cannot fill the contract.
      neutralPool = lib.length ordered;
    };

  # Name-based, not count-based. A count of 26 is satisfied by a duplicated
  # value, by a missing slot paired with a stray one, or by a `null` that
  # only explodes later inside a generator — so the names are checked
  # against the contract, the values are checked for a namespace-safe format,
  # and the values are checked for repeats. `tests/theme-colour.py` re-checks
  # the same properties from the generator side, so a disagreement between
  # the two is itself a signal.
  expectedSlots = [
    "rosewater"
    "flamingo"
    "pink"
    "mauve"
    "red"
    "maroon"
    "peach"
    "yellow"
    "green"
    "teal"
    "sky"
    "sapphire"
    "blue"
    "lavender"
    "text"
    "subtext1"
    "subtext0"
    "overlay2"
    "overlay1"
    "overlay0"
    "surface2"
    "surface1"
    "surface0"
    "base"
    "mantle"
    "crust"
  ];
  checkSlots = name: p:
    let
      got = lib.attrNames p.colors;
      missing = lib.subtractLists got expectedSlots;
      extra = lib.subtractLists expectedSlots got;
      values = lib.attrValues p.colors;
      badFormat = lib.filter (v: !(builtins.isString v && builtins.match "#[0-9a-f]{6}" v != null)) values;
      dupes = lib.unique (lib.filter (v: lib.count (x: x == v) values > 1) values);
      die = why: throw ''
        lib/au.nix: ${name} ${why}.
        Roles resolved: ${toString p.neutralPool} distinct neutral colours to
        fill ${toString neutralSlots} non-accent slots plus the canvas.
        Fix accentRoles or the textRoles/surfaceRoles pools; do not widen the
        contract, which the generators in lib/themes.nix depend on.'';
    in
    if missing != [ ] then die "is missing slots ${lib.concatStringsSep ", " missing}"
    else if extra != [ ] then die "has unexpected slots ${lib.concatStringsSep ", " extra}"
    else if badFormat != [ ] then die "has values that are not #rrggbb: ${lib.concatStringsSep ", " (map toString badFormat)}"
    else if dupes != [ ] then die "repeats colours across slots: ${lib.concatStringsSep ", " dupes}"
    else p;

in
{
  # The whole public surface: name -> { variant, emacsTheme, colors }, shaped
  # exactly like the hand-written palettes in lib/themes.nix. au's own
  # ramp/mappings vocabulary was dropped rather than carried, because nothing
  # consumed it and a second colour vocabulary beside the 26 compatible slots
  # is an invitation to use the wrong one.
  mapped = lib.mapAttrs (name: t: checkSlots name (mkPalette name t)) au;

  # Not part of the palette surface: the derivation that regenerates
  # lib/au-palettes.json, read only by flake.nix's palette-freshness check.
  regenerate = auJson;
}
