# The ARC chat glue in emanix-arc-chat.el, unit-tested. It does not load ARC,
# so a plain batch Emacs runs it on every `nix flake check'.
{ pkgs, ... }:
pkgs.runCommand "arc-chat-glue-tests" { } ''
  export HOME=$(mktemp -d)
  ${pkgs.emacs-unstable-nox}/bin/emacs -Q --batch \
    -L ${../emacs/lisp} \
    -L ${../emacs/test} \
    -l ert \
    -l emanix-arc-chat \
    -l emanix-arc-chat-tests \
    -f ert-run-tests-batch-and-exit
  touch $out
''
