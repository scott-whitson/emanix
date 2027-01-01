# A host can run EWM with `emanix.gui = false`, so modules/ewm.nix must install
# the capture tools that PrintScreen calls.
{ lib, checkHost, assertAll }:
let
  packages = map lib.getName
    (checkHost {
      extraModules = [ ../modules/ewm.nix ];
      homeModules = [{ emanix.gui = false; }];
    }).config.home-manager.users.checkuser.home.packages;
in
assertAll "ewm-capture-tools" (map
  (tool: { name = "an EWM host has ${tool}"; ok = lib.elem tool packages; })
  [ "grim" "slurp" "wl-clipboard" ])
