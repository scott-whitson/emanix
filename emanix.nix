# The common core of every emanix host. mkHost delivers the Home Manager
# modules in home/ to the user.
{ lib, ... }:
{
  # No default: a default would create a real account in wheel on a host that
  # imports this module outside mkHost.
  options.emanix.username = lib.mkOption {
    type = lib.types.str;
    description = "Primary user account. Set by lib/mkHost.nix from the `username` argument.";
  };

  # No text-to-speech. A host that wants it writes a plain definition. See
  # docs/decisions/speechd.md.
  config.services.speechd.enable = lib.mkOverride 500 false;

  imports = [
    ./modules/base.nix
    ./modules/firstboot.nix
    ./modules/init.nix
    ./modules/gpu.nix
  ];
}
