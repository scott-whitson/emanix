{ config, lib, pkgs, ewm, neomacs, ... }:

let
  # EWM builds on Smithay, whose libdisplay-info-sys 0.3.0 requires
  # libdisplay-info < 0.4.0. When the base channel's default libdisplay-info is
  # already 0.3.x this needs no override; when the channel has moved to 0.4.0,
  # the libdisplay-info_0_3 compatibility attribute pins the older soname.
  # Scoped to the compositor's own build, NOT a global overlay: mesa, wlroots
  # and gamescope all want the default, so an overlay would rebuild the
  # graphics stack against the older library.
  pkgsEwm = pkgs.extend (_final: prev: {
    libdisplay-info = prev.libdisplay-info_0_3 or prev.libdisplay-info;
    libdisplay-info_0_3 = prev.libdisplay-info_0_3 or prev.libdisplay-info;
  });

  # Built here rather than from programs.ewm.package's default: that default
  # is a `pkgs.callPackage` against the module's own pkgs, and default.nix takes
  # the library via `inherit (pkgs)`, so there is no per-package seam to
  # override — the scoped pkgs has to go in at the call.
  #
  # emacsPackage is passed explicitly as the GPU base — the same derivation
  # theEmacs is built from — which is what service.nix's default resolves to
  # anyway (`cfg.emacsPackage.emacs or ...`, and theEmacs.emacs IS that base).
  # It breaks the loop that would otherwise exist between theEmacs and the
  # option it feeds. It is also what compiles ewm.el (`default.nix`'s
  # `emacsPackage.pkgs.trivialBuild`), so it has to be the GPU build too:
  # byte-code from a pgtk Emacs would load, but the package set would drag a
  # second Emacs into the closure and the elisp would no longer be built by the
  # Emacs that loads it.
  #
  # No patches: every change emanix needs in EWM is a commit on the fork
  # branch the input names. See docs/decisions/ewm-patches.md.

  # The compositor's Emacs. emacs/pwayl.nix carries the whole argument for how
  # it is built: emacs31 from emacs-overlay, the passthru reconnect, and why
  # upstream's withSkia is not used.
  pwaylEmacs = import ../emacs/pwayl.nix { inherit pkgs ewm; };

  # The Emacs this host runs, and the one EWM's elisp is compiled against — one
  # value, because byte-code compiled against a different build is byte-code for
  # an interpreter that never loads it.
  #
  # pwayl by default: it is a window system compiled into Emacs, so an EWM
  # compositor presents frames through it. Neomacs when the host opts in with
  # emanix.emacs.neomacs.enable, which reaches the same compositor as a Wayland
  # client instead. Both are clients of the compositor; only the mechanism
  # differs, so nothing about importing this module requires pwayl specifically.
  neomacsBase = config.home-manager.users.${config.emanix.username}.emanix.emacs.neomacs.enable;

  ewmEmacs =
    if neomacsBase
    then import ../emacs/neomacs.nix { inherit pkgs neomacs; }
    else pwaylEmacs;

  ewmPkgBase = import "${ewm}/nix/default.nix" {
    pkgs = pkgsEwm;
    withScreencastSupport = config.programs.ewm.screencast.enable;
    emacsPackage = ewmEmacs;
  };

  ewmCore = lib.findFirst (p: (p.pname or "") == "ewm-core")
    (throw ''
      ewm: upstream's nix/default.nix no longer lists ewm-core in
      packageRequires, and modules/ewm.nix overrides ewm-core's postFixup.
      Point this at whatever replaced it: until then the session cannot load
      ewm-core.so.
    '')
    ewmPkgBase.packageRequires;

  ewmCoreFixed = ewmCore.overrideAttrs (old: {
    # upstream symlinks share/emacs/site-lisp/ewm-core.so to lib/libewm_core.so
    # with a RELATIVE target, and nixpkgs' fixupPhase rewrites it to stay
    # relative. emacsWithPackages then copies that link text into
    # emacs-packages-deps, where ../../../lib resolves inside the packages tree
    # and does not exist -- so `ewm-core' sits on load-path, `require' finds a
    # file it cannot open, and the session dies with
    # (file-missing "Cannot open load file" ... "ewm-core").
    #
    # A real file cannot be rewritten, so the module survives the copy. This
    # runs after fixupPhase, which is what makes the replacement stick.
    postFixup = (old.postFixup or "") + ''
      rm -f $out/share/emacs/site-lisp/ewm-core.so
      cp $out/lib/libewm_core.so $out/share/emacs/site-lisp/ewm-core.so
    '';
  });

  # The elisp package has to reference the fixed ewm-core, because that is how
  # the compositor reaches a session: emacsWithPackages walks packageRequires
  # to assemble the load path, and ewm-core's own output is where
  # libewm_core.so is linked. Overriding only the Rust side would build the fix
  # and then load the old library.
  ewmPkg = ewmPkgBase.overrideAttrs (old: {
    packageRequires = map
      (p: if (p.pname or "") == "ewm-core" then ewmCoreFixed else p)
      (old.packageRequires or [ ]);
  });

  # One EWM session, from stale-daemon cleanup to teardown. The tty1 hook below
  # runs it, and so does the user unit emanix.ewm.sessionUnit defines. Run it
  # from a login shell either way: the EWM Emacs inherits the environment a
  # login gives, and nothing else supplies it (see the sessionVariables note
  # below). It exits with the status of the session's Emacs, so a unit can tell
  # a crash, a clean exit and a restart request (15) apart.
  ewmSession = pkgs.writeShellScriptBin "ewm-session" ''
    _ewm_run="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    # Under $HOME, not $XDG_RUNTIME_DIR: the whole point is to read these
    # after a session that failed, and the only way back from a failed
    # session is a reboot, which a tmpfs does not survive. Measured
    # 2026-12-10: two failed attempts left nothing to read.
    _ewm_log_dir="$HOME/.local/state/ewm"
    mkdir -p "$_ewm_log_dir"
    # One EWM per boot-session: a stale daemon holds DRM master and starves
    # every new launch. The stale daemon is the one this script launched
    # last, found by the PID it recorded and confirmed by its --fg-daemon
    # argument. Never by a command-line pattern: `pkill -f' also matches a
    # second session started on purpose and any shell whose command text
    # holds the pattern.
    if _ewm_old=$(cat "$_ewm_run/ewm-session.pid" 2>/dev/null) &&
      tr '\0' '\n' <"/proc/$_ewm_old/cmdline" 2>/dev/null | grep -qx -- --fg-daemon; then
      kill "$_ewm_old" 2>/dev/null && sleep 1
    fi
    # Trim before launching, not after: nothing holds the file open yet,
    # so moving a trimmed copy into place is safe. Once the session is
    # up, the appender holds a handle for its whole life and a move would
    # race it. Measured 2026-12-13: 638 sessions had accumulated 98 MB.
    if [ -s "$_ewm_log_dir/neomacs.log" ]; then
      tail -n 20000 "$_ewm_log_dir/neomacs.log" >"$_ewm_log_dir/neomacs.log.trim" &&
        mv "$_ewm_log_dir/neomacs.log.trim" "$_ewm_log_dir/neomacs.log"
    fi
    # The redirect below truncates session.log, so the session that just
    # ended keeps its output in session.log.1: one generation, bounded.
    if [ -s "$_ewm_log_dir/session.log" ]; then
      tail -n 20000 "$_ewm_log_dir/session.log" >"$_ewm_log_dir/session.log.1"
    fi
    # XKB_DEFAULT_OPTIONS: the compositor reads this when it builds the keymap
    # at start, so keyboard xkb opts (CapsLock->Control) apply
    # reliably. ewm-input-config's :xkb-options loads too late (after the
    # keymap is already built) to take effect.
    #
    # Keep the session's output. This runs from the login shell, so
    # without a redirect both streams go to the console and are gone by
    # the time anyone reads them: a desktop that fails to come up leaves
    # nothing behind to say why, and the journal has only the compositor's
    # own lines because those come from the module, not from stdout.
    #
    # NEOMACS_LOG_FILE is what carries the rest. A daemon on the TTY
    # frontend selects LogTarget::File, which writes NOTHING unless that
    # variable names a path, so the interesting half of a Neomacs session
    # is silent by default, including the render loop's own account of why
    # it exited. Separate file from the redirect, because the appender
    # opens its own handle and the two would interleave.
    #
    # In the BACKGROUND, so the session targets below start while the daemon
    # comes up. Every link from here to Emacs is an exec (env, the launcher,
    # EWM's own script, the Emacs wrapper), so $! is the daemon's own PID
    # and `wait' returns the moment it exits, with its status.
    #
    # RUST_LOG: the Neomacs wrapper defaults it to plain `info', which
    # replaces EWM's own filter (ewm=info,smithay=warn) and lets smithay log
    # "Creating new Output" once a second from EWM's fallback frame timer.
    env LIBSEAT_BACKEND=logind XKB_DEFAULT_OPTIONS=ctrl:nocaps \
      RUST_LOG=info,smithay=warn \
      NEOMACS_LOG_FILE="$_ewm_log_dir/neomacs.log" \
      /run/current-system/sw/bin/ewm >"$_ewm_log_dir/session.log" 2>&1 &
    _ewm_pid=$!
    _ewm_launched=$(date +%s)
    rm -f "$_ewm_run/ewm-restart"
    echo "$_ewm_pid" >"$_ewm_run/ewm-session.pid"
    # Import the session variables so user services (xdg-desktop-portal,
    # etc.) inherit DISPLAY/WAYLAND_DISPLAY.
    systemctl --user import-environment WAYLAND_DISPLAY DISPLAY 2>/dev/null || true
    # ...and give those services something to be ordered against.
    # xdg-desktop-portal has Requisite=graphical-session.target, and a
    # Requisite that is not ALREADY active fails the job outright instead
    # of pulling it in. With the target never started, every portal
    # activation died with "Dependency failed for Portal service" and
    # Firefox's file chooser never opened. Importing the environment above
    # was necessary but not sufficient. See the ewm-session target below
    # for why that target cannot simply be started here.
    systemctl --user start ewm-session.target 2>/dev/null || true
    wait "$_ewm_pid"
    _ewm_status=$?
    rm -f "$_ewm_run/ewm-session.pid"
    # emanix/ewm-restart leaves this marker as well as exiting 15, because
    # Neomacs exits 0 when EWM's exit hook closes its last window. See
    # docs/decisions/ewm-session-unit.md.
    if [ -e "$_ewm_run/ewm-restart" ]; then
      rm -f "$_ewm_run/ewm-restart"
      _ewm_status=15
    fi
    # A unit relaunches a failed session, and each launch replaces
    # session.log.1. So the first failure of a burst is kept apart: a
    # session.log.crash younger than 10 minutes is not overwritten.
    if [ "$_ewm_status" != 0 ] && [ "$_ewm_status" != 15 ] &&
      [ -z "$(find "$_ewm_log_dir/session.log.crash" -mmin -10 2>/dev/null)" ]; then
      tail -n 20000 "$_ewm_log_dir/session.log" >"$_ewm_log_dir/session.log.crash"
    fi
    # A session that ends within 15s of its launch is a flap: the marker
    # makes the next tty1 login a plain shell instead of a relaunch loop.
    # Status 15 is a restart someone asked for, so it never counts.
    if [ "$_ewm_status" != 15 ] && [ $(( $(date +%s) - _ewm_launched )) -lt 15 ]; then
      echo "session ended within 15s of launch (status $_ewm_status)" >"$_ewm_run/ewm-flap"
    fi
    # Tear the session targets down again. ewm-shutdown.target
    # Conflicts with both and is StopWhenUnneeded, so starting it stops
    # them and then goes away by itself. Without this they stay active
    # across a logout and the next session inherits units that think a
    # compositor is running.
    systemctl --user start ewm-shutdown.target 2>/dev/null || true
    exit "$_ewm_status"
  '';

  emacsPkgs = import ../emacs/packages.nix { inherit pkgs; };
  # The EWM variant of the emanix Emacs: the shared build (emacs/packages.nix,
  # which owns the package set) on the GPU base, plus EWM's own package. The
  # non-EWM variant is emacs-daemon.nix, which calls the same builder on a pgtk
  # base with no extras — so "sole build" is not this file's claim to make; the
  # two differ by what is passed here and nothing else. Home Manager delivers
  # config only (emacs.nix). Exposed on the system PATH below so emacsclient is
  # available (EDITOR/VISUAL point at it via zsh.nix).
  theEmacs = emacsPkgs.mkEmacs {
    base = ewmEmacs;
    # Neomacs ships no emacs-module.h; see emacs/packages.nix.
    nativeModules = !neomacsBase;
    # A function of the package set, not a list: the consumer's extras take the
    # same shape. Read from the HM submodule because the option is declared
    # there (home/emacs.nix) — see the hmCfg note below for why the
    # consumer-facing options live on the HM tier. EWM's own package is not
    # from the Emacs package set, so the two are concatenated.
    extraPackages = epkgs: [ ewmPkg ] ++ hmCfg.emanix.emacs.extraPackages epkgs;
  };

  # The user's HOME MANAGER config, read from the NixOS tier.
  #
  # `emanix.theme' and `emanix.src.themesDir' are declared in
  # home/theme.nix, which is a Home Manager module (it resolves
  # `config.home.homeDirectory'). There is no `config.emanix.src' at NixOS
  # level -- emanix.nix declares exactly one NixOS-tier option, `username' --
  # so the values have to be reached through the HM submodule. This module
  # already addresses that submodule by name for `emanix.ewm.enable' below;
  # this reads from it rather than writing to it.
  #
  # Re-deriving themesDir here from lib/theme-tree.nix instead would evaluate
  # without any cross-tier reach and be WRONG on exactly the hosts that matter:
  # a consumer with its own theme tree overrides the option, and a second
  # derivation would silently disagree with the one the shell and the daemon
  # both export.
  hmCfg = config.home-manager.users.${config.emanix.username};

  # The environment every emanix surface exports. Defined once in
  # lib/emanix-env.nix, which carries the reasoning: three hand-copied lists had
  # already drifted apart.
  inherit (import ../lib/emanix-env.nix { inherit lib; }) mkEmanixEnv;
