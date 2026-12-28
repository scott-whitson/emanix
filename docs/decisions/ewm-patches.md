# The EWM patches

emanix applies no patches to EWM. Every change it needs is a commit on the
owner's fork branch `emanix-nested`, which `flake.nix` names as the input.
Some of those commits were patches in `patches/` until 2026-12-17; the
sections below keep each one's reason and exit condition, and each commit is
dropped from the branch when its condition is met.

## The input is the owner's fork

`flake.nix` takes EWM from `codeberg.org/scott-whitson/ewm`, branch
`emanix-nested`, not from upstream. That branch is upstream plus the nested
backend: EWM runs as a window inside another Wayland compositor when one
already serves the process, which is the only way a host without a DRM device
runs it, and the only safe way inside a running desktop. It takes Smithay from
`github.com/scott-whitson/smithay`, branch `ewm-any-thread`, which can start
the winit event loop off the main thread. Neither change is being offered
upstream.

The branch also carries the fixes that make the nested backend usable on
whistle, each measured there on 2026-12-16: it sends `Ready` (the Lisp side
waited 30 seconds and the daemon exited without it), follows a resized host
window, follows fullscreen with the host window and opens without client-side
decorations (WSLg mapped each decoration sub-surface as its own Windows
window), releases frame callbacks after each render (Emacs drew once a second
without it), and opens maximized. They lived here as patches 4 to 7 until
they moved into the branch.

On 2026-12-17 the last three patches moved into the branch as well, one commit
each on top of `1b60026`: `ed9f438` (the vendor keysym), `cc43204` (the
placeholder output) and `1dac648` (Neomacs as a managed window system). Each
commit is the patch applied with `patch`, unchanged, so the built source is the
one the patched derivations built.

On 2026-12-27 the branch gained `blur.focused` -- blur behind the focused
window view, for translucent frames the client never asks blur for -- a commit
that narrows that blur to the selected Emacs pane inside a Neomacs frame (one
Wayland surface, one entry per Emacs window), and `4639998`, which widens the
region again to the whole active area: the frame minus the other panes, so the
tab bar, the mode line and the echo area share the pane's frost. See section 2.

The same day the vendor keysym and placeholder output commits left the branch,
which was rebased without them. The commits above them took new hashes:
`aa1675f` is `blur.focused` (was `4942368`) and `f1ca505` is the pane scope
(was `6e54973`). See "Retired" below.

## 1. `590e5cb` — Neomacs as a managed window system

EWM binds frames to outputs only for the window systems it knows:
`ewm--managed-window-systems` is `(pgtk pwayl)`. A Neomacs frame reports `neo`
from `framep-on-display`, so `ewm--output-managed-p` matched nothing and no
frame was ever bound to an output.

`neo` joins the list, and `ewm--window-system` gains the one mapping it needs:
Neomacs names its window system `neo` but provides `neomacs`, so the `featurep`
test over the list alone finds neither. The distinction is not cosmetic.
`load_neomacs_gui_term_layer` provides `neomacs`, and a daemon reaches it only
when it opens a graphical connection, so `(ewm--window-system)` returns `neo`
after the connection and signals before it.

**Exit condition.** Upstream learns that a Neomacs build is a window system it
can host.

**Verified 2026-12-10 on rafik.** A Neomacs daemon started with no compositor
ran `ewm-start-module`, the compositor came up headless inside it, and
`(x-open-connection "wayland")` returned `OPEN-OK`. `(ewm--window-system)`
returned `neo` and `(featurep 'neomacs)` was `t`.

## 2. `aa1675f` — blur behind the focused window view

EWM's blur (niri's port, `blur = {off, passes, offset, noise, saturation}`)
only engages where a surface set a blur region through `ext-background-effect`,
and EWM has no window rules, so a client that never asks gets no blur. A
translucent Emacs frame -- one made see-through with `alpha-background` so a
wallpaper shows behind it -- therefore showed the wallpaper sharp.

`blur.focused` (`ewm-blur-focused` in Lisp) blurs the whole area of the
focused window view whether or not the client asked; unfocused views, layer
surfaces (panels, the lock screen) and popups keep the requested-only
behaviour. An earlier commit, `c8fd7ce`, blurred every view; the focused-only
scope is what the translucent pane wanted: the active window frosted, the
rest showing the wallpaper through.

**Exit condition.** Upstream grows a rule or a config option that does the
same.

`f1ca505` scopes it to the focused frame's selected pane: a Neomacs frame is
one Wayland surface, so blurring the frame's whole view frosted every Emacs
window in it alike. `focused_pane_region` reads the frame's
`selected_entry_id` and its entry rect, and the background effect is rendered
on that rectangle only.

