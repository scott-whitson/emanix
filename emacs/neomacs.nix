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
# That path is not upstream. patches/neomacs-late-gui-connection.patch carries
# it, and the derivation is patched here rather than the input being followed
# to a fork, so the pin in flake.lock stays the revision it names.
{ pkgs, neomacs, ... }:

# The overlay is applied here rather than to flake.nix's pkgs, so pkgs.neomacs
# is reachable only through this expression — the shape emacs/pwayl.nix uses.
((pkgs.extend neomacs.overlays.default).neomacs.overrideAttrs (old: {
  patches = (old.patches or [ ]) ++ [ ../patches/neomacs-late-gui-connection.patch ];
  # Written the way a maintainer generates one: git diff from the repository
  # root, so a/crates/neomacs/src/main.rs, against a source rooted at the
  # repository root. The default -p1 is right.
  patchFlags = [ "-p1" ];
}))
