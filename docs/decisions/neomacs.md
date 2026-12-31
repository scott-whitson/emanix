# Neomacs as a third Emacs base

**Decided** 2026-12-09. **Applies to** `emacs/neomacs.nix`, the `neomacs` input
in `flake.nix`, and `emanix.emacs.neomacs.enable` in `home/emacs-daemon.nix`.

## Decision

The distribution carries Neomacs — Emacs with its C core reimplemented in Rust
and a wgpu display engine — as a third value for `emanix.emacs.base`, beside
`emacs/pwayl.nix` (the EWM tier's GPU build) and `pkgs.emacs-unstable-pgtk`
(everything else). It is opt-in per host, off by default, and the whole change
is revertible by dropping one line from a host's config.

It is carried by the distribution rather than by each consumer because
`emanix.emacs.base` is the variant seam. A consumer that has to *name* a variant
cannot *add* one, and naming the wrong one is the
byte-code-compiled-by-one-Emacs-loaded-by-another bug that option exists to
prevent — the reason `emacs/pwayl.nix` and `home/emacs-daemon.nix` both exist.

## What was verified before writing this

Measured on rafik, 2026-12-09, against Neomacs 0.0.22 and EWM's elisp at the
revision emanix pins (`57394a20`). Nothing here is a projection.

**The compositor module loads.** EWM's real `libewm_core.so` — 18.4 MB, built
from the pinned revision — loads as a dynamic module in Neomacs and defines 69
`ewm-*` functions. `ewm-list-xdg-apps` returns 13 real desktop entries read
through GIO, so the module is doing work, not merely registering. `open_channel`
returns a pipe fd, which is the one ABI call `module.rs` names as load-bearing.

**EWM's elisp runs.** All eleven `ewm-*.el` files require cleanly under a GUI
Neomacs. A GUI Neomacs frame reports `window-system` = `neo`, honours
`undecorated`, `title`, `fullscreen` and `alpha` (set and read back),
`make-frame` produces a second frame, `x-focus-frame` works, and
`display-monitor-attributes-list` reports the real panel (`eDP-1`, 1920x1200,
scale 1.0) — which is what `ewm--populate-outputs` consumes. `window-id` is nil,
which is correct: it is read only on the GTK path, already guarded by
`ewm--gtk-backed-p`.

**A consumer's config survives.** `config.el` loads with `emanix/init-error` nil
and 755 features, with `meow`, `corfu`, `vertico`, `org-roam`, `magit`,
`consult` and `dirvish` all loaded.

**The speed is real but not uniform**, on a 2.3 MB org file:

| | GNU 31.1.50 | Neomacs 0.0.22 | |
| --- | ---: | ---: | ---: |
| open (`find-file-noselect`) | 0.70 s | 0.20 s | 3.5× |
| `font-lock-ensure` | 0.205 s | 0.060 s | 3.4× |
| whole-buffer `replace-match` loop | 0.167 s | 0.371 s | 0.45× |
| full-config startup | 2.56 s | 2.50 s | — |

Opening and fontifying improve by about 3.5×; the mutation path is about 2.2×
**slower**; startup is unchanged. The two wins are the ones a reader feels, and
the loss is the one to watch.

**The composition instantiates.** `emacsPackagesFor pkgs.neomacs` →
`emacsWithPackages` evaluates against the channel and produces
`neomacs-with-packages-<rev>`. It works because nixpkgs' `emacsPackagesFor` only
calls `overrideAttrs` on the derivation it is handed, and because Neomacs
installs `share/emacs/site-lisp/site-start.el` and `subdirs.el` at the exact
path the wrapper composes onto. Neomacs also installs `emacs`, `emacs-<version>`
and `emacsclient` symlinks, so `programs.emacs` and `services.emacs` need no
Neomacs-shaped branch.

## On an EWM host: Wayland, not pwayl

EWM presents its frames through **pwayl**, a window system compiled into Emacs,
and Neomacs has no pwayl backend. The route that does work is the one EWM's own
module was built for: Neomacs reaches the compositor as a **Wayland client**.

The daemon starts unhosted, `ewm-start-module` brings the compositor up inside
it, and the first graphical frame opens the connection. Nothing composites
Neomacs' frame through pwayl; the compositor and the editor are the same
process, and the editor's frame is a client of its own compositor.

Verified 2026-12-10 on rafik, against Neomacs built from
`patches/neomacs-late-gui-connection.patch` and EWM built from
`patches/ewm-headless-backend.patch` and `patches/ewm-socket-name.patch` (both
retired on 2026-12-11; see `ewm-patches.md`):

1. A Neomacs daemon starts with `WAYLAND_DISPLAY` naming a socket that does not
   exist yet.
2. `(ewm-start-module)` returns `EWM-STARTED`; the compositor comes up headless
   inside the daemon and `(ewm-running)` is `t`.
3. `(x-open-connection "wayland-ewm-headless")` returns `OPEN-OK`. The display
   string is the connection's `terminal_name()`, which for a Wayland connection
   is the socket name; `"wayland"` is refused with `Display wayland can't be
   opened`.
4. `(make-frame '((window-system . neo)))` — the call `ewm--make-output-frame`
   makes — succeeds, and `(ewm--output-managed-p frame)` is non-nil for every
   GUI frame EWM created.

The daemon stays up throughout, with the render loop, the input bridge and EWM's
own threads. `(ewm--window-system)` returns `neo` **after** the connection and
signals before it, because `load_neomacs_gui_term_layer` is what provides
`neomacs` and a daemon reaches it only when it opens a graphical connection.

The headless run above cannot show a picture, because EWM's headless backend
does not render. On hardware, more faults sat behind it:

- The late install re-ran startup-only session setup, which reset
  `command-line-args` while the `--eval` that starts EWM was still running.
  `command-line-1` then read `-init-directory` a second time, and the resulting
  "Unknown option" signal killed the daemon.
- The late connection never installed the redisplay that sends frames to the
  render thread, so the window stayed gray with a live pointer
  (`scene_commits=0`).
- EWM from `46963be` picks a frame's size at its first configure and sends no
  later one. Neomacs suppressed that creation size while a resize from Lisp was
  queued, so the first frame kept its requested 672x663 inside a 1920x1200
  window. That suppression is upstream Neomacs code. The creation-size fix
  merged upstream as PR #984 (2026-12-12), so the series no longer carries it;
  the weston kiosk test that exercises it stays.
- Neomacs made a frame-size request on a new frame wait up to 5 seconds for the
  renderer. EWM from `46963be` sends a frame's first configure only after Lisp
  places the frame, so the two waited on each other and the first frame
  appeared about 5 seconds late. The wait now gives an unmapped window 100 ms,
  which is GNU's `pgtk-wait-for-event-timeout` default, and then leaves the
  request queued. That wait is upstream Neomacs code.
- One earlier build reopened the connection about once a second. That has not
  recurred since the session reset was removed, and the daemon now logs
  "opening a late graphical connection" once per open, so a recurrence would be
  visible.

The series was then rebased onto upstream `babbdc3adc`, and later carried onto `a2c0f4e`. It carries weston-headless tests
for the late connection, for a size the compositor dictates, and for a
compositor that configures only after Lisp acts. Verified 2026-12-11 on rafik
with EWM `e14a293`: a cold boot reaches a full-size, working Neomacs frame on
each output. One late open is logged, and the window exists 0.6 seconds after
the connection opens.

Before that series, the combination is still refused by the assertion in
`home/emacs-daemon.nix`: without it a host would start a compositor that cannot
draw its editor. The failure mode is a desktop that comes up and shows nothing,
which is why it was an assertion rather than a warning.

## Why three inputs are not followed

`crane`, `rust-overlay`, `flake-parts` and `nix-wpe-webkit` keep their own pins.
Neomacs' Cachix artifacts are built against those pins, and `nix-wpe-webkit`
keeps its own nixpkgs deliberately — its artifacts are built against that
revision, and following ours would force an expensive source rebuild. `nixpkgs`
and `home-manager` DO follow, like every other input, so flake.lock gains no
second node for either.

## The input is the owner's fork, for one fix

`flake.nix` takes Neomacs from `github:scott-whitson/neomacs`, branch
`fix/tty-presentation-retire`: upstream `f568443dba` with one commit on top,
`a9db307e95`.

Neomacs keeps the Lisp strings of a tab bar as GC roots until the display that
shows them is replaced. Up to `f568443dba`, a terminal frame never released the
strings it replaced. A GUI session with a terminal client attached gained roots
at every terminal redisplay, and each collection took longer. A collection stops
the editor, so the keyboard stops with it. With the revision pinned before this
one, an isolated session with a terminal client went from 20 roots to 8829 in 10
seconds at 20 redisplays a second. The same session without the client stayed
under 40.

`NEOVM_GC_TRACE=1` prints the count at each collection, as `command_loop=`.

When upstream has the fix, set the input back to `github:eval-exec/neomacs` and
run `nix flake update neomacs`.

The input was a fork once before. Until 2026-12-23 it took the branch
`emanix-late-gui`: an upstream revision with the late-connection series
committed on top. That series merged upstream as #991 and #1205. The branch also
carried a fix that frees killed buffers in automatic collections; upstream fixed
the same fault in #1211.

## Exit conditions

- **Neomacs closes the mutation-path gap** above. The table here is then a
  straightforward win rather than a trade.
- **nixpkgs gains `neomacs`.** The input, the overlay application in
  `emacs/neomacs.nix` and the non-followed pins all collapse to one attribute.
