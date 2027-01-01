# The distribution names no host platform, no consumer host and no ordo symbol.
# A host that needs a platform workaround carries it in its consumer flake.
# ordo supplies its own Emacs dependencies, so the shared package list must not
# carry them. This file is excluded because it holds the patterns.
{ pkgs, emacsPkgs }:
let
  inherit (pkgs) lib;
  emacs = (import ../emacs/packages.nix { pkgs = emacsPkgs; }).mkEmacs {
    base = emacsPkgs.emacs31-nox;
  };
  banned = lib.filter (p: lib.elem (p.pname or "") [ "llm" "async" "plz" ]) emacs.explicitRequires;
in
assert lib.assertMsg (banned == [ ] && !(builtins.pathExists ../agent-acp))
  "platform-neutral: ordo's Emacs dependencies (llm, async, plz, agent-acp/) are back in emanix";
pkgs.runCommand "emanix-platform-neutral" { nativeBuildInputs = [ pkgs.ripgrep ]; } ''
  cd ${./..}
  scan() { ! rg -n -i --hidden --glob '!.git' --glob '!checks/platform-neutral.nix' "$@" .; }

  scan -e 'wsl' -e 'glazewm' -e '/mnt/c/' -e 'onedrive' \
    -e '\brafik\b' -e '\bwhistle\b' -e '\bdatacore\b' -e '\bzord' || {
    echo "platform-neutral: the lines above name a host platform or a consumer's host."
    echo "State the generic reason, or move the workaround to the consumer."
    exit 1
  }
  scan --glob '*.el' --glob '*.nix' -e '\bordo-' || {
    echo "platform-neutral: the lines above name an ordo symbol. ordo is a consumer's package."
    exit 1
  }
  touch $out
''
