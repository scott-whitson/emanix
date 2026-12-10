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

## Why it is not available on an EWM host

EWM presents its frames through **pwayl**, a window system compiled into Emacs,
and Neomacs has no pwayl backend. The compositor loads and its elisp runs under
Neomacs — that is what the verification above shows — but nothing composites the
editor's own frame. A host that took this option while importing `modules/ewm.nix`
would start a compositor that cannot draw its editor.

That combination is an **assertion failure**, not a silent misbuild, because the
failure mode is a desktop that comes up and shows nothing.

## Why three inputs are not followed

`crane`, `rust-overlay`, `flake-parts` and `nix-wpe-webkit` keep their own pins.
Neomacs' Cachix artifacts are built against those pins, and `nix-wpe-webkit`
keeps its own nixpkgs deliberately — its artifacts are built against that
revision, and following ours would force an expensive source rebuild. `nixpkgs`
and `home-manager` DO follow, like every other input, so flake.lock gains no
second node for either.

## Exit conditions

- **EWM gains a Neomacs display backend.** The assertion in
  `home/emacs-daemon.nix` and the incompatibility note in `emacs/neomacs.nix`
  both drop, and the option becomes available on EWM hosts.
- **Neomacs closes the mutation-path gap** above. The table here is then a
  straightforward win rather than a trade.
- **nixpkgs gains `neomacs`.** The input, the overlay application in
  `emacs/neomacs.nix` and the non-followed pins all collapse to one attribute.
