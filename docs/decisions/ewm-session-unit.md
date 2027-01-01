# The EWM session: one script, two ways to start it

**Applies to** `modules/ewm.nix`, `home/emacs-daemon.nix`, `home/zsh.nix`,
`emacs/lisp/emanix-ewm.el`.

## Decision

`ewm-session` is the whole session, and it exits with the status of the
session's Emacs. Two things start it:

- the tty1 login hook, on a host where EWM drives the display;
- the user unit `ewm-session.service`, when the host sets
  `emanix.ewm.sessionUnit.enable`. The hook is then absent.

A restart is exit status 15, which is EWM's convention. `emanix/ewm-restart`
exits with it. The unit carries `RestartForceExitStatus=15`. The tty1 login
ends on any status, and getty's autologin starts the next one.

## The restart marker

Status 15 does not survive Neomacs. `(kill-emacs 15)` exits 0 while
`kill-emacs-hook` holds EWM's hook: the hook closes the last window, Neomacs
handles the close with `save-buffers-kill-emacs`, and that nested exit
publishes status 0. SIGTERM exits 0 the same way.

So `emanix/ewm-restart` also writes `$XDG_RUNTIME_DIR/ewm-restart`, and the
session script exits 15 when it finds the marker. The script removes a stale
marker at launch.

`emanix/ewm-restart` retries `kill-emacs` without hooks when the first call
signals. On a DRM session the first call can tear down the display and then
return to the command loop. The retry is not tested on DRM.

**Exit condition.** Neomacs exits with the status that `kill-emacs` was given
while EWM's hook is installed. Then remove the marker from the script and the
command.

## Why the unit is an option

A user unit runs outside the logind session, so it cannot take DRM master: on
hardware the unit gets `EACCES`. A host whose EWM nests in another compositor
needs no DRM device. That host names the outer compositor's socket in
`emanix.ewm.sessionUnit.environment.WAYLAND_DISPLAY`.

## What the option owns

The restart policy (`Restart=on-failure`, `SuccessExitStatus=15`,
`RestartForceExitStatus=15`, `RestartSec`), `X-RestartIfChanged=false`,
`OOMPolicy=continue`, `TimeoutStopSec`, the start limit, the login-shell
`ExecStart` and the `default.target` install. It also makes `ec` start a
session that is down and wait for EWM's socket.

The host owns the rest: GPU driver variables go in `environment`, and cgroup
weights go on `systemd.user.services.ewm-session`. The unit is a Home Manager
unit so that those definitions merge with it.

## The script waits on a PID

Every step from the script to Emacs is an `exec`, so `$!` is the daemon's PID.
The script records it in `$XDG_RUNTIME_DIR/ewm-session.pid`, waits on it, and
exits with its status. The stale-daemon kill reads that file. A command-line
pattern would also match a second session.

The unit carries `StartLimitIntervalSec=60` and `StartLimitBurst=5`, so a
crash loop ends as a failed unit. `ec` runs `reset-failed` before it starts
the unit. `RestartSteps=` is not used: systemd resets the restart counter only
when the unit stops, and a desktop that restarts on request never stops.

## Logs

The launch truncates `session.log`. The script first copies the last 20000
lines to `session.log.1`. It copies the output of a failed session to
`session.log.crash`, unless that file is younger than 10 minutes.
