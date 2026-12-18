# The PrintScreen command's unit tests. The orchestration -- when slurp runs,
# what grim is handed, what happens to the temp file -- is asserted with the
# three subprocesses stubbed, so a plain batch Emacs with no Wayland session,
# no grim and no clipboard is enough. See emacs/test/emanix-ewm-test.el.
#
# The command is bound wherever EWM runs, so its capture tools must arrive with
# the EWM module and not with `emanix.gui`: a server can run EWM with the gui
# set off. That is asserted at evaluation time, on a host that imports the
# module with `emanix.gui = false`, so `nix flake check --no-build` reports it.
{ pkgs, mkHost, ... }:
let
  inherit (pkgs) lib;

  ewmHostPackages = map lib.getName
    (mkHost {
      hostName = "checkhost";
      role = "server";
      username = "checkuser";
      hardware = ./stub-hardware.nix;
      extraModules = [ (import ../modules/ewm.nix) ];
      homeModules = [{ emanix.gui = false; }];
    }).config.home-manager.users.checkuser.home.packages;

  missing = lib.subtractLists ewmHostPackages [ "grim" "slurp" "wl-clipboard" ];
in
if missing != [ ] then
  throw "ewm-screenshot: an EWM host with emanix.gui = false lacks ${lib.concatStringsSep " and " missing}; modules/ewm.nix must install the capture tools itself"
else
  pkgs.runCommand "ewm-screenshot-tests" { } ''
    export HOME=$(mktemp -d)
    ${pkgs.emacs-unstable-nox}/bin/emacs -Q --batch \
      -L ${../emacs/lisp} \
      -l ert \
      -l emanix-ewm-screenshot \
      -l emanix-ewm-clipboard \
      -l ${../emacs/test/emanix-ewm-test.el} \
      -f ert-run-tests-batch-and-exit
    touch $out
  ''
