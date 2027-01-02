# The module list of templates/default/flake.nix, evaluated against this tree.
# The template's own flake.nix cannot be imported here: it names a
# hardware-configuration.nix that the installer generates. Keep the two lists
# in step.
{ lib, checkHost, assertAll, disko, nixos-hardware }:
let
  template = import ../templates/default/host.nix;
  # hardwareModule is the argument: the template names no module, and the last
  # assertion needs a host that names one.
  host = hardwareModule: checkHost {
    inherit (template) hostName;
    username = "templateuser";
    # stub-hardware.nix sets a root filesystem, which collides with disko's.
    hardware = { boot.loader.grub.enable = false; };
    extraModules = [
      disko.nixosModules.disko
      (import ../lib/disk.nix {
        inherit (template) device luks filesystem swapSize;
      })
      { emanix.hardware.gpu = template.gpu; }
      ../templates/default/configuration.nix
      ../modules/ewm.nix
    ]
    ++ lib.optional (hardwareModule != null) nixos-hardware.nixosModules.${hardwareModule};
  };

  drv = h: builtins.unsafeDiscardStringContext h.config.system.build.toplevel.drvPath;
  inherit ((host null).config.home-manager.users.templateuser.emanix) src;
in
# A host built from the distribution alone has no consumer checkout.
assertAll "template-host" [
  { name = "src.binDir is null"; ok = src.binDir == null; }
  { name = "src.dotfilesPath is null"; ok = src.dotfilesPath == null; }
  {
    name = "src.path is the distribution's own store path";
    ok = lib.hasPrefix "/nix/store/" src.path && builtins.pathExists (src.path + "/emacs/config.el");
  }
  # The hardwareModule branch is lazy. Only a fixture that names a module
  # forces it.
  {
    name = "a nixos-hardware module changes the system";
    ok = drv (host null) != drv (host "lenovo-thinkpad-t14-amd-gen5");
  }
]
