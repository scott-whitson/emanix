{
  description = "emanix — a NixOS distribution (Emacs + Linux + NixOS)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Supplies the Emacs 31 builds and current MELPA packages.
    emacs-overlay = {
      url = "github:nix-community/emacs-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.nixpkgs-stable.follows = "nixpkgs";
    };
    # The owner's fork: upstream EWM plus the nested Wayland-client backend.
    # See docs/decisions/ewm-patches.md.
    ewm = {
      url = "https://codeberg.org/scott-whitson/ewm/archive/emanix-nested.tar.gz";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    agenix = {
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Never selected automatically: the module names follow no convention. A
    # consumer names one module, as `emanix.inputs.nixos-hardware`.
    nixos-hardware = {
      url = "github:NixOS/nixos-hardware";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # A third value for emanix.emacs.base. See docs/decisions/neomacs.md.
    neomacs = {
      url = "github:eval-exec/neomacs";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };
  };

  outputs =
    { self
    , nixpkgs
    , home-manager
    , emacs-overlay
    , ewm
    , neomacs
    , disko
    , agenix
    , nixos-hardware
    , ...
    }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      inherit (nixpkgs) lib;

      # `packages` and `checks` cannot reach the overlay that nixpkgsModule
      # applies, so every Emacs build here takes this set.
      emacsPkgs = pkgs.extend emacs-overlay.overlays.default;

      emanixLib.theme = import ./lib/themes.nix;
      # Home Manager modules get this set and not the NixOS one, and
      # home/emacs-daemon.nix builds the Neomacs base.
      sharedSpecialArgs = { inherit emanixLib neomacs; };

      # Home Manager inherits this through useGlobalPkgs.
      nixpkgsModule.nixpkgs = {
        overlays = [ emacs-overlay.overlays.default ];
        config.allowUnfree = true;
      };

      # mkDefault throughout, so a consumer can set its own value.
      mkHmModule = username: {
        home-manager = {
          extraSpecialArgs = sharedSpecialArgs;
          useGlobalPkgs = lib.mkDefault true;
          useUserPackages = lib.mkDefault true;
          # Moves a clobbered file to <name>.hm-bak. Set null to refuse instead.
          backupFileExtension = lib.mkDefault "hm-bak";
          users.${username} = {
            imports = [ ./home ];
            home.stateVersion = lib.mkDefault "26.05";
          };
        };
      };

      mkHost = import ./lib/mkHost.nix {
        inherit nixpkgs home-manager ewm agenix nixpkgsModule sharedSpecialArgs system;
        inherit mkHmModule;
      };
    in
    {
      nixosModules = {
        default = import ./emanix.nix;
        ewm = import ./modules/ewm.nix;
        installer = import ./installer/iso.nix;
      };

      templates.default = {
        path = ./templates/default;
        description = "An emanix host: one host.nix, a parameterized disk layout, and the distribution";
      };

      # mkDisk returns a module that sets `disko.devices`. It does not import
      # disko: the caller puts `disko.nixosModules.disko` beside it.
      lib = { inherit mkHost; mkDisk = import ./lib/disk.nix; };

      # The keyless installer image. A consumer builds its own image from
      # nixosModules.installer with emanix.installer.flake set.
      nixosConfigurations.installer = lib.nixosSystem {
        inherit system;
        specialArgs = { inherit nixpkgs disko; };
        modules = [ ./installer/iso.nix ];
      };

      packages.${system} = {
        installerIso = self.nixosConfigurations.installer.config.system.build.isoImage;

        # `nix run .#iso` builds the image, and flashes it when given a device.
        # The store path of this flake is baked in, so no --impure is needed.
        iso = pkgs.writeShellApplication {
          name = "emanix-iso";
          runtimeInputs = [ pkgs.nix pkgs.findutils pkgs.coreutils pkgs.util-linux pkgs.gnugrep ];
          text = builtins.replaceStrings [ "@FLAKE@" ] [ "${self.outPath}" ]
            (builtins.readFile ./installer/emanix-iso);
        };

        install-test = import ./tests/install.nix { inherit pkgs self mkHost disko; };

        # The distribution's Emacs without a host, for tests/init-guard.sh. The
        # pgtk base, because pwayl needs an EWM compositor.
        emacs = (import ./emacs/packages.nix { pkgs = emacsPkgs; }).mkEmacs {
          base = emacsPkgs.emacs31-pgtk;
        };
      };

      # The host checks compute a derivation path and build no closure: an EWM
      # host compiles from source, and a check must be safe to run on the
      # machine in use.
      checks.${system} =
        let
          inherit (import ./checks/lib.nix { inherit pkgs emacsPkgs mkHost; }) checkHost assertAll ert;
          hostArgs = { inherit lib checkHost assertAll; };
        in
        {
          host = pkgs.runCommand "emanix-host" { } ''
            echo ${builtins.unsafeDiscardStringContext
              (checkHost { homeModules = [{ }]; }).config.system.build.toplevel.drvPath} > $out
          '';
          template-host = import ./checks/template-host.nix (hostArgs // { inherit disko nixos-hardware; });
          hardware-gpu = import ./checks/hardware-gpu.nix hostArgs;
          ewm-session-unit = import ./checks/ewm-session-unit.nix hostArgs;
          ewm-capture-tools = import ./checks/ewm-capture-tools.nix hostArgs;

          disk-layout = import ./checks/disk-layout.nix { inherit pkgs; };
          iso-no-keys = import ./checks/iso-no-keys.nix { inherit pkgs; };
          platform-neutral = import ./checks/platform-neutral.nix { inherit pkgs emacsPkgs; };
          welcome-keys = import ./checks/welcome-keys.nix { inherit lib assertAll; };

          # Every palette's slots, ramps and contrast.
          palette-colour = pkgs.runCommand "emanix-palette-colour" { } ''
            ${pkgs.python3}/bin/python3 ${./tests/theme-colour.py} < ${
              pkgs.writeText "emanix-palettes.json" (builtins.toJSON (emanixLib.theme { inherit pkgs; }).palettes)
            } > $out
          '';

          autoloads = ert "autoloads" { };
          ewm-screenshot = ert "ewm" { };
          # Nothing in the distribution registers a segment, so only this test
          # holds the consumer's extension point.
          modeline-segments = ert "modeline" { };
          theme-switch = ert "theme" { };
          prose = ert "prose" {
            emacs = (emacsPkgs.emacsPackagesFor emacsPkgs.emacs31-nox).emacsWithPackages
              (epkgs: [ epkgs.visual-fill-column epkgs.org-modern epkgs.org-appear ]);
          };
          # ghostel is absent from an Emacs without native modules, so the key
          # must run the command that picks a terminal.
          terminal = ert "terminal" {
            pre = ''
              grep -q 'C-c t.*emanix/terminal' ${./emacs/config.el} \
                || { echo "config.el does not bind C-c t to emanix/terminal" >&2; exit 1; }
            '';
          };
          # A monitor layout names one host's panels, so it is the consumer's.
          welcome = ert "welcome" {
            pre = ''
              if grep -nE 'ewm-output-config|ewm-configure-output' ${./emacs/lisp/emanix-ewm.el}; then
                echo "emanix-ewm.el configures an output" >&2
                exit 1
              fi
            '';
          };
        };

      devShells.${system}.default = pkgs.mkShell {
        buildInputs = with pkgs; [ nixd nixpkgs-fmt deadnix statix python3 ];
      };

      formatter.${system} = pkgs.nixpkgs-fmt;
    };
}
