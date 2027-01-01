# The one emanix Emacs build site: the package list and `mkEmacs`.
{ pkgs, ... }:
let
  list = epkgs: with epkgs; [
    meow
    avy
    ace-window
    vertico
    orderless
    consult
    marginalia
    embark
    embark-consult # embark warns without it once consult is loaded
    corfu
    dirvish
    magit
    org-roam
    org
    catppuccin-theme
    (trivialBuild {
      pname = "markdown-modern";
      version = "2.0.0";
      src = pkgs.fetchFromGitHub {
        owner = "rjprins";
        repo = "markdown-modern";
        rev = "58e1d0e6cdeaa6c8610bb90acdf3ba3083e22ae1";
        hash = "sha256-i9I1jGr3ixbcOyRqpblCC+ehCfuMKzeUmTwB0V/+Auk=";
      };
      # trivialBuild compiles *.el at the source root only.
      preBuild = ''
        cp lisp/*.el .
      '';
    })
    visual-fill-column
    org-modern
    org-appear
    transient # ghostel's menu uses it directly
    nix-ts-mode
    apheleia
    # Grammars land in <deps>/lib, which Emacs does not search; config.el adds
    # it to `treesit-extra-load-path'.
    (treesit-grammars.with-grammars (g: [
      g.tree-sitter-nix
      g.tree-sitter-python
      g.tree-sitter-html
      g.tree-sitter-css
      g.tree-sitter-markdown
      g."tree-sitter-markdown-inline"
    ]))
  ];
in
{
  # base           the host's Emacs derivation.
  # extraPackages  what the caller adds to the shared list.
  # nativeModules  false for a base that ships no `emacs-module.h` (Neomacs):
  #                ghostel cannot build there, so the build gets eat instead.
  mkEmacs = { base, extraPackages ? (_: [ ]), nativeModules ? true }:
    (pkgs.emacsPackagesFor base).emacsWithPackages
      (epkgs:
        list epkgs
        ++ [ (if nativeModules then epkgs.ghostel else epkgs.eat) ]
        ++ extraPackages epkgs);
}
