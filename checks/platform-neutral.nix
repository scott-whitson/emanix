# checks/platform-neutral.nix — emanix is built for no particular host platform.
#
# The distribution carries no knowledge of WSL or Windows (decision D10 of the
# 2026-12-16 fleet burn-down). A host that needs a workaround for its platform
# carries it in its own consumer flake. This fails on any match of the patterns
# below, case-insensitive, in code and prose alike.
#
# Excluded: docs/superpowers/ (specs and plans of work in progress, not edited
# to match the present), docs/decisions/ (dated decision records) and patches/
# (third-party patch bodies). This file is excluded because it holds the
# patterns on purpose.
#
# The second assertion holds the ordo split (E1): ordo brings its own Emacs
# dependencies, so the shared package list must not carry llm, async or plz,
# and the ACP adapter wrappers live with ordo, not in agent-acp/.
{ pkgs, emacsPkgs }:
let
  inherit (pkgs) lib;
  root = ./..;

  emacs = (import ../emacs/packages.nix { pkgs = emacsPkgs; }).mkEmacs {
    base = emacsPkgs.emacs-unstable-nox;
  };
  banned = [ "llm" "async" "plz" ];
  bannedPackages = lib.filter (p: lib.elem (p.pname or "") banned) emacs.explicitRequires;
  agentAcp = (builtins.readDir root) ? "agent-acp";

  packageMessage = ''
    emanix-platform-neutral: ordo's Emacs dependencies are back in emanix.
    ${lib.optionalString (bannedPackages != [ ])
      "emacs/packages.nix lists: ${toString (map (p: p.pname) bannedPackages)}"}
    ${lib.optionalString agentAcp "agent-acp/ exists."}
    ordo supplies these itself; remove them from emanix.
  '';
in
if bannedPackages != [ ] || agentAcp then throw packageMessage else
pkgs.runCommand "emanix-platform-neutral" { nativeBuildInputs = [ pkgs.ripgrep ]; } ''
  cd ${root}
  if rg -n -i --hidden \
      --glob '!.git' \
      --glob '!docs/superpowers/**' \
      --glob '!docs/decisions/**' \
      --glob '!patches/**' \
      --glob '!checks/platform-neutral.nix' \
      -e 'wsl' -e 'glazewm' -e '/mnt/c/' -e 'onedrive' . ; then
    echo
    echo "emanix-platform-neutral: the lines above name a host platform."
    echo "State the generic reason, or move the workaround to the consumer."
    exit 1
  fi
  touch $out
''
