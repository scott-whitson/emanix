# Which terminal `C-c t' opens. emacs/packages.nix drops ghostel from an Emacs
# that cannot build a native module, so the key picks its command by looking
# for the library: ghostel, then eat, then the built-in ansi-term. The tests
# stub `locate-library' and the three commands, so a plain batch Emacs runs
# them and no terminal starts.
{ pkgs, ... }:
pkgs.runCommand "emanix-terminal-tests" { } ''
  export HOME=$(mktemp -d)
  ${pkgs.emacs-unstable-nox}/bin/emacs -Q --batch \
    -L ${../emacs/lisp} \
    -l ert \
    -l ${../emacs/test/emanix-terminal-test.el} \
    -f ert-run-tests-batch-and-exit
  touch $out
''
