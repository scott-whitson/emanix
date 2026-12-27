# The loader for packaged autoloads: the step package.el would do and this
# Emacs does not. Without it a packaged library is requireable while its
# autoloaded commands are void, and that failure stays invisible until someone
# presses the key.
#
# Hermetic on purpose. emacs/lisp/emanix-autoloads.el takes its path list as an
# argument, so the tests build the package tree they assert on and this check
# needs no real package and no network. The path shape of the real package set
# is exercised by config.el, which calls the loader against the real load-path
# on every start.
{ pkgs, ... }:
pkgs.runCommand "emanix-autoloads-tests" { } ''
  export HOME=$(mktemp -d)
  ${pkgs.emacs-unstable-nox}/bin/emacs -Q --batch \
    -L ${../emacs/lisp} \
    -l ert \
    -l cl-lib \
    -l ${../emacs/test/emanix-autoloads-test.el} \
    -f ert-run-tests-batch-and-exit
  touch $out
''
