{ config, lib, pkgs, ewm, neomacs, ... }:

let
  hmCfg = config.home-manager.users.${config.emanix.username};
  neomacsBase = hmCfg.emanix.emacs.neomacs.enable;

  # The Emacs this host runs, and the one EWM's elisp is compiled against.
  ewmEmacs =
    if neomacsBase
    then import ../emacs/neomacs.nix { inherit pkgs neomacs; }
    else import ../emacs/pwayl.nix { inherit pkgs ewm; };

  ewmPkgBase = import "${ewm}/nix/default.nix" {
    inherit pkgs;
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

  # Upstream links site-lisp/ewm-core.so to ../../../lib with a relative
  # target. emacsWithPackages copies the link into a tree where that target
  # does not exist, so replace the link with the file.
  ewmCoreFixed = ewmCore.overrideAttrs (old: {
    postFixup = (old.postFixup or "") + ''
      rm -f $out/share/emacs/site-lisp/ewm-core.so
      cp $out/lib/libewm_core.so $out/share/emacs/site-lisp/ewm-core.so
    '';
  });

  ewmPkg = ewmPkgBase.overrideAttrs (old: {
    packageRequires = map
      (p: if (p.pname or "") == "ewm-core" then ewmCoreFixed else p)
      (old.packageRequires or [ ]);
  });

  # One EWM session. It exits with the status of the session's Emacs; status
  # 15 is a restart request. Run it from a login shell.
  ewmSession = pkgs.writeShellApplication {
    name = "ewm-session";
    # No errexit: the script reads the status of a `wait` that may be non-zero.
    bashOptions = [ ];
    text = ''
      _ewm_run="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
      # Under $HOME, so the logs of a failed session survive a reboot.
      _ewm_log_dir="$HOME/.local/state/ewm"
      mkdir -p "$_ewm_log_dir"
      # A stale daemon holds DRM master. Kill it by its recorded PID, never by
      # a command-line pattern, which also matches a second session.
      if _ewm_old=$(cat "$_ewm_run/ewm-session.pid" 2>/dev/null) &&
        tr '\0' '\n' <"/proc/$_ewm_old/cmdline" 2>/dev/null | grep -qx -- --fg-daemon; then
        kill "$_ewm_old" 2>/dev/null && sleep 1
      fi
      # Trim before launch: the running session holds neomacs.log open.
      if [ -s "$_ewm_log_dir/neomacs.log" ]; then
        tail -n 20000 "$_ewm_log_dir/neomacs.log" >"$_ewm_log_dir/neomacs.log.trim" &&
          mv "$_ewm_log_dir/neomacs.log.trim" "$_ewm_log_dir/neomacs.log"
      fi
      if [ -s "$_ewm_log_dir/session.log" ]; then
        tail -n 20000 "$_ewm_log_dir/session.log" >"$_ewm_log_dir/session.log.1"
      fi
      # XKB_DEFAULT_OPTIONS: the compositor builds its keymap at start, before
      # ewm-input-config loads. NEOMACS_LOG_FILE: a Neomacs daemon logs nothing
      # without it. RUST_LOG: the Neomacs wrapper's plain `info` makes smithay
      # log once a second.
      env LIBSEAT_BACKEND=logind XKB_DEFAULT_OPTIONS=ctrl:nocaps \
        RUST_LOG=info,smithay=warn \
        NEOMACS_LOG_FILE="$_ewm_log_dir/neomacs.log" \
        /run/current-system/sw/bin/ewm >"$_ewm_log_dir/session.log" 2>&1 &
      _ewm_pid=$!
      _ewm_launched=$(date +%s)
      rm -f "$_ewm_run/ewm-restart"
      echo "$_ewm_pid" >"$_ewm_run/ewm-session.pid"
      systemctl --user start ewm-session.target 2>/dev/null || true
      wait "$_ewm_pid"
      _ewm_status=$?
      rm -f "$_ewm_run/ewm-session.pid"
      # Neomacs exits 0 on a restart request, so emanix/ewm-restart also leaves
      # this marker.
      if [ -e "$_ewm_run/ewm-restart" ]; then
        rm -f "$_ewm_run/ewm-restart"
        _ewm_status=15
      fi
      # Keep the first failure of a burst: each relaunch replaces session.log.1.
      if [ "$_ewm_status" != 0 ] && [ "$_ewm_status" != 15 ] &&
        [ -z "$(find "$_ewm_log_dir/session.log.crash" -mmin -10 2>/dev/null)" ]; then
        tail -n 20000 "$_ewm_log_dir/session.log" >"$_ewm_log_dir/session.log.crash"
      fi
      # A session that ends within 15s is a flap. The marker makes the next tty1
      # login a plain shell and stops a relaunch loop.
      if [ "$_ewm_status" != 15 ] && [ $(( $(date +%s) - _ewm_launched )) -lt 15 ]; then
        echo "session ended within 15s of launch (status $_ewm_status)" >"$_ewm_run/ewm-flap"
      fi
      # Stops the session targets, so the next session does not inherit units
      # that think a compositor is running.
      systemctl --user start ewm-shutdown.target 2>/dev/null || true
      exit "$_ewm_status"
    '';
  };

  theEmacs = (import ../emacs/packages.nix { inherit pkgs; }).mkEmacs {
    base = ewmEmacs;
    # Neomacs ships no emacs-module.h.
    nativeModules = !neomacsBase;
    extraPackages = epkgs: [ ewmPkg ] ++ hmCfg.emanix.emacs.extraPackages epkgs;
  };
in
{
  imports = [ "${ewm}/nix/service.nix" ];

  # The tty1 hook below lives in ~/.zprofile. Without zsh as the login shell
  # the console would log in to a bare shell and EWM would never start.
  assertions = [{
    assertion = hmCfg.emanix.ewm.sessionUnit.enable
      || (hmCfg.programs.zsh.enable
      && config.users.users.${config.emanix.username}.shell == pkgs.zsh);
    message = "emanix: EWM starts from ${config.emanix.username}'s ~/.zprofile on tty1, so that "
      + "account needs zsh (programs.zsh.enable in Home Manager and users.users.<name>.shell), "
      + "or set emanix.ewm.sessionUnit.enable.";
  }];

  # Hard definitions: importing this module means the system owns the Emacs
  # build, so the home layer must not install a second one.
  home-manager.users.${config.emanix.username} = {
    emanix.ewm.enable = true;
    emanix.emacs.base = ewmEmacs;
    # The PrintScreen command's capture tools, also on a host with
    # emanix.gui = false.
    home.packages = [ pkgs.grim pkgs.slurp pkgs.wl-clipboard ];

    # From the tty1 login shell, inside the logind session: a user unit cannot
    # take DRM master. In ~/.zprofile, after the Home Manager session variables,
    # so the session's Emacs has them; only this user starts EWM on tty1. A
    # host whose EWM nests in another compositor sets
    # emanix.ewm.sessionUnit.enable, which replaces this hook with a unit.
    programs.zsh.profileExtra = lib.mkIf (!hmCfg.emanix.ewm.sessionUnit.enable) ''
      if [ -z "$WAYLAND_DISPLAY" ] && [ "$(tty)" = "/dev/tty1" ]; then
        _ewm_flap="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/ewm-flap"
        if [ -e "$_ewm_flap" ]; then
          echo "EWM flapped ($(cat "$_ewm_flap" 2>/dev/null)) — normal shell (rm \"$_ewm_flap\" and log out to re-arm)"
        else
          /run/current-system/sw/bin/ewm-session
          exit 0                   # end session; autologin (if on) relaunches
        fi
      fi
    '';
  };

  # The login hook starts the session through this launcher by path. Without
  # it the session fails at every login and logs nothing.
  system.systemBuilderCommands = ''
    test -x "$out/sw/bin/ewm" || {
      echo "emanix: the EWM launcher $out/sw/bin/ewm is missing" >&2
      exit 1
    }
  '';

  programs.ewm = {
    enable = true;
    emacsPackage = theEmacs;
    package = ewmPkg;
    extraEmacsArgs =
      "--init-directory ${config.users.users.${config.emanix.username}.home}/.config/emacs";
  };

  # EWM's packaged portals.conf prefers the gnome backend, which cannot start
  # outside a GNOME session, so the file chooser never opens.
  xdg.portal.config = {
    common = { default = [ "gtk" ]; };
    ewm = { default = [ "gtk" ]; };
  };

  # The gtk portal stores its settings through dconf.
  programs.dconf.enable = true;

  environment = {
    # X11 apps find XWayland here.
    sessionVariables.DISPLAY = ":0";

    systemPackages = with pkgs; [
      # hiPrio: programs.ewm ships its own bin/ewm-session, which would
      # otherwise win the collision.
      (lib.hiPrio ewmSession)
      theEmacs
      brightnessctl
      swaylock
      swayidle
      # EWM spawns `xwayland-satellite` by name when an X11 client connects.
      xwayland-satellite
    ];
  };

  # graphical-session.target refuses a manual start, so this target binds to
  # it. xdg-desktop-portal is Requisite on it and fails when it is not active.
  systemd.user.targets.ewm-session = {
    description = "EWM session";
    documentation = [ "man:systemd.special(7)" ];
    bindsTo = [ "graphical-session.target" ];
    wants = [ "graphical-session-pre.target" ];
    after = [ "graphical-session-pre.target" ];
  };

  hardware.graphics.enable = true;

  # Without a PAM service entry swaylock can lock but never unlock.
  security.pam.services.swaylock = { };
}
