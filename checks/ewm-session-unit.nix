# emanix.ewm.sessionUnit moves the session's start from the tty1 login hook to
# a user unit. The two must never both be on: the hook and the unit would each
# start a session. Asserted at evaluation time on two hosts that differ only in
# the switch, so `nix flake check --no-build` reports it. See
# docs/decisions/ewm-session-unit.md.
{ pkgs, mkHost, ... }:
let
  inherit (pkgs) lib;

  hostWith = home: (mkHost {
    hostName = "checkhost";
    role = "workstation";
    username = "checkuser";
    hardware = ./stub-hardware.nix;
    extraModules = [ (import ../modules/ewm.nix) ];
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

  hooked = config: lib.hasInfix "ewm-session" config.environment.loginShellInit;
  services = config: config.home-manager.users.checkuser.systemd.user.services;
  session = (services unit).ewm-session;

  results = [
    { name = "tty-host-keeps-the-login-hook"; ok = hooked tty; }
    { name = "tty-host-has-no-unit"; ok = !((services tty) ? ewm-session); }
    { name = "unit-host-drops-the-login-hook"; ok = !(hooked unit); }
    { name = "unit-restarts-on-status-15"; ok = session.Service.RestartForceExitStatus == 15; }
    { name = "unit-survives-a-switch"; ok = session.Unit.X-RestartIfChanged == false; }
    # Five starts a minute, then a failed unit: a crash loop has an end.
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
  ];

  failures = builtins.filter (r: !r.ok) results;
in
if failures == [ ] then
  pkgs.runCommand "emanix-ewm-session-unit" { } "echo ok > $out"
else
  throw ("emanix.ewm.sessionUnit is wired wrong: "
    + builtins.concatStringsSep ", " (map (r: r.name) failures))
