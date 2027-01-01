# The EWM fork branch

emanix applies no patches to EWM. Every change it needs is a commit on the
owner's fork, `codeberg.org/scott-whitson/ewm`, branch `emanix-nested`, which
`flake.nix` names as the input. Drop a commit from the branch when its exit
condition is met.

## The nested backend

EWM runs as a window inside another Wayland compositor when one already serves
the process. A host without a DRM device cannot run EWM another way. The
backend takes Smithay from `github.com/scott-whitson/smithay`, branch
`ewm-any-thread`, which can start the winit event loop off the main thread.
Neither change is offered upstream.

The branch also carries what the nested backend needs to be usable: it sends
`Ready`, follows a resized or fullscreen host window, opens maximized without
client-side decorations, and releases frame callbacks after each render.

## `590e5cb`: Neomacs as a managed window system

`ewm--managed-window-systems` is `(pgtk pwayl)`. A Neomacs frame reports `neo`,
so EWM bound no frame to an output. The commit adds `neo`, and maps it in
`ewm--window-system`: Neomacs names its window system `neo` but provides the
feature `neomacs`.

**Exit condition.** Upstream EWM hosts a Neomacs build.

## `aa1675f`, `f1ca505`, `4639998`: blur behind the focused window view

EWM blurs only where a surface asks through `ext-background-effect`. A
translucent Emacs frame never asks, so the wallpaper showed sharp behind it.
`blur.focused` (`ewm-blur-focused` in Lisp) blurs the focused view whether or
not the client asked. Unfocused views, layer surfaces and popups keep the
requested-only behaviour.

A Neomacs frame is one Wayland surface, so `f1ca505` limits the blur to the
selected pane, and `4639998` widens it to the active area: the frame minus the
other panes, so the tab bar, mode line and echo area share the pane's blur.

**Exit condition.** Upstream has a rule or an option that does the same.

## If a patch is needed again

Prefer a commit on `emanix-nested`. If emanix must apply a patch, apply it to
the source of `ewm-core` inside its own derivation, through `overrideAttrs`.
Do not patch a copy of the tree with `pkgs.applyPatches`: importing
`nix/default.nix` from that result is import-from-derivation, and
`nix flake check --no-build` then fails with
`error: path '...-ewm-patched.drv' is not valid`. The source of `ewm-core` is
rooted at `compositor/` and the elisp package at `lisp/`, so a patch made with
`git diff` from the repository root needs `patchFlags = [ "-p2" ]`. Run
`patch -p2 --dry-run` before you move the lock.
