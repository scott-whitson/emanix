{
  description = "emanix — a NixOS distribution (Emacs + Linux + NixOS)";

  inputs = {
    # The base channel is STABLE. Packages that outrun it are pulled one by one
    # from nixpkgs-unstable (see nixpkgsModule) rather than pinning the whole
    # system to unstable.
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
    home-manager = {
      # Match the base channel: Home Manager's release branch for stable 26.05.
      url = "github:nix-community/home-manager/release-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    emacs-overlay = {
      url = "github:nix-community/emacs-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.nixpkgs-stable.follows = "nixpkgs";
    };
    ewm = {
      # The owner's fork, branch emanix-nested: upstream EWM plus the nested
      # Wayland-client backend, which runs EWM as a window inside another
      # compositor when one already serves the process. That is how a host
      # without a DRM device runs EWM at all. The branch also carries every
      # other change emanix needs in EWM. See docs/decisions/ewm-patches.md.
      url = "https://codeberg.org/scott-whitson/ewm/archive/emanix-nested.tar.gz";
      # Followed like the rest, and it costs nothing to evaluation: modules/
      # ewm.nix consumes this input as a PATH -- `imports = [ "${ewm}/nix/
      # service.nix" ]' -- and nix/service.nix is a plain NixOS module taking
      # { config, lib, pkgs, ... }, so it builds against the HOST's pkgs. No
      # flake output of ewm is ever dereferenced, so ewm's own nixpkgs was
      # unreachable rather than merely unused.
      #
      # Leaving it unfollowed still had a cost: it parked a SECOND nixpkgs in
      # flake.lock, seven months stale (2026-02-17, rev 0182a361) while the
      # ewm input itself was a day old. Zero occurrences of that rev in
      # every consumer's closure confirmed it built nothing -- but it was
      # a loaded gun. The first `ewm.packages.*' anyone reaches for would
      # silently evaluate against February nixpkgs with no warning.
      #
      # dotfiles has carried this follows since the split; this is the distro
      # catching up, so the two flakes agree on one nixpkgs.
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
    # The machine database — over 400 per-model modules. Carried by the
    # DISTRIBUTION rather than by each consumer: which tuning a ThinkPad needs
    # is not a personal fact, and a consumer that has to add this input itself
    # cannot use the template's `hardwareModule` field at all.
    #
    # Deliberately NOT auto-selected. nixos-hardware ships no DMI machinery and
    # its names are not a convention (lenovo-thinkpad-t14-amd-gen5 vs
    # framework-13-7040-amd vs hp-laptop-15s-fq1xxx); a prototype matcher
    # resolved 2 of 6 realistic machines. Hardware discovery is
    # nixos-generate-config. See the spec's "Why there is no hardware
    # auto-detection".
    nixos-hardware = {
      url = "github:NixOS/nixos-hardware";
      # Followed, like the other six. nixos-hardware DOES declare a nixpkgs
      # input (upstream flake.nix pins the nixos-unstable channel tarball), so
      # leaving this off did not "avoid an error" -- it added a second, staler
      # nixpkgs node to flake.lock for no one's benefit. Its own nixpkgs feeds
      # only its devShells and checks: the modules we consume are plain NixOS
      # modules, evaluated against the HOST's pkgs.
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Neomacs — Emacs with its C core in Rust and a wgpu display engine. A third
    # value for emanix.emacs.base beside pwayl and pgtk; carried by the
    # distribution because a consumer that must name a variant cannot add one.
    # See docs/decisions/neomacs.md for the EWM incompatibility and the pins.
    neomacs = {
      # The owner's fork: upstream f568443dba plus one commit, which releases
      # the mouse targets a terminal frame replaces. Return to
      # github:eval-exec/neomacs once upstream has that fix.
      # See docs/decisions/neomacs.md.
      url = "github:scott-whitson/neomacs?ref=fix/tty-presentation-retire";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };
  };

  outputs =
    { self
    , nixpkgs
    , nixpkgs-unstable
    , home-manager
    , emacs-overlay
    , ewm
    , neomacs
    , disko
    , agenix
      # Not used by the distro's own module list -- consumers reach it as
      # `emanix.inputs.nixos-hardware`. Named here so checks/template-host.nix
      # can force the template's optional hardwareModule path.
    , nixos-hardware
    , ...
    }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};

      # The pkgs every Emacs build and check runs against, defined once.
      #
      # `pkgs' above is bare nixpkgs.legacyPackages: the emacs-overlay is
      # applied inside nixpkgsModule, which is a NixOS module and therefore
      # unreachable from `packages' and `checks'. The overlay is what supplies
      # the Emacs the fleet actually runs -- `emacs-unstable-nox' (31.1) exists
      # only once it is applied, while the channel's own emacs-nox is 30.2 -- so
      # anything that launches an Emacs or reads the emacs package set must take
      # this, not plain pkgs.
      emacsPkgs = pkgs.extend emacs-overlay.overlays.default;

      emanixLib = import ./lib;
      # `emanixLib` for every module; `neomacs` because the Neomacs base is
      # built in a HOME MANAGER module (home/emacs-daemon.nix), which receives
      # this set as extraSpecialArgs and never the NixOS one. `ewm` is
      # deliberately absent: only the NixOS tier reaches it, via mkHost.
      sharedSpecialArgs = { inherit emanixLib neomacs; };

      # Applied to all NixOS systems; Home Manager inherits it via
      # useGlobalPkgs.
      nixpkgsModule = {
        nixpkgs = {
          overlays = [
            emacs-overlay.overlays.default
            # Packages pulled from nixpkgs-unstable by name: ibm-plex gained its
            # Latin .sans/.serif sub-families upstream after stable 26.05.
            (_final: _prev: {
              ibm-plex = nixpkgs-unstable.legacyPackages.${system}.ibm-plex;
            })
          ];
          config.allowUnfree = true;
        };
      };

      # Home Manager wiring: import the emanix HM modules for the given user.
      # The consuming flake adds personal home config via extraModules.
      # mkDefault throughout: these are the distribution's opinions about how to
      # wire Home Manager, not invariants, so a consumer can outrank them.
      # Until they were mkDefault the comment below was a lie — a consumer
      # taking it up got "conflicting definition values" instead of their own
      # stateVersion.
      mkHmModule = username: {
        home-manager = {
          extraSpecialArgs = sharedSpecialArgs;
          useGlobalPkgs = nixpkgs.lib.mkDefault true;
          useUserPackages = nixpkgs.lib.mkDefault true;
          # Consumers who would rather HM refuse than move a file aside can
          # set this to null. Note it is what renames a clobbered file to
          # <name>.hm-bak, which lands IN a checkout when the target is an
          # out-of-store symlink into one.
          backupFileExtension = nixpkgs.lib.mkDefault "hm-bak";
          users.${username} = {
            imports = [ ./home ];
            # The distribution tracks stable nixpkgs; consumers pin their own
            # stateVersion in personal config if they need a different one.
            home.stateVersion = nixpkgs.lib.mkDefault "26.05";
          };
        };
      };

      # Compose an emanix host: core + user + hardware + personal extras.
      mkHost = import ./lib/mkHost.nix {
        inherit nixpkgs home-manager ewm agenix nixpkgsModule sharedSpecialArgs system;
        inherit mkHmModule;
      };

    in
    {
      # NixOS modules exported for consuming flakes (dotfiles, other hosts).
      nixosModules = {
        default = import ./emanix.nix;
        emanix = import ./emanix.nix;
        # No `roles` output any more. emanix is ONE shape; a consumer composes
        # the rest. What is offered instead is the compositor as a named
        # module, so a host that wants a graphical session imports it
        # explicitly rather than inheriting it from a role it did not choose.
        ewm = import ./modules/ewm.nix;
        installer = import ./installer/iso.nix;
      };

      templates.default = {
        path = ./templates/default;
        description = "An emanix host: one host.nix, a parameterized disk layout, and the distribution";
      };

      # The host composer and the disk layout, both parameterized.
      # mkHost:  { hostName, role, username, hardware, extraModules, homeModules }
      # mkDisk:  { device, luks, filesystem, swapSize, extraSubvolumes }
      #
      # mkDisk is the distro's opinion about disk SHAPE; the consumer still
      # supplies the device and the options, so "disko configurations are
      # defined by consumers" holds — they just stop retyping the layout.
      #
      # mkDisk RETURNS A MODULE, it does not import disko. Its result defines
      # `disko.devices.*`, and nothing in mkHost's own module list declares
      # those options — so a caller must put `disko.nixosModules.disko` in
      # extraModules ALONGSIDE the mkDisk result, or evaluation fails with an
      # undefined-option error naming disko.devices rather than mkDisk.
      # templates/default/flake.nix does this; so does checks/template-host.nix.
      # Consumers supply the disko input themselves — the distro does not
      # re-export it.
      lib = { inherit mkHost; mkDisk = import ./lib/disk.nix; };

      # The distro's installer ISO — keyless, staging the distro flake only.
      # A machine installed from the distribution alone uses this image and
      # `sudo fresh-emanix-install` with no host argument; the host key is
      # minted on the target, and the image carries no key at all -- it cannot,
      # because an image is assembled from the world-readable store. A consumer
      # flake builds its own image via nixosModules.installer with
      # emanix.installer.flake set, and supplies keys at install time.
      nixosConfigurations.installer = nixpkgs.lib.nixosSystem {
        inherit system;
        specialArgs = { inherit nixpkgs disko; };
        modules = [ ./installer/iso.nix ];
      };

      packages.${system} = {
        # The installer ISO (nix build .#installerIso).
        installerIso =
          self.nixosConfigurations.installer.config.system.build.isoImage;

        # The standalone entry point (nix run .#iso): build the keyless image,
        # or build then flash it to a device. Bakes THIS flake's store path in
        # as the reference to build, so the script builds a fixed, pure
        # reference and works from anywhere — including
        # `nix run github:scott-whitson/emanix#iso` — without --impure.
        emanix-iso = pkgs.writeShellApplication {
          name = "emanix-iso";
          runtimeInputs = [ pkgs.nix pkgs.findutils pkgs.coreutils ];
          text = builtins.replaceStrings [ "@FLAKE@" ] [ "${self.outPath}" ]
            (builtins.readFile ./installer/emanix-iso);
        };

        # The distribution's own Emacs, buildable without a host.
        # emacs/packages.nix is the sole build site and mkEmacs its only entry
        # point; the other two consumers are modules/ewm.nix (base + EWM) and
        # home/emacs-daemon.nix (base). This is the BASE variant, which is what
        # tests/init-guard.sh needs — it asserts the loader against a real
        # config.el, and a stock emacs has none of the packages that file
        # requires. Until this output existed the test silently depended on the
        # machine running it already having emanix deployed.
        #
        # No second, headless variant: init-guard runs --batch, but a nox build
        # would be a second Emacs to keep in step with this one.
        #
        # The base is the pgtk build, not the EWM tier's pwayl one: this output
        # has to be buildable without a host, and pwayl is a client of an EWM
        # compositor. Same 31.1 either way — emacs/pwayl.nix owns the other
        # base, modules/ewm.nix builds it, and nox is what the checks use.
        #
        # Takes emacsPkgs, not `pkgs': every host's Emacs comes from the
        # emacs-overlay build.
        emacs =
          (import ./emacs/packages.nix {
            pkgs = emacsPkgs;
          }).mkEmacs { base = emacsPkgs.emacs-unstable-pgtk; };
      };

      # The standalone ISO entry point (nix run .#iso). It wraps the script
      # packages.emanix-iso above builds; that comment carries the reasoning.
      apps.${system}.iso = {
        type = "app";
        program = "${self.packages.${system}.emanix-iso}/bin/emanix-iso";
      };

      # Disko configurations are defined by consumers (per-host disk layouts
      # are personal). The installer carries the disko INPUT so consuming
      # flakes can build their own.

      # Evaluation checks — the distro validating ITSELF.
      #
      # nix flake check otherwise touches almost nothing here: it does not
      # reach lib.mkHost or any of the Home Manager modules under home/, so a
      # broken option or a renamed upstream setting stays green until a
      # CONSUMER's rebuild trips over it. Each check below composes a throwaway
      # host through the real mkHost and forces its toplevel, which drags in
      # the NixOS tier, every HM module and NixOS's own assertions.
      #
      # EVALUATED, NEVER BUILT. unsafeDiscardStringContext drops the
      # derivation dependency, so the drvPath is computed (that is the whole
      # point) but no closure is realized. Deliberate: a host that imports
      # EWM has a closure that source-compiles and can take down a small host
      # — a check that cannot be run safely on the machine you have is not a
      # check. The role-* checks import no EWM module; template-host is the
      # one that evaluates modules/ewm.nix.
      #
      # The username is intentionally NOT the author's. Any module that
      # hardcodes a real one fails here rather than in a stranger's rebuild.
      checks.${system} =
        let
          evalRole = role:
            pkgs.runCommand "emanix-eval-${role}" { } ''
              echo ${
                builtins.unsafeDiscardStringContext
                  (mkHost {
                    hostName = "checkhost";
                    inherit role;
                    username = "checkuser";
                    hardware = ./checks/stub-hardware.nix;
                    # A do-nothing consumer module, so the homeModules seam is
                    # evaluated rather than merely accepted.
                    homeModules = [{ }];
                  }).config.system.build.toplevel.drvPath
              } > $out
            '';

          # tests/contrast-check.py is a pure function of palette data (no
          # Emacs, no temp trees, no subprocess timeouts like init-guard.sh),
          # so it costs nothing to run on every `nix flake check`. The script
          # reads palettes as JSON on stdin, so the palettes are serialized at
          # build time and piped in.
          palettesJson = pkgs.writeText "emanix-palettes.json"
            (builtins.toJSON (emanixLib.theme { inherit pkgs; }).palettes);
        in
        {
          role-workstation = evalRole "workstation";
          role-server = evalRole "server";

          # The disk layout, diffed against its committed fixtures and
          # structurally asserted, on every flake check rather than whenever
          # someone remembers to run tests/disk-layout.sh. See
          # checks/disk-layout.nix.
          disk-layout = import ./checks/disk-layout.nix { inherit pkgs; };

          # The tab-bar status bar's consumer extension point. Nothing in the
          # distribution registers a segment, so this is the only thing that
          # holds the seam. See checks/modeline-segments.nix.
          modeline-segments = import ./checks/modeline-segments.nix { pkgs = emacsPkgs; };

          # The PrintScreen screenshot command's unit tests, and the capture
          # tools an EWM host must carry. See checks/ewm-screenshot.nix.
          ewm-screenshot = import ./checks/ewm-screenshot.nix { pkgs = emacsPkgs; inherit mkHost; };

          # The theme switch's unit tests. See checks/theme-switch.nix.
          theme-switch = import ./checks/theme-switch.nix { pkgs = emacsPkgs; };

          # The prose renderer's unit tests, including the drawn ORG table and
          # document magnification (markdown rendering is markdown-modern's, and
          # this check does not claim it). See checks/prose.nix. It reads emacs
          # package internals, so it needs the overlay-extended pkgs rather than
          # bare nixpkgs.
          prose = import ./checks/prose.nix { pkgs = emacsPkgs; };

          palette-contrast = pkgs.runCommand "emanix-palette-contrast" { } ''
            ${pkgs.python3}/bin/python3 ${./tests/contrast-check.py} < ${palettesJson} > $out
          '';

          # The 26-slot contract every palette owes the generators, plus the
          # mapping invariants lib/au.nix is the only source of. Same shape as
          # palette-contrast above, and for the same reason: it is a pure
          # function of palette data, so it costs nothing on every flake check.
          # Separate from palette-contrast rather than folded into it because
          # that script deliberately skips Catppuccin and this one does not —
          # the structural half of it applies to every palette emanix ships.
          #
          # It gates what the MAPPING owns (slot distinctness, ordered ramps,
          # cursor legibility) and reports au's APCA band without re-deriving
          # au's panel calibration. See the header of tests/theme-colour.py.
          palette-colour = pkgs.runCommand "emanix-palette-colour" { } ''
            ${pkgs.python3}/bin/python3 ${./tests/theme-colour.py} < ${palettesJson} > $out
          '';

          # lib/au-palettes.json is read at evaluation rather than generated
          # there, because generating it at evaluation is import-from-
          # derivation and `nix flake check --no-build` cannot build. Nothing
          # else would notice it going stale against the pinned au-themes
          # revision, so this regenerates it and fails on any difference.
          # See lib/au.nix for why the file is committed and how to refresh it.
          palette-freshness = pkgs.runCommand "emanix-palette-freshness" { } ''
            if ! diff -u ${(import ./lib/au.nix { inherit pkgs; }).regenerate} ${./lib/au-palettes.json}; then
              echo "lib/au-palettes.json is stale against the pinned au-themes." >&2
              echo "Refresh it from the repository root:" >&2
              echo "  cp \"$(nix-build --no-out-link -E '(import ./lib/au.nix { pkgs = import <nixpkgs> {}; }).regenerate')\" lib/au-palettes.json" >&2
              exit 1
            fi
            touch $out
          '';

          # The template a stranger's machine is built from, evaluated on every
          # flake check. See checks/template-host.nix.
          template-host = import ./checks/template-host.nix {
            inherit pkgs mkHost disko nixos-hardware;
          };

          # emanix.hardware.gpu's effect on the initrd, checked per value.
          # See checks/hardware-gpu.nix.
          hardware-gpu = import ./checks/hardware-gpu.nix { inherit pkgs mkHost; };

          # emanix.ewm.sessionUnit swaps the tty1 login hook for a user unit.
          # See checks/ewm-session-unit.nix.
          ewm-session-unit = import ./checks/ewm-session-unit.nix { inherit pkgs mkHost; };

          # The loader for packaged autoloads, which package.el would otherwise
          # load. See checks/autoloads.nix.
          autoloads = import ./checks/autoloads.nix { pkgs = emacsPkgs; };

          # Which terminal C-c t opens on a build with and without ghostel.
          # See checks/terminal.nix.
          terminal = import ./checks/terminal.nix { pkgs = emacsPkgs; };

          # The welcome buffer's dismissal marker, config-repo detection and EWM-key
          # gating, and the rule that emanix-ewm.el configures no output.
          # See checks/welcome.nix.
          welcome = import ./checks/welcome.nix { pkgs = emacsPkgs; };

          # The welcome buffer's claims, checked against the bindings that
          # back them. See checks/welcome-keys.nix.
          welcome-keys = import ./checks/welcome-keys.nix { inherit pkgs; };

          # The 2026-08-30 rename, enforced rather than remembered. The README
          # says of the naming it replaced that it "was a boundary nothing
          # enforced"; nine comments in live files proved the replacement had
          # the same hole. See checks/retired-names.nix.
          retired-names = import ./checks/retired-names.nix { inherit pkgs; };

          # The documentation's two pointers, checked rather than trusted:
          # every check named in WALKTHROUGH.md's table, and every decision
          # record linked from docs/decisions/README.md.
          check-index = import ./checks/check-index.nix { inherit pkgs; };
          decisions-index = import ./checks/decisions-index.nix { inherit pkgs; };

          # No comment block runs past 30 consecutive lines. The budgets are in
          # docs/decisions/README.md; this enforces the one ceiling that is
          # unambiguously over. See checks/comment-budget.nix.
          comment-budget = import ./checks/comment-budget.nix { inherit pkgs; };

          # Nothing but the flake is staged into the installer image, so no key
          # material can reach the world-readable store through it. Evaluated,
          # not built: see checks/iso-no-keys.nix.
          iso-no-keys = import ./checks/iso-no-keys.nix { inherit pkgs; };

          # No host-platform knowledge and no consumer host name outside the
          # history directories, and none of ordo's Emacs dependencies in the
          # shared package list.
          # See checks/platform-neutral.nix.
          platform-neutral = import ./checks/platform-neutral.nix { inherit pkgs emacsPkgs; };
        };

      # Builder dev shell.
      devShells.${system}.default = pkgs.mkShell {
        buildInputs = with pkgs; [
          nixd
          nixpkgs-fmt
          deadnix
          statix
        ];
      };

      formatter.${system} = pkgs.nixpkgs-fmt;
    };
}
