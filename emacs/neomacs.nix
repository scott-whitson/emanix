# The Neomacs base: Emacs with its C core reimplemented in Rust and a wgpu
# display engine. The third value of emanix.emacs.base, beside emacs/pwayl.nix
# (the EWM tier's GPU build) and pkgs.emacs-unstable-pgtk (everything else).
#
# Not a replacement for pwayl on an EWM host: EWM presents its frames through
# pwayl's window system and Neomacs has no pwayl backend.
# home/emacs-daemon.nix refuses that combination rather than leaving a host with
# a desktop it cannot draw. See docs/decisions/neomacs.md.
{ pkgs, neomacs, ... }:

# The overlay is applied here rather than to flake.nix's pkgs, so pkgs.neomacs
# is reachable only through this expression — the shape emacs/pwayl.nix uses.
(pkgs.extend neomacs.overlays.default).neomacs
