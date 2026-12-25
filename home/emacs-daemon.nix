{ config, lib, pkgs, neomacs, ... }:

let
  # This host's Emacs is not the system-owned EWM build (ewm.nix); instead we
  # install the non-EWM pgtk Emacs user-side and run it as a systemd user
  # daemon (services.emacs below). Same package set as the emanix system
  # build, minus the EWM package — non-EWM machines run no EWM compositor.
  emacsPkgs = import ../emacs/packages.nix { inherit pkgs; };
  # extraPackages is a function of the package set (see the option in emacs.nix):
  # pass it straight through so a consumer's packages reach this build too.
  #
  # The base is the pgtk 31.1 build, not the EWM tier's pwayl one: pwayl is a
  # client of an EWM compositor, and this module exists for the hosts that have
  # none. Same Emacs version either way, so one package list and one set of
  # checks still describe every host — emacs/pwayl.nix owns the other base.
  #
  # emanix.emacs.neomacs.enable swaps this one value for a third base. Nothing
  # else here is Neomacs-shaped: Neomacs installs its own `emacs' and
  # `emacsclient' symlinks (nix/package.nix), so programs.emacs and
  # services.emacs below are unchanged.
  base =
    if config.emanix.emacs.neomacs.enable
    then import ../emacs/neomacs.nix { inherit pkgs neomacs; }
    else pkgs.emacs-unstable-pgtk;

  standaloneEmacs = emacsPkgs.mkEmacs {
    inherit base;
    extraPackages = config.emanix.emacs.extraPackages;
    # Neomacs ships no emacs-module.h; see emacs/packages.nix.
    nativeModules = !config.emanix.emacs.neomacs.enable;
  };
in
{
  # Declared HERE rather than in ewm.nix, which is where the name points. This
  # module is the option's only reader: ewm.nix is a NixOS module and cannot
  # declare a Home Manager option, and it does not consult this one anyway —
  # whether the system-owned EWM Emacs gets built is decided by whether the host
  # imports ewm.nix. The two tiers are nonetheless TIED, and nothing here needs
  # hand-maintaining: ewm.nix sets this option itself, as a hard definition
  # rather than mkDefault (447c467, "the import IS the switch"). Importing
  # ewm.nix therefore builds the system Emacs and disables the user daemon
  # below in one act. That is what stops a host from building two full
  # emacs-pgtk derivations and starting a second daemon beside the session's
  # own — which is exactly what happened while the flag lived by hand in
  # the consumer's host config, next to the import it had to agree with.
  options.emanix.ewm.enable = lib.mkOption {
    type = lib.types.bool;
    default = false;
    description = ''
      This machine's Emacs is the system-owned EWM build (ewm.nix). When false,
      the home layer installs the non-EWM pgtk Emacs and runs the daemon as a
      systemd user service (this module).
    '';
  };

  # emanix.ewm.sessionUnit: start the EWM session from a user unit instead of
  # the tty1 login hook. Declared on this tier because the unit is a Home
  # Manager one, and ewm.nix reads the switch to drop its hook. See
  # docs/decisions/ewm-session-unit.md.
  options.emanix.ewm.sessionUnit = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Start the EWM session from the user unit `ewm-session.service` and not
        from the tty1 login. For a host whose EWM nests in another compositor:
        a user unit runs outside the login session and cannot take a DRM
        device. Host tuning (weights, driver variables) goes on
        `systemd.user.services.ewm-session` directly.
      '';
    };
    environment = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
      example = { WAYLAND_DISPLAY = "/run/host/wayland-0"; };
      description = ''
        Environment of the session unit. `WAYLAND_DISPLAY` names the socket of
        the compositor EWM nests in.
      '';
    };
  };

  # emanix.emacs.neomacs.enable — a third Emacs base for the hosts this module
  # serves, and only those. See docs/decisions/neomacs.md.
  options.emanix.emacs.neomacs.enable = lib.mkOption {
    type = lib.types.bool;
    default = false;
    description = ''
      Build this host's Emacs on Neomacs (a Rust core with a wgpu display
      engine) instead of the pgtk 31.1 build. Available on an EWM host too:
      Neomacs reaches EWM's compositor over Wayland rather than through a
      pwayl backend.
    '';
  };

  config = lib.mkMerge [

    (lib.mkIf (!config.emanix.ewm.enable) {
      # The base a consumer's own Emacs packages are compiled against
      # (emanix.emacs.base, declared in emacs.nix). Set here rather than left to
      # the consumer so the variant stays the distribution's choice, and on this
      # side of the switch it is the pgtk build: pwayl is a client of an EWM
      # compositor, and these are the hosts that have none. Same Emacs version as
      # the EWM tier, which is what lets one package list and one set of checks
      # still describe every host — emacs/pwayl.nix owns the other base.
      #
      # `base' above carries the Neomacs substitution, so this and the build it
      # names can never disagree.
      emanix.emacs.base = base;

      # On EWM machines the Emacs build is system-owned (ewm.nix). Non-EWM
      # machines install it user-side and run the daemon as a systemd user
      # service.
      programs.emacs = {
        enable = true;
        package = standaloneEmacs;
      };

      services.emacs = {
        enable = true;
        client.enable = true;
        startWithUserSession = true;
      };

      # home-manager's services.emacs is `Type=notify`, which GNU's daemon
      # satisfies by signalling readiness. Neomacs does not, so systemd waits
      # out its 90s start timeout and then restarts a daemon that was already
      # serving -- observed 2026-12-13 as a restart loop with three daemons
      # running. `--fg-daemon` stays in the foreground, so `simple`
      # describes it honestly and starts immediately.
      systemd.user.services = lib.optionalAttrs config.emanix.emacs.neomacs.enable {
        emacs.Service.Type = lib.mkForce "simple";
      };
    })

    (lib.mkIf (config.emanix.ewm.enable && config.emanix.ewm.sessionUnit.enable) {
      systemd.user.services.ewm-session = {
        Unit = {
          Description = "EWM session";
          # A system switch must not end the desktop and every unsaved buffer.
          # A changed unit takes effect at the next session.
          X-RestartIfChanged = false;
          # A session that keeps dying ends as a failed unit and not as a
          # relaunch loop. Restarts on request count too: the sixth inside a
          # minute fails the unit, and ec clears that.
          StartLimitIntervalSec = 60;
          StartLimitBurst = 5;
        };
        Service = {
          # Quoted, because systemd splits an unquoted assignment at a space,
          # and % doubled, because systemd expands % specifiers.
          Environment = lib.mapAttrsToList
            (name: value: "\"${name}=${lib.replaceStrings [ "%" ] [ "%%" ] (lib.escape [ "\\" "\"" ] value)}\"")
            config.emanix.ewm.sessionUnit.environment;
          # Through a login shell: the session script expects the environment
          # a login gives (modules/ewm.nix).
          ExecStart = "${pkgs.zsh}/bin/zsh -lc /run/current-system/sw/bin/ewm-session";
          # EWM's own convention: Emacs exits 15 to ask for a restart, which is
          # also its status on SIGTERM. A clean exit (0) stays down.
          SuccessExitStatus = 15;
          Restart = "on-failure";
          RestartForceExitStatus = 15;
          RestartSec = lib.mkDefault 1;
          TimeoutStopSec = lib.mkDefault 15;
          # With the default (stop), an OOM kill of any child ends the session.
          OOMPolicy = "continue";
        };
        Install.WantedBy = [ "default.target" ];
      };
    })
  ];
}
