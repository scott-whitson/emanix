{ lib, pkgs, config, ... }:
let
  cfg = config.emanix.firstboot;
in
{
  options.emanix.firstboot = {
    text = lib.mkOption {
      type = lib.types.lines;
      default = ''
        printf '\n==> emanix first-boot\n'
        printf 'No first-boot steps are configured.\n'
        printf 'Set emanix.firstboot.text in your consuming flake.\n'
      '';
      description = "Body of the `emanix-firstboot` command, which the installer tells the user to run after the first login.";
    };

    runtimeInputs = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [ ];
      example = lib.literalExpression "[ pkgs.tailscale pkgs.git ]";
      description = "Packages on PATH for the script.";
    };
  };

  # writeShellApplication runs shellcheck, so a broken script fails the build.
  config.environment.systemPackages = [
    (pkgs.writeShellApplication {
      name = "emanix-firstboot";
      inherit (cfg) runtimeInputs text;
    })
  ];
}
