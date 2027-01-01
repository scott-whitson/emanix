# EWM starts from the tty1 login and loses the DRM-master race against late GPU
# bring-up, so the driver must be force-loaded in the initrd. Verified on AMD.
# The intel value applies the same reasoning to i915 and is not verified.
{ config, lib, ... }:

let
  cfg = config.emanix.hardware;
  moduleFor = { amd = "amdgpu"; intel = "i915"; };
in
{
  options.emanix.hardware.gpu = lib.mkOption {
    type = lib.types.nullOr (lib.types.enum [ "amd" "intel" ]);
    default = null;
    example = "amd";
    description = ''
      Graphics driver to force-load in the initrd. Use null for a headless or
      virtual host.
    '';
  };

  config = lib.mkIf (cfg.gpu != null) {
    boot.initrd.kernelModules = [ moduleFor.${cfg.gpu} ];

    # boot.initrd.allowMissingModules defaults to true, so a driver without
    # its firmware builds, then boots to a black screen.
    assertions = [{
      assertion = config.hardware.enableRedistributableFirmware;
      message = ''
        emanix.hardware.gpu = "${cfg.gpu}" forces ${moduleFor.${cfg.gpu}} into
        the initrd, and that driver needs its firmware. Set
        hardware.enableRedistributableFirmware = true, or set
        emanix.hardware.gpu = null.
      '';
    }];
  };
}
