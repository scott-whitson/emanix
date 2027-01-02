# Compose an emanix nixosSystem. The flake applies the first argument set; each
# host calls the result. `extraModules` are NixOS modules for the host and
# `homeModules` are Home Manager modules for `username`.
{ inputs, system }:
{ hostName, role, username, hardware ? null, extraModules ? [ ], homeModules ? [ ] }:
let
  inherit (inputs) nixpkgs home-manager emacs-overlay ewm neomacs agenix;
  inherit (nixpkgs) lib;
in
lib.nixosSystem {
  inherit system;
  # home/emacs-daemon.nix builds the Neomacs base, so the Home Manager modules
  # get the input too.
  specialArgs = { inherit ewm neomacs; };
  modules = [
    ../emanix.nix
    {
      networking.hostName = lib.mkDefault hostName;
      emanix.username = username;

      # Home Manager inherits this through useGlobalPkgs.
      nixpkgs = {
        overlays = [ emacs-overlay.overlays.default ];
        config.allowUnfree = true;
      };

      # mkDefault throughout, so a consumer can set its own value.
      home-manager = {
        # emanixSrc: the flake's own store path, which carries string context.
        # "${../.}" would copy the source a second time, to a path a read-only
        # evaluation such as `nix flake check --no-build` cannot realise.
        extraSpecialArgs = { inherit neomacs; emanixSrc = inputs.self.outPath; };
        useGlobalPkgs = lib.mkDefault true;
        useUserPackages = lib.mkDefault true;
        # Moves a clobbered file to <name>.hm-bak. Set null to refuse instead.
        backupFileExtension = lib.mkDefault "hm-bak";
        users.${username} = {
          imports = [ ../home ] ++ homeModules;
          home.stateVersion = lib.mkDefault "26.05";
          # `role` selects nothing in the distribution. It is a label that the
          # consumer's modules branch on.
          emanix.role = role;
        };
      };
    }
    agenix.nixosModules.default
    home-manager.nixosModules.home-manager
  ]
  ++ lib.optional (hardware != null) hardware
  ++ extraModules;
}
