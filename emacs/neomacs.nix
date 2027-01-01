# The Neomacs base: Emacs with a Rust core and a wgpu display engine.
# See docs/decisions/neomacs.md.
{ pkgs, neomacs, ... }:

let
  raw = (pkgs.extend neomacs.overlays.default).neomacs;
in
# EWM builds its elisp through `passthru.pkgs`, which must be this derivation's.
raw.overrideAttrs (old: {
  passthru = (old.passthru or { }) // {
    pkgs = pkgs.emacsPackagesFor raw;
  };
})
