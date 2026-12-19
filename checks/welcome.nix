# The welcome buffer's unit tests: where the dismissal marker lives, how the
# config repo is detected, and which keys it shows with and without EWM.
# emanix-welcome.el requires nothing, so a plain batch Emacs runs it; the test
# for the terminal row loads emanix-terminal.el from the same directory. The
# claims the buffer makes about key bindings are a different guard: see
# checks/welcome-keys.nix.
#
# It also holds the other half of the same rule, that the distribution states
# no fact about one machine: emanix-ewm.el must configure no output. A monitor
# layout names one host's panels, so it belongs to the consumer.
{ pkgs, ... }:
pkgs.runCommand "emanix-welcome-tests" { } ''
  if grep -nE 'ewm-output-config|ewm-configure-output' ${../emacs/lisp/emanix-ewm.el}; then
    echo "emanix-ewm.el configures an output; a monitor layout belongs to the consumer" >&2
    exit 1
  fi
  export HOME=$(mktemp -d)
  ${pkgs.emacs-unstable-nox}/bin/emacs -Q --batch \
    -L ${../emacs/lisp} \
    -l ert \
    -l ${../emacs/test/emanix-welcome-test.el} \
    -f ert-run-tests-batch-and-exit
  touch $out
''
