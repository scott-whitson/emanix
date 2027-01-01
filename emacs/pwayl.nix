# The GPU Emacs: Emacs 31 with EWM's Wayland (pwayl) + Skia backend, from EWM's
# fork. Do not use upstream's `programs.ewm.withSkia`. See docs/decisions/gpu-emacs.md.
{ pkgs, ewm, ... }:

pkgs.callPackage "${ewm}/nix/emacs.nix" { inherit (pkgs) emacs31; }
