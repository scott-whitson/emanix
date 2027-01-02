# emanix.ewm.sessionUnit starts the session from a user unit instead of the tty1
# login hook. Both on at once would start two sessions. See
# docs/decisions/ewm-session-unit.md.
{ lib, checkHost, assertAll }:
let
  hostWith = home: (checkHost {
    extraModules = [ ../modules/ewm.nix ];
    homeModules = [ home ];
  }).config;

  tty = hostWith { };
  unit = hostWith {
    emanix.ewm.sessionUnit = {
      enable = true;
      environment = {
        WAYLAND_DISPLAY = "/run/host/wayland-0";
        WITH_SPACE = "a b";
      };
    };
  };

  hooked = config: lib.hasInfix "ewm-session" config.home-manager.users.checkuser.programs.zsh.profileExtra;
  services = config: config.home-manager.users.checkuser.systemd.user.services;
  session = (services unit).ewm-session;
in
assertAll "ewm-session-unit" [
  { name = "tty-host-keeps-the-login-hook"; ok = hooked tty; }
  { name = "tty-host-has-no-unit"; ok = !((services tty) ? ewm-session); }
  { name = "unit-host-drops-the-login-hook"; ok = !(hooked unit); }
  { name = "unit-restarts-on-status-15"; ok = session.Service.RestartForceExitStatus == 15; }
  { name = "unit-survives-a-switch"; ok = session.Unit.X-RestartIfChanged == false; }
  {
    name = "unit-has-a-start-limit";
    ok = session.Unit.StartLimitBurst == 5 && session.Unit.StartLimitIntervalSec == 60;
  }
  {
    name = "unit-runs-the-session-script-from-a-login-shell";
    ok = lib.hasSuffix "/bin/zsh -lc /run/current-system/sw/bin/ewm-session" (toString session.Service.ExecStart);
  }
  { name = "unit-starts-with-the-user-manager"; ok = session.Install.WantedBy == [ "default.target" ]; }
  # Quoted whole, so systemd keeps a value with a space in one piece.
  {
    name = "unit-quotes-its-environment";
    ok = session.Service.Environment == [
      "\"WAYLAND_DISPLAY=/run/host/wayland-0\""
      "\"WITH_SPACE=a b\""
    ];
  }
]