`4639998` widens that region to the whole active area. Confining it to the
pane's text body left the frame's chrome -- the tab bar at the top, the mode
line and header line, the echo area -- unfrosted beside a frosted pane. Lisp
publishes each window's whole box (`:ox :oy :ow :oh`, from
`window-pixel-edges`), and `focused_blur_regions` subtracts the *other*
windows' boxes from the frame: the top bar, the active pane with its own
chrome, the bottom bar, in as many rectangles as the subtraction yields. Each
rectangle renders as its own namespaced framebuffer effect.

**Verified 2026-12-27.** `blur_focused_parses_and_reaches_the_config` and
`blur_focused_is_off_by_default` in `compositor/tests/background_effect_integration.rs`.

## Retired: the vendor keysym and placeholder output commits

Both were offered upstream (PRs 263 and 264 at codeberg.org/ezemtsov/ewm) and
withdrawn on 2026-12-26, because the maintainer's replies showed each fault
was on the Neomacs side. Both left the branch on 2026-12-27.

**The vendor keysym (`ed9f438`).** The ThinkPad's assistant key is keysym
`0x10081247`. Neomacs had no name for it and reported `key-268964423`, which
EWM received as an integer and read as a Unicode codepoint, so the key was
dropped. The commit read an integer above `0x10FFFF` as a keysym. GNU Emacs on
X11 names the key `XF86Assistant`, and EWM resolves that name. Neomacs names it
the same way since eval-exec/neomacs#1489, which is inside the pin from
`0118a592f3` on, so the number no longer reaches EWM.

**The placeholder output (`cc43204`).** The fallback frame-callback timer
builds a zero-sized `Output` once a second, and smithay logs each one as
`Creating new Output` at info level. The commit built it once. The log line
only appeared because the Neomacs wrapper sets `RUST_LOG=info` by default,
which overrides EWM's own `ewm=info,smithay=warn`. `modules/ewm.nix` now sets
`RUST_LOG=info,smithay=warn` for the session.

## Retired: `patches/ewm-headless-backend.patch` and `patches/ewm-socket-name.patch`

The headless backend let `ewm-start` run without a VT, DRM master or libinput,
selected with `EWM_BACKEND=headless`. It proved the Neomacs module handoff on a
workstation whose session already held a VT. The socket-name patch added
`EWM_SOCKET_NAME`, because the headless backend's VT-derived socket name collided
with the live session's.

**Retired 2026-12-11, when EWM moved to `e14a293`.** Upstream `969c25e
fix(compositor): name the socket wayland-N` takes the first free `wayland-N`, so
a second instance no longer collides and the socket-name patch has nothing left
to do. The headless patch no longer applied to that revision, and nothing in the
shipped configuration used it. It proved the handoff but never the picture: its
`render` never released a client's buffers. Neomacs's own weston-headless
acceptance test now covers the late connection, and it checks that frames are
presented, which this backend could not.

## Retired: `patches/ewm-intercept-type.patch`

`ewm-intercept-prefixes` declared `:type` as `character` while its own default
held `?\M-x` (134217848) and `?\s-f` (8388710) — both above `max-char`
(4194303), because a key event carrying a modifier bit is an integer, not a
character. Nothing validated the list until the personal layer called `setopt` to
add the dictation key, at which point the upstream default failed its own declared
type on every startup.

The patch widened the inline `:type` to accept `integer`.

**Retired 2026-10-14, on the exit condition its own entry named.** Upstream fixed
it in `e43ecc5 fix(input): accept modified key events in Customize` and
`c67705c fix(input): type key options by what the parser accepts`, introducing a
dedicated `ewm-key` widget:

```elisp
(define-widget 'ewm-key 'lazy
  "A single key, as an integer event or a key description."
  :tag "Key"
  :type '(choice character integer string)
  :match (lambda (_ key) (ewm--key-event key)))
```

That is a wider fix than the patch was — it validates the parser's own contract
rather than widening one option's type — so the patch was deleted rather than
rebased. The file is gone; `modules/ewm.nix` no longer names it.

This is why the patch set grew rather than stayed at two, and it is worth noting
what it cost to find out: the patch had been silently inapplicable since the
upstream fix landed, so `nix flake update ewm` could not be run at all without
first noticing the hunk failure. Any future ewm patch should be checked with
`patch -p2 --dry-run` from inside the compositor subtree
before the lock is moved.

## If a patch is ever needed again

Prefer a commit on `emanix-nested`. A patch applied in emanix has to be
applied to `ewm-core`'s source inside its own derivation, through
`overrideAttrs`, and never to a copy of the tree with `pkgs.applyPatches`:
that returns a derivation, importing `nix/default.nix` from it is
import-from-derivation, and `nix flake check --no-build` (the CI gate on every
pull request) then fails with `error: path '...-ewm-patched.drv' is not valid`.
Measured 2026-10-27. `ewm-core`'s source is rooted at `compositor/` and the
elisp package's at `lisp/`, so a patch made with `git diff` from the repository
root needs `patchFlags = [ "-p2" ]`.
