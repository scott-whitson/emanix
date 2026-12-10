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
  # emacs-pgtk derivations and starting the very daemon ewm.nix pkills to
  # avoid — which is exactly what happened while the flag lived by hand in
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

  # emanix.emacs.neomacs.enable — a third Emacs base for the hosts this module
  # serves, and only those. See docs/decisions/neomacs.md.
  options.emanix.emacs.neomacs.enable = lib.mkOption {
    type = lib.types.bool;
    default = false;
    description = ''
      Build this host's Emacs on Neomacs (a Rust core with a wgpu display
      engine) instead of the pgtk 31.1 build. Not available on an EWM host:
      EWM presents its frames through pwayl, and Neomacs has no pwayl backend.
    '';
  };

  config = lib.mkMerge [
    # Outside the mkIf below on purpose. An EWM host that also opts into Neomacs
    # would otherwise have the option silently ignored and come up with a
    # compositor that cannot draw its own editor — a desktop that starts and
    # shows nothing.
    {
      assertions = [{
        assertion = !(config.emanix.ewm.enable && config.emanix.emacs.neomacs.enable);
        message = ''
          emanix.emacs.neomacs.enable is set on a host that also imports
          modules/ewm.nix. EWM presents its frames through pwayl's window
          system, and Neomacs has no pwayl backend: the compositor would load
          and its elisp would run, but nothing would composite the editor's own
          frame. Drop one of the two.
        '';
      }];
    }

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
    })
  ];
}
