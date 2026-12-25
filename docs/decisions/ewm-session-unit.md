# The EWM session: one script, two ways to start it

**Applies to** `modules/ewm.nix`, `home/emacs-daemon.nix`, `home/zsh.nix`,
`emacs/lisp/emanix-ewm.el`. **Decided** 2026-12-24.

## Decision

`ewm-session` is the whole session, and it exits with the status of the
session's Emacs. Two things start it:

- the tty1 login hook, on a host where EWM drives the display itself;
- the user unit `ewm-session.service`, when the host sets
  `emanix.ewm.sessionUnit.enable`. The hook is then absent.

A restart is exit status 15, EWM's own convention (`ewm-restart` and
`ewm.service` upstream). `emanix/ewm-restart` exits with it. The unit carries
`RestartForceExitStatus=15`; the tty1 login ends on any status and getty's
autologin starts the next one.

## The restart marker

Status 15 alone does not survive Neomacs. Measured 2026-12-24 in a nested
session: `(kill-emacs 15)` exits 0, and exits 15 once `kill-emacs-hook` is
empty. EWM's `ewm--kill-emacs` hook closes the last window and the render
thread reports the close. Neomacs handles that report with
`handle-delete-frame`, which calls `save-buffers-kill-emacs`, and that nested
exit publishes status 0 over the 15. SIGTERM exits 0 the same way. Traced
2026-12-25 on Neomacs 49ffa22 without EWM.

So `emanix/ewm-restart` also writes `$XDG_RUNTIME_DIR/ewm-restart`, and the
session script exits 15 when it finds the marker. The script removes a stale
marker at launch. Upstream's `ewm-restart` writes no marker, so on Neomacs it
ends a unit session without a relaunch.

`emanix/ewm-restart` also retries `kill-emacs` without hooks when the first
call signals. On a DRM session `M-x restart-emacs` tore down the display, then
signalled `failed to refresh frame highlight: sending on a disconnected
channel` and returned to the command loop, which left a daemon with no
display. The retry is untested on DRM.

**Exit condition:** Neomacs exits with the status `kill-emacs` was given while
EWM's hook is installed. Then the marker goes, in the script and in the
command.

## Why the unit is an option and not the default

A user unit runs outside the logind session, so it cannot take DRM master:
measured on real hardware, the unit path gets `EACCES` and an instant seat
drop. A host whose EWM nests in another compositor needs no DRM device and
often has no tty1 login at all. That host names the outer compositor's socket
in `emanix.ewm.sessionUnit.environment.WAYLAND_DISPLAY`.

## What the option owns

The restart policy (`Restart=on-failure`, `SuccessExitStatus=15`,
`RestartForceExitStatus=15`, `RestartSec`), `X-RestartIfChanged=false`,
`OOMPolicy=continue`, `TimeoutStopSec`, the start limit, the login-shell `ExecStart` and the
`default.target` install. It also teaches `ec` to start a session that is down
and wait for EWM's socket, because a session that exits 0 stays down.

It does not own what belongs to the host: GPU driver variables go in
`environment`, and cgroup weights go on `systemd.user.services.ewm-session`
directly. The unit is a Home Manager unit so that those definitions merge with
it, and so that `X-RestartIfChanged` means something: Home Manager's
activation is what would otherwise restart a changed unit.

## Why the script waits on a PID

Until 2026-12-24 the script found its daemon with
`pgrep -f "bin/emacs --fg-daemon"`, polled it every 3 s, killed stale daemons
with `pkill -f` on the same pattern, and ended in `|| true`.

- The pattern matches any command line that holds it, so a second session
  started on purpose was killed by the next launch and kept the first one's
  wait loop alive.
- A relaunch waited up to 3 s for the poll to notice the exit.
- The status was lost, so `Restart=on-failure` on a unit never fired.

Every step from the script to Emacs is an `exec`, so `$!` is the daemon's PID.
The script now records it in `$XDG_RUNTIME_DIR/ewm-session.pid`, waits on it,
and exits with its status. The stale-daemon kill reads that file and checks
the process still carries a bare `--fg-daemon` argument.

A crash loop is bounded twice. The unit carries `StartLimitIntervalSec=60`
and `StartLimitBurst=5`, so a session that keeps dying ends as a failed unit;
the user manager's default (5 starts in 10 s) is never reached by a session
that lives two seconds. Restarts on request count against the same limit. `ec`
runs `reset-failed` before it starts the unit. The script copies a failed
session's output to `session.log.crash` unless that file is younger than 10
minutes, so the first failure of a burst outlives the relaunches behind it.

`RestartSteps=` was rejected for the unit: systemd resets its restart counter
only when the unit stops, so on a desktop that is restarted on request and
never stopped the delay would climb to its ceiling and stay there.

## Logs

`session.log` is truncated by the launch redirect. The script first copies the
last 20000 lines of the previous one to `session.log.1`, so a failed session's
output survives the next launch. One generation, so nothing grows.
