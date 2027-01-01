# Compose an emanix nixosSystem. The flake applies the first argument set; each
# host calls the result. `extraModules` are NixOS modules for the host and
# `homeModules` are Home Manager modules for `username`.
{ nixpkgs, home-manager, ewm, agenix, nixpkgsModule, mkHmModule, sharedSpecialArgs, system }:
{ hostName, role, username, hardware ? null, extraModules ? [ ], homeModules ? [ ] }:
nixpkgs.lib.nixosSystem {
  inherit system;
  specialArgs = sharedSpecialArgs // { inherit ewm; };
  modules = [
    ../emanix.nix
    {
      networking.hostName = nixpkgs.lib.mkDefault hostName;
      emanix.username = username;
      # `role` selects nothing in the distribution. It is a label that the
      # consumer's modules branch on.
      home-manager.users.${username} = {
        emanix.role = role;
        imports = homeModules;
      };
    }
    nixpkgsModule
    agenix.nixosModules.default
    home-manager.nixosModules.home-manager
    (mkHmModule username)
  ]
  ++ nixpkgs.lib.optional (hardware != null) hardware
  ++ extraModules;
}
