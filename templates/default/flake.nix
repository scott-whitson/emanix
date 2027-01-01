{
  description = "An emanix host";

  # nixpkgs and disko are the revisions emanix was checked against.
  inputs = {
    emanix.url = "github:scott-whitson/emanix";
    nixpkgs.follows = "emanix/nixpkgs";
    disko.follows = "emanix/disko";
  };

  outputs = { nixpkgs, emanix, disko, ... }:
    let
      host = import ./host.nix;
    in
    {
      nixosConfigurations.${host.hostName} = emanix.lib.mkHost {
        inherit (host) hostName;
        role = "workstation";
        username = "youruser";
        hardware = ./hardware-configuration.nix;
        extraModules = [
          disko.nixosModules.disko
          (emanix.lib.mkDisk {
            inherit (host) device luks filesystem swapSize;
          })
          { emanix.hardware.gpu = host.gpu; }
          ./configuration.nix
          emanix.nixosModules.ewm
        ]
        # Optional per-model tuning, only when host.nix names a module. The
        # input comes from emanix so this file needs no input of its own.
        ++ nixpkgs.lib.optional (host.hardwareModule != null)
          emanix.inputs.nixos-hardware.nixosModules.${host.hardwareModule};
      };
    };
}
