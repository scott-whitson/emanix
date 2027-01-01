# The runtime theme tree: one directory per palette, with every file the elisp
# theme switcher reads at switch time.
{ pkgs, lib ? pkgs.lib }:
let
  t = import ./themes.nix { inherit pkgs lib; };

  mkThemeDir = name: palette:
    pkgs.runCommand "emanix-theme-${name}" { } ''
      mkdir -p $out
      cp ${pkgs.writeText "gtk.conf" (t.gtk name palette)} $out/gtk.conf
      cp ${pkgs.writeText "btop.theme" (t.btop palette)} $out/btop.theme
      cp ${pkgs.writeText "swaylock.conf" (t.swaylock palette)} $out/swaylock.conf
      cp ${pkgs.writeText "emacs-overrides.el" (t.modus palette)} $out/emacs-overrides.el
      printf '%s\n' ${lib.escapeShellArg palette.variant} > $out/variant
      printf '%s\n' ${lib.escapeShellArg palette.emacsTheme} > $out/emacs-theme
    '';
in
pkgs.runCommand "emanix-themes" { } (''
  mkdir -p $out
'' + lib.concatStringsSep "\n"
  (lib.mapAttrsToList (n: p: "cp -r ${mkThemeDir n p} $out/${n}") t.palettes))
