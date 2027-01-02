# The runtime theme tree: one directory per palette, with every file the elisp
# theme switcher reads at switch time.
{ pkgs, lib ? pkgs.lib }:
let
  t = import ./themes.nix { inherit pkgs lib; };

  files = name: palette: {
    "gtk.conf" = t.gtk name palette;
    "btop.theme" = t.btop palette;
    "swaylock.conf" = t.swaylock palette;
    "emacs-overrides.el" = t.modus palette;
    variant = palette.variant + "\n";
    emacs-theme = palette.emacsTheme + "\n";
  };
in
pkgs.runCommand "emanix-themes" { } (lib.concatStrings (lib.mapAttrsToList
  (name: palette: "mkdir -p $out/${name}\n" + lib.concatStrings (lib.mapAttrsToList
    (file: text: "printf %s ${lib.escapeShellArg text} > $out/${name}/${file}\n")
    (files name palette)))
  t.palettes))