in
{
  imports = [ "${ewm}/nix/service.nix" ];

  # The EWM switch, stated ONCE. Importing this module means the system owns
  # the Emacs build, so the home layer must not also install the non-EWM pgtk
  # Emacs and start a user daemon — that would build two full Emacs
  # derivations (one pwayl, one pgtk) and start a second daemon beside the
  # session's own.
  #
  # Set here rather than by hand in a consumer's host config (where it
  # lived until 2026-08-18, next to its import of this file) so the
  # two cannot disagree: the import IS the switch. A hard definition, not
  # mkDefault — this is an invariant of importing ewm.nix, not an opinion.
  #
  # One statement rather than several dotted ones: the module system refuses a
  # second definition of the same dynamic key (`users.${config.emanix.username}')
  # from a single module.
  home-manager.users.${config.emanix.username} = {
    emanix.ewm.enable = true;

    # ...and the base a consumer's own Emacs packages are compiled against, so
    # it never names the variant itself (emanix.emacs.base, declared in
    # home/emacs.nix). Same hard-definition reasoning as the switch above: the
    # build named here IS the Emacs on this host, and byte-code compiled against
    # anything else is byte-code for an interpreter that never loads it — which
    # is what dotfiles' profile-installed ement/mu4e/kkp were doing.
    # emacs-daemon.nix sets the pgtk base on hosts that do not import this
    # module.
    #
    # Neomacs is a valid base here, and is the one a host opts into with
    # emanix.emacs.neomacs.enable. It reaches the compositor as a Wayland client
    # rather than through a pwayl backend, so nothing about importing this
    # module requires pwayl specifically — only that the base named here is the
    # same build the daemon runs, which is why the choice lives in one place.
    emanix.emacs.base = ewmEmacs;

    # The capture tools the PrintScreen command runs. They are installed with
    # the compositor that binds the key, so an EWM host has them whatever
    # `emanix.gui` is.
    home.packages = [ pkgs.grim pkgs.slurp pkgs.wl-clipboard ];
  };
  # Autologin is OPT-IN, and defaults OFF.
  #
  # It used to be unconditional here, justified by "LUKS already gates the
  # machine". That premise is a property of the HOST, not of EWM: it holds on a
  # laptop with an encrypted disk, and fails on an unencrypted server, where
  # autologin means physical access alone yields a logged-in session — and from
  # there the backup credentials and the age identities that decrypt every
  # secret in the fleet.
  #
  # Importing this module must not silently decide that for a host, so the
  # decision moves to the host. mkDefault, so opting in is one plain line:
  #   services.getty.autologinUser = "alice";
  #
  # EWM still works fine without it: the tty1 launch hook below is
  # loginShellInit gated on tty1, so it fires on ANY tty1 login, not only an
  # automatic one. Autologin only decides whether the machine reaches EWM
  # unattended at boot. Without it, EWM exiting returns you to a login prompt
  # instead of relaunching — which is the behaviour a server should have.
  services.getty.autologinUser = lib.mkDefault null;

  # The login snippet below starts the session through this launcher by path.
  # EWM renamed it once (ewm-launch became ewm) and the session then died at
  # every login with nothing in the logs. A missing launcher now fails the
  # system build.
  system.systemBuilderCommands = ''
    test -x "$out/sw/bin/ewm" || {
      echo "emanix: the EWM launcher $out/sw/bin/ewm is missing" >&2
      exit 1
    }
  '';

  programs.ewm = {
    enable = true;
    emacsPackage = theEmacs;

    # Set explicitly so nothing reaches the module's own default, which would
    # build ewm-core against the unscoped libdisplay-info. Today the default is
    # only ever an option default and laziness keeps it unbuilt, but that is a
    # property of service.nix's current internals, not a guarantee.
    package = ewmPkg;

    # Point EWM at our Emacs config in the emanix checkout.
    # ~/.config/emacs is populated by home-manager in both liveElisp modes
    # (symlinks to the checkout, or store copies) — never point at the repo
    # directly; it does not exist on every host.
    extraEmacsArgs =
      "--init-directory ${config.users.users.${config.emanix.username}.home}/.config/emacs";
  };

  # XDG portal backend: EWM's own packaged portals.conf sets
  # `default=gnome;gtk;`, but xdg-desktop-portal-gnome cannot activate
  # outside a GNOME session. FileChooser (Firefox uploads, GTK apps) then
  # hard-fails with "Backend call failed: Could not activate remote peer
  # 'org.freedesktop.impl.portal.desktop.gnome'" and the dialog never
  # appears. Pin the preferred backend to GTK for every desktop, including
  # "ewm" (the per-desktop file beats the common one beats the packaged
  # one).
  xdg.portal.config = {
    common = { default = [ "gtk" ]; };
    ewm = { default = [ "gtk" ]; };
  };

  # dconf service: portal-gtk (and other GTK apps) persist settings through
  # dconf/GSettings. Without it every portal dialog logs "failed to commit
  # changes to dconf: The name is not activatable" — harmless noise, but it
  # also means window size / recent-file state is never remembered.
  programs.dconf.enable = true;

  environment = {
    # Launch EWM directly from the tty1 login shell, INSIDE the logind session
    # scope. A user unit runs outside any session and cannot acquire DRM master
    # without a display manager (verified on real hardware: the direct launcher
    # works, the unit path gets EACCES / instant seat drop). A host whose EWM
    # nests in another compositor needs no DRM master and sets
    # emanix.ewm.sessionUnit.enable, which replaces this hook with a unit.
    # LIBSEAT_BACKEND=logind pinned so a stray seatd can never steal the pick.
    # EWM exit/crash ends the login whatever the session's status; with
    # autologin on, getty restarts it, otherwise the login prompt returns. That
    # is also how a restart request (status 15) relaunches here.
    loginShellInit = lib.mkIf (!hmCfg.emanix.ewm.sessionUnit.enable) ''
      if [ -z "$WAYLAND_DISPLAY" ] && [ "$(tty)" = "/dev/tty1" ]; then
        if [ -e "''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/ewm-flap" ]; then
          echo "EWM flapped ($(cat "''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/ewm-flap" 2>/dev/null)) — normal shell (rm \"''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/ewm-flap\" and log out to re-arm)"
        else
          # The session itself is one script, shared with the session unit.
          /run/current-system/sw/bin/ewm-session
          exit 0                   # end session; autologin (if on) relaunches
        fi
      fi
    '';

    # The EWM Emacs is started by the login shell, not by the user manager, so
    # neither programs.zsh.sessionVariables nor systemd.user.sessionVariables
    # reaches it — measured on the live session 2026-09-11: both getenv calls
    # for EMANIX_THEMES_DIR returned nil, every theme file read silently missed,
    # and the desktop had been running the wrong colours. NixOS's
    # environment.sessionVariables works because of WHERE NixOS puts it: into
    # environment.variables -> /etc/set-environment, which /etc/zshenv sources
    # before the /etc/zprofile snippet that runs the launcher.
    #
    # The list itself is in lib/emanix-env.nix, shared with the two Home Manager
    # surfaces — which this third copy had already drifted from: it was missing
    # EMANIX and EMANIX_ROLE.
    sessionVariables = (mkEmanixEnv {
      src = hmCfg.emanix.src;
      role = hmCfg.emanix.role;
      theme = hmCfg.emanix.theme;
    }) // {
      # X11 apps (Steam, etc.) use this to find XWayland, which EWM serves
      # through xwayland-satellite (see systemPackages below).
      DISPLAY = ":0";

      # EMANIX_BIN_DIR is exported above but deliberately NOT put on this
      # session's PATH: the launcher runs from environment.loginShellInit, and
      # the only PATH prepend is Home Manager's zsh initContent, which only
      # interactive shells read. Elisp reaches helper scripts through the
      # variable instead.
    };

    # EWM runtime deps + the single Emacs (gives emacsclient on the system PATH).
    # The capture tools and wl-clipboard are user packages, set above.
    systemPackages = with pkgs; [
      # hiPrio: programs.ewm's ewm-system ships its own bin/ewm-session, and
      # without it that one wins the buildEnv collision, so the tty1 hook and
      # the session unit run upstream's script (a restarting ewm.service)
      # instead of this one.
      (lib.hiPrio ewmSession)
      theEmacs
      brightnessctl
      # Screen lock (ext-session-lock). swayidle fires swaylock on logind's
      # before-sleep (lid close → suspend) and on loginctl lock-session; it is
      # started from Emacs (lisp/emanix-ewm.el) so it inherits WAYLAND_DISPLAY
      # and dies with the session. Config: the runtime theme switcher symlinks
      # $EMANIX_THEMES_DIR/<name>/swaylock.conf — generated per palette by
      # lib/theme-tree.nix — onto ~/.config/swaylock/config. No Home Manager
      # module renders that path any more: a runtime path with two owners gets
      # renamed to .hm-bak at every activation (the trap ghostty.nix documents).
      swaylock
      swayidle
      # XWayland — EWM is a Wayland compositor (Smithay); X11 apps (Steam,
      # etc.) need this to run under it.
      xwayland
      # ...and what actually starts it. EWM does not exec Xwayland itself:
      # compositor/src/xwayland/satellite.rs holds the X11 sockets and spawns
      # `xwayland-satellite' by name when an X11 client first connects (const
      # XWAYLAND_SATELLITE). It is a SEPARATE package from xwayland; without it
      # every session logged
      #   error spawning xwayland-satellite, disabling integration:
      #   No such file or directory (os error 2)
      # and no X11 app could start — Steam and Factorio being the ones this host
      # cares about.
      xwayland-satellite
    ];
  };

  # The session target the login path starts, and the only way to raise
  # graphical-session.target — that one sets RefuseManualStart=yes and answers
  # `Operation refused, unit ... may be requested by dependency only', so it can
  # be activated as a dependency but never by name. BindsTo= implies Requires=,
  # so starting this pulls it in; in the other direction it binds this target's
  # lifetime to graphical-session.target, so EWM's own ewm-shutdown.target
  # (Conflicts= against both) tears them down on the way out.
  #
  # This is what xdg-desktop-portal was missing: it declares
  # Requisite=graphical-session.target, and a Requisite that is not already
  # active fails the job instead of pulling it in.
  systemd.user.targets.ewm-session = {
    description = "EWM session";
    documentation = [ "man:systemd.special(7)" ];
    bindsTo = [ "graphical-session.target" ];
    wants = [ "graphical-session-pre.target" ];
    after = [ "graphical-session-pre.target" ];
  };

  # Required by EWM: Mesa/EGL for the compositor's graphics backend.
  hardware.graphics.enable = true;

  # Without a PAM service entry swaylock can lock but never UNLOCK.
  security.pam.services.swaylock = { };
}
