{ config, lib, pkgs, neomacs, ... }:

let
  # The Emacs of a host that does not import modules/ewm.nix: a user-side
  # build, run as a systemd user daemon.
  base =
    if config.emanix.emacs.neomacs.enable
    then import ../emacs/neomacs.nix { inherit pkgs neomacs; }
    else pkgs.emacs31-pgtk;

  standaloneEmacs = (import ../emacs/packages.nix { inherit pkgs; }).mkEmacs {
    inherit base;
    inherit (config.emanix.emacs) extraPackages;
    # Neomacs ships no emacs-module.h.
    nativeModules = !config.emanix.emacs.neomacs.enable;
  };
in
{
  options.emanix = {
    ewm.enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        This machine's Emacs is the system-owned EWM build. modules/ewm.nix sets
        it; do not set it by hand. When false, this module installs Emacs and
        runs it as a systemd user service.
      '';
    };

    ewm.sessionUnit = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = ''
          Start the EWM session from the user unit `ewm-session.service` and not
          from the tty1 login. For a host whose EWM nests in another compositor:
          a user unit cannot take a DRM device.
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

    emacs.neomacs.enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Build this host's Emacs on Neomacs (a Rust core with a wgpu display
        engine). On an EWM host it replaces the pwayl build, and on the rest
        the pgtk build.
      '';
    };
  };

  config = lib.mkMerge [
    (lib.mkIf (!config.emanix.ewm.enable) {
      emanix.emacs.base = base;

      programs.emacs = {
        enable = true;
        package = standaloneEmacs;
      };

      services.emacs = {
        enable = true;
        client.enable = true;
        startWithUserSession = true;
      };

      # services.emacs is Type=notify and Neomacs never signals readiness, so
      # systemd would time out and restart a daemon that is serving.
      systemd.user.services = lib.optionalAttrs config.emanix.emacs.neomacs.enable {
        emacs.Service.Type = lib.mkForce "simple";
      };
    })

    (lib.mkIf (config.emanix.ewm.enable && config.emanix.ewm.sessionUnit.enable) {
      systemd.user.services.ewm-session = {
        Unit = {
          Description = "EWM session";
          # A system switch must not end the desktop.
          X-RestartIfChanged = false;
          # A session that keeps dying ends as a failed unit; ec clears it.
          StartLimitIntervalSec = 60;
          StartLimitBurst = 5;
        };
        Service = {
          # Quoted, because systemd splits at a space. % is doubled, because
          # systemd expands % specifiers.
          Environment = lib.mapAttrsToList
            (name: value: "\"${name}=${lib.replaceStrings [ "%" ] [ "%%" ] (lib.escape [ "\\" "\"" ] value)}\"")
            config.emanix.ewm.sessionUnit.environment;
          ExecStart = "${pkgs.zsh}/bin/zsh -lc /run/current-system/sw/bin/ewm-session";
          # Emacs exits 15 to ask for a restart. A clean exit stays down.
          SuccessExitStatus = 15;
          Restart = "on-failure";
          RestartForceExitStatus = 15;
          RestartSec = lib.mkDefault 1;
          TimeoutStopSec = lib.mkDefault 15;
          # The default (stop) ends the session when any child is OOM-killed.
          OOMPolicy = "continue";
        };
        Install.WantedBy = [ "default.target" ];
      };
    })
  ];
}
