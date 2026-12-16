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

  # Built here rather than from programs.ewm.ewmPackage's default: that default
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
  # ONE PATCH to ewm-core: an upstream bug (the keysym). See
  # docs/decisions/ewm-patches.md for its mechanism and exit condition.
  #
  # Applied to ewm-core's own source inside its derivation, not to a copy of the
  # tree as a step before importing it: `pkgs.applyPatches` returns a
  # DERIVATION, so importing from it put evaluation through
  # import-from-derivation -- which `nix flake check --no-build`, the gate CI
  # runs on every pull request, cannot do.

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

  ewmPkgUnpatched = import "${ewm}/nix/default.nix" {
    pkgs = pkgsEwm;
    withScreencastSupport = config.programs.ewm.screencast.enable;
    emacsPackage = ewmEmacs;
  };

  ewmCore = lib.findFirst (p: (p.pname or "") == "ewm-core")
    (throw ''
      ewm: upstream's nix/default.nix no longer lists ewm-core in
      packageRequires, and modules/ewm.nix patches ewm-core's source. Point
      this at whatever replaced it: until then NO patch is applied, the
      media/dictation keys stay broken.
    '')
    ewmPkgUnpatched.packageRequires;

  ewmCorePatched = ewmCore.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [
      ../patches/ewm-vendor-keysym.patch
      ../patches/ewm-placeholder-output.patch
      ../patches/ewm-nested-ready.patch
      ../patches/ewm-nested-resize.patch
      ../patches/ewm-nested-fullscreen.patch
      ../patches/ewm-nested-frame-callbacks.patch
    ];
    # Every patch is written the way a maintainer generates one -- `git diff`
    # from the repository root, so a/compositor/src/module.rs. ewm-core's
    # source is rooted at compositor/ (nix/default.nix filters it out of the
    # tree), so one component MORE than the default -p1 has to come off.
    patchFlags = [ "-p2" ];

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

  # The elisp package has to reference the PATCHED ewm-core, because that is
  # how the compositor reaches a session: emacsWithPackages walks
  # packageRequires to assemble the load path, and ewm-core's own output is
  # where libewm_core.so is symlinked. Overriding only the Rust side would
  # build the patch and then load the old library.
  #
  # It also carries the window-system patch, which is elisp rather than
  # compositor: lisp/ewm-frame.el has to know that a Neomacs frame reports
  # `neo' and provides `neomacs', or ewm--window-system refuses the build and
  # ewm--output-managed-p matches no frame.
  ewmPkg = ewmPkgUnpatched.overrideAttrs (old: {
    packageRequires = map
      (p: if (p.pname or "") == "ewm-core" then ewmCorePatched else p)
      (old.packageRequires or [ ]);
    patches = (old.patches or [ ]) ++ [ ../patches/ewm-managed-window-systems.patch ];
    # Written the way a maintainer generates one, so a/lisp/ewm-frame.el. The
    # elisp source is rooted at lisp/, one component more than -p1 takes off.
    patchFlags = [ "-p2" ];
  });

  # One EWM session, from stale-daemon cleanup to teardown: the tty1 hook below
  # runs it, and so can a user unit on a host with no tty1 login. Run it from a
  # login shell either way: the EWM Emacs inherits the environment a login
  # gives, and nothing else supplies it (see the sessionVariables note below).
  ewmSession = pkgs.writeShellScriptBin "ewm-session" ''
    # One EWM per boot-session: a stale daemon holds DRM master and
    # starves every new launch. NB: the nix wrapper truncates comm to 15
    # characters (it reads '.emacs-31.1-wra'), so match the full command
    # line, never `pkill -x emacs'.
    pkill -u "$USER" -f "bin/emacs --fg-daemon" 2>/dev/null && sleep 1
    # XKB_DEFAULT_OPTIONS: wlroots reads this when it builds the keymap at
    # compositor start, so keyboard xkb opts (CapsLock->Control) apply
    # reliably — ewm-input-config's :xkb-options loads too late (after the
    # keymap is already built) to take effect.
    # Launch in the BACKGROUND so the poll below runs WHILE the daemon
    # comes up. `--fg-daemon' does NOT detach (measured on the EWM reference
    # 2026-10-24: the launcher stays in the foreground for the daemon's
    # whole life), so a foreground call only returns after Emacs has
    # already exited — every poll was a post-mortem that always read
    # "never started", even for a daemon that came up and died in 2s.
    # Keep the session's output. This runs from the login shell, so
    # without a redirect both streams go to the console and are gone by
    # the time anyone reads them — a desktop that fails to come up leaves
    # nothing behind to say why, and the journal has only the compositor's
    # own lines because those come from the module, not from stdout.
    #
    # NEOMACS_LOG_FILE is what carries the rest. A daemon on the TTY
    # frontend selects LogTarget::File, which writes NOTHING unless that
    # variable names a path — so the interesting half of a Neomacs session
    # is silent by default, including the render loop's own account of why
    # it exited. Separate file from the redirect, because the appender
    # opens its own handle and the two would interleave.
    # Under $HOME, not $XDG_RUNTIME_DIR: the whole point is to read these
    # after a session that failed, and the only way back from a failed
    # session is a reboot — which a tmpfs does not survive. Measured
    # 2026-12-10: two failed attempts left nothing to read.
    _ewm_log_dir="$HOME/.local/state/ewm"
    mkdir -p "$_ewm_log_dir"
    # Trim before launching, not after: nothing holds the file open yet,
    # so moving a trimmed copy into place is safe. Once the session is
    # up, the appender holds a handle for its whole life and a move would
    # race it. Measured 2026-12-13: 638 sessions had accumulated 98 MB.
    for _ewm_log in neomacs.log session.log; do
      [ -s "$_ewm_log_dir/$_ewm_log" ] || continue
      tail -n 20000 "$_ewm_log_dir/$_ewm_log" >"$_ewm_log_dir/$_ewm_log.trim" &&
        mv "$_ewm_log_dir/$_ewm_log.trim" "$_ewm_log_dir/$_ewm_log"
    done
    env LIBSEAT_BACKEND=logind XKB_DEFAULT_OPTIONS=ctrl:nocaps \
      NEOMACS_LOG_FILE="$_ewm_log_dir/neomacs.log" \
      /run/current-system/sw/bin/ewm-launch >"$_ewm_log_dir/session.log" 2>&1 &
    _ewm_launcher=$!
    # Wait for the daemon rather than sleeping a fixed time: a cold first
    # boot is the slowest the machine will ever be, and a fixed sleep
    # there reads a healthy-but-slow start as a flap, writes the marker,
    # and leaves the desktop shell-only until someone deletes it by hand.
    # Bounded so a real crash-loop times out instead of hanging the login.
    # Session env vars are imported unconditionally — a no-op `|| true' if
    # the daemon never appeared — so user services (xdg-desktop-portal,
    # etc.) inherit DISPLAY/WAYLAND_DISPLAY.
    _ewm_started=0
    for _ in $(seq 1 30); do
      pgrep -u "$USER" -f "bin/emacs --fg-daemon" >/dev/null 2>&1 && { _ewm_started=1; break; }
      sleep 1
    done
    systemctl --user import-environment WAYLAND_DISPLAY DISPLAY 2>/dev/null || true
    # ...and give those services something to be ordered against.
    # xdg-desktop-portal has Requisite=graphical-session.target, and a
    # Requisite that is not ALREADY active fails the job outright instead
    # of pulling it in — with the target never started, every portal
    # activation died with "Dependency failed for Portal service" and
    # Firefox's file chooser never opened. Importing the environment above
    # was necessary but not sufficient. See the ewm-session target below
    # for why that target cannot simply be started here.
    systemctl --user start ewm-session.target 2>/dev/null || true
    if [ "$_ewm_started" = 0 ]; then
      # Never appeared inside the 30s poll. Kill the launcher so `wait'
      # below does not hang the login, then record the failure.
      kill "$_ewm_launcher" 2>/dev/null
      echo "daemon never started (30s poll timed out)" > "''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/ewm-flap"
    else
      # Daemon is up — wait for it to exit, then judge by how long it
      # lived from when it APPEARED, not from launch (which would
      # over-count a slow start).
      _ewm_appear=$(date +%s)
      while pgrep -u "$USER" -f "bin/emacs --fg-daemon" >/dev/null 2>&1; do sleep 3; done
      if [ $(( $(date +%s) - _ewm_appear )) -lt 15 ]; then
        echo "daemon started then died within 15s" > "''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/ewm-flap"   # died fast — next login gets a shell
      fi
    fi
    wait "$_ewm_launcher" 2>/dev/null
    # Tear the session targets down again. ewm-shutdown.target
    # Conflicts with both and is StopWhenUnneeded, so starting it stops
    # them and then goes away by itself. Without this they stay active
    # across a logout and the next session inherits units that think a
    # compositor is running.
    systemctl --user start ewm-shutdown.target 2>/dev/null || true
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
  # derivations (one pwayl, one pgtk) and start the very daemon the tty1 launch
  # hook below pkills.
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

  programs.ewm = {
    enable = true;
    emacsPackage = theEmacs;

    # Set explicitly so nothing reaches the module's own default, which would
    # build ewm-core against the unscoped libdisplay-info. Today the default is
    # only ever an option default and laziness keeps it unbuilt, but that is a
    # property of service.nix's current internals, not a guarantee.
    ewmPackage = ewmPkg;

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
    # scope. The shipped systemd user unit runs outside any session and cannot
    # acquire DRM master without a display manager (verified on zord-old:
    # direct ewm-launch works, unit path gets EACCES / instant seat drop).
    # LIBSEAT_BACKEND=logind pinned so a stray seatd can never steal the pick.
    # EWM exit/crash ends the login; with autologin on, getty restarts it,
    # otherwise the login prompt returns.
    loginShellInit = ''
      if [ -z "$WAYLAND_DISPLAY" ] && [ "$(tty)" = "/dev/tty1" ]; then
        if [ -e "''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/ewm-flap" ]; then
          echo "EWM flapped ($(cat "''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/ewm-flap" 2>/dev/null)) — normal shell (rm \"''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/ewm-flap\" and log out to re-arm)"
        else
          # The session itself is one script, shared with any host that starts
          # EWM some other way than a tty1 login.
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
    # before the /etc/zprofile snippet that runs ewm-launch.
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
      # whistle's unit run upstream's script (a restarting ewm.service) instead
      # of this one.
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
      # XWayland — EWM is a wlroots compositor; X11 apps (Steam, etc.)
      # need this to run under Wayland.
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
