# The GPU Emacs: EWM's pwayl/Skia fork

**Applies to** `emacs/pwayl.nix`, which `modules/ewm.nix` imports as the Emacs
base of an EWM host.

## Decision

An EWM host runs an Emacs built from EWM's fork: `codeberg.org/ezemtsov/emacs`,
branch `wayland-31`, reached through the `ewm` input and built by its
`nix/emacs.nix`. That file is a `callPackage` that takes an `emacs31` argument,
and `emacs/pwayl.nix` gives it the channel's `pkgs.emacs31`. The fork replaces
`src`, so `emacs31` supplies only the build recipe, the configure flags and the
dependencies.

`emacs/pwayl.nix` is the one place that expression exists. The NixOS tier (the
compositor) and the Home Manager tier (the package set) must build the same
derivation.

## Do not use upstream's `programs.ewm.withSkia`

The option defaults `emacsPackage` to `emacs31-pwayl.pkgs.withPackages`. The
`emacs` attribute of that package set is the base that the fork was derived
from, so the option installs an X11 Emacs. `modules/ewm.nix` passes the fork
as `emacsPackage` and never sets `withSkia`.

## `emanix.emacs.base`: the distribution selects the variant

`mkEmacs` in `emacs/packages.nix` takes a required `base`. A consumer that
builds a package from the Emacs package set reads `emanix.emacs.base` and never
names a variant. `modules/ewm.nix` sets it to the pwayl build on an EWM host,
and `home/emacs-daemon.nix` sets it to `pkgs.emacs31-pgtk` on the other hosts.
A host that sets neither fails to evaluate.

## Exit condition

Upstream fixes `withSkia` so that its default `emacsPackage` is the pwayl
build. Then remove the explicit `emacsPackage` argument.
