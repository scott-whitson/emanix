# The GPU Emacs: Emacs 31 with EWM's native Wayland (pwayl) + Skia backend,
# from EWM's fork, and the EWM tier's base. The only place this expression
# exists, so modules/ewm.nix and emacs/packages.nix build one derivation.
#
# The channel's `emacs31` supplies the recipe, flags and deps; the fork
# replaces `src`. Its `passthru.pkgs` follows the final derivation, so the
# package set ewm builds ewm.el through is already this Emacs's own.
# Upstream's `programs.ewm.withSkia` must not be used.
# See docs/decisions/gpu-emacs.md.
{ pkgs, ewm, ... }:

pkgs.callPackage "${ewm}/nix/emacs.nix" { inherit (pkgs) emacs31; }
