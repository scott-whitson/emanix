# The Neomacs base: Emacs with its C core reimplemented in Rust and a wgpu
# display engine. The third value of emanix.emacs.base, beside emacs/pwayl.nix
# (the EWM tier's GPU build) and pkgs.emacs-unstable-pgtk (everything else).
#
# It is the EWM host's Emacs as well as the standalone one. EWM presents its
# frames through pwayl's window system, and Neomacs reaches EWM's compositor
# over Wayland instead: the daemon starts unhosted, `ewm-start-module` brings
# the compositor up inside it, and the first graphical frame opens the
# connection. See docs/decisions/neomacs.md.
#
# That path is not upstream yet. flake.nix takes Neomacs from the owner's fork,
# branch emanix-late-gui: an upstream revision plus the late-connection series.
{ pkgs, neomacs, ... }:

let
  # The overlay is applied here rather than to flake.nix's pkgs, so pkgs.neomacs
  # is reachable only through this expression — the shape emacs/pwayl.nix uses.
  raw = (pkgs.extend neomacs.overlays.default).neomacs;
in
# `passthru.pkgs` is what EWM's nix/default.nix builds its own elisp through
  # (`emacsPackage.pkgs.trivialBuild`), so a base without it cannot be the EWM
  # host's Emacs at all. The self-reference is deliberate: it is what makes the
  # package set and the binary the same derivation, which is what keeps byte-code
  # compiled against one from being loaded by the other. emacs/pwayl.nix carries
  # the same attribute for the same reason.
raw.overrideAttrs (old: {
  passthru = (old.passthru or { }) // {
    pkgs = pkgs.emacsPackagesFor raw;
  };
})
