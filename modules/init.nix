{ pkgs, ... }:
{
  config.environment.systemPackages = [
    (pkgs.writeShellApplication {
      name = "emanix-init";
      runtimeInputs = with pkgs; [ git nix ];
      text = builtins.readFile ../installer/emanix-init.sh;
    })
  ];
}
