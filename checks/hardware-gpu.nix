# emanix.hardware.gpu forces a driver into boot.initrd.kernelModules. A wrong
# value is a black screen on a machine with no other console. A gpu value with
# the firmware declined must fail evaluation.
{ lib, checkHost, assertAll }:
let
  hostWith = extra: checkHost { extraModules = [ extra ]; };

  initrd = gpu: (hostWith { emanix.hardware.gpu = gpu; }).config.boot.initrd.kernelModules;

  # tryEval catches the throw of a failed NixOS assertion.
  evaluates = extra:
    (builtins.tryEval (builtins.unsafeDiscardStringContext
      (hostWith extra).config.system.build.toplevel.drvPath)).success;
in
assertAll "hardware-gpu" [
  { name = "amd-loads-amdgpu"; ok = lib.elem "amdgpu" (initrd "amd"); }
  { name = "amd-omits-i915"; ok = !(lib.elem "i915" (initrd "amd")); }
  { name = "intel-loads-i915"; ok = lib.elem "i915" (initrd "intel"); }
  { name = "intel-omits-amdgpu"; ok = !(lib.elem "amdgpu" (initrd "intel")); }
  { name = "null-loads-neither"; ok = !(lib.elem "amdgpu" (initrd null)) && !(lib.elem "i915" (initrd null)); }
  # The control for the rejection below.
  { name = "amd-with-firmware-evaluates"; ok = evaluates { emanix.hardware.gpu = "amd"; }; }
  {
    name = "amd-without-firmware-is-rejected";
    ok = !(evaluates {
      emanix.hardware.gpu = "amd";
      hardware.enableRedistributableFirmware = false;
    });
  }
  {
    name = "no-gpu-without-firmware-evaluates";
    ok = evaluates { hardware.enableRedistributableFirmware = false; };
  }
]
