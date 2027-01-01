# Neomacs as a third Emacs base

**Applies to** `emacs/neomacs.nix`, the `neomacs` input in `flake.nix`, and
`emanix.emacs.neomacs.enable` in `home/emacs-daemon.nix`.

## Decision

The distribution carries Neomacs, an Emacs with its C core in Rust and a wgpu
display engine, as a third value for `emanix.emacs.base`. The other two are
`emacs/pwayl.nix` on an EWM host and `pkgs.emacs31-pgtk` on the other hosts.
Neomacs is off by default. A host sets one option to use it.

The distribution carries it because `emanix.emacs.base` selects the variant. A
consumer reads that option and cannot add a value to it.

## The trade

Measured on a 2.3 MB org file, Neomacs 0.0.22 against GNU Emacs 31.1.50:

| | GNU | Neomacs | |
| --- | ---: | ---: | ---: |
| open (`find-file-noselect`) | 0.70 s | 0.20 s | 3.5× |
| `font-lock-ensure` | 0.205 s | 0.060 s | 3.4× |
| whole-buffer `replace-match` loop | 0.167 s | 0.371 s | 0.45× |
| full-config startup | 2.56 s | 2.50 s | - |

## How it composes

`emacsPackagesFor` followed by `emacsWithPackages` works on the Neomacs
derivation: nixpkgs only calls `overrideAttrs` on it, and Neomacs installs
`site-start.el` and `subdirs.el` where the wrapper expects them. Neomacs also
installs `emacs`, `emacs-<version>` and `emacsclient` links, so
`programs.emacs` and `services.emacs` need no special case.

## On an EWM host: a Wayland client

EWM presents GNU Emacs frames through pwayl, a window system compiled into
Emacs. Neomacs has no pwayl backend, so it reaches the compositor as a Wayland
client. The daemon starts with no display, `ewm-start-module` starts the
compositor inside it, and the first graphical frame opens the connection. The
compositor and the editor are one process.

`(ewm--window-system)` returns `neo` after the connection opens and signals
before it, because the daemon provides the feature `neomacs` only when it
opens a graphical connection.

## Why three inputs are not followed

`crane`, `rust-overlay`, `flake-parts` and `nix-wpe-webkit` keep their own
pins. Neomacs' Cachix artifacts are built against those pins, and following
ours forces a source rebuild. `nixpkgs` and `home-manager` follow.

## The input is upstream

`flake.nix` takes Neomacs from `github:eval-exec/neomacs`, locked at
`2575d9fc22`. Do not lock an older revision: that commit, #1728, fixes a leak
that stops the editor.

Before #1728, a terminal frame never released the tab-bar strings it replaced,
and Neomacs keeps those strings as GC roots. A GUI session with a terminal
client attached gained roots at every terminal redisplay, each collection took
longer, and a collection stops the editor. At `0118a592f3`, a session with a
terminal client went from 20 roots to 8829 in 10 seconds. `NEOVM_GC_TRACE=1`
prints the count at each collection, as `command_loop=`.

## Exit conditions

- **Neomacs closes the mutation-path gap** in the table.
- **nixpkgs gains `neomacs`.** The input and the overlay in
  `emacs/neomacs.nix` become one attribute.
