# The ordo chat glue in emanix-ordo-chat.el, unit-tested. It does not load ordo,
# so a plain batch Emacs runs it on every `nix flake check'.
{ pkgs, ... }:
pkgs.runCommand "ordo-chat-glue-tests" { } ''
  export HOME=$(mktemp -d)
  ${pkgs.emacs-unstable-nox}/bin/emacs -Q --batch \
    -L ${../emacs/lisp} \
    -L ${../emacs/test} \
    -l ert \
    -l emanix-ordo-chat \
    -l emanix-ordo-chat-tests \
    -f ert-run-tests-batch-and-exit
  touch $out
''
