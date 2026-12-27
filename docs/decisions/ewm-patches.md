# The EWM patches

emanix applies no patches to EWM. Every change it needs is a commit on the
owner's fork branch `emanix-nested`, which `flake.nix` names as the input.
Three of those commits were patches in `patches/` until 2026-12-17; the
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

On 2026-12-27 the branch gained `4942368`, `blur.focused` -- blur behind the
focused window view, for translucent frames the client never asks blur for --
and `83968c7`, which narrows that blur to the selected Emacs pane inside a
Neomacs frame (one Wayland surface, one entry per Emacs window). See section 4.

## 1. `ed9f438` — a key name reported only by number

EWM cannot bind a key Emacs reports only by number: the media/vendor keysyms in
the XF86 `0x1008xxxx` block, which is how this ThinkPad's dictation key arrives.
The elisp side cannot work around it.

`ewm--event-key-spec` sends a non-symbol `:key` as an INTEGER. `KeyName`
deserializes an integer as `Code`, and `KeyName::keysym` reads that through
`xkb::utf32_to_keysym`. `0x10081247` is 268964423, far above Unicode's
`0x10FFFF`, so it answers NoSymbol and the key is dropped.

Above `0x10FFFF` the number is already the keysym, which is what it means on
the Emacs side: `event-basic-type` of a key Emacs has no name for is the
keysym itself. The commit reads it as one, and leaves anything inside Unicode a
codepoint.

**The earlier patch fixed the wrong function.** It parsed hex in
`resolve_keysym_from_name`, which handles the STRING form. A key reported by
number never reaches it — the integer path is `KeyName::Code` — so the patch
could not affect the symptom it named. It was also redundant where it sat:
libxkbcommon already accepts `"0x10081247"`. Measured 2026-12-13: with that
patch reverted, a test of the string form still passed. The redundant hex
parsing was never removed, so `ed9f438` and the upstream PR branch both still
carry it beside the `KeyName::Code` fix.

**Exit condition.** Upstream gains a value-above-Unicode case in
`KeyName::keysym`. PR open at
https://codeberg.org/ezemtsov/ewm/compare/master...scott-whitson:fix/vendor-keysym-above-unicode

## 2. `cc43204` — an Output built once a second

The fallback frame-callback timer fires every second and hands `send_frame` a
zero-sized placeholder output, because `send_frame` takes a reference it never
matches on there. The pass constructed that placeholder itself, so the
compositor allocated an `Output` per second for the life of the session. Each
one is logged by smithay as `Creating new Output` and dropped unused; measured
on a running session, one line per second indefinitely.

The commit keeps the first in a `OnceLock` and reuses it.

**Exit condition.** Upstream builds the placeholder once.

## 3. `1dac648` — Neomacs as a managed window system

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

## 4. `4942368` — blur behind the focused window view

EWM's blur (niri's port, `blur = {off, passes, offset, noise, saturation}`)
only engages where a surface set a blur region through `ext-background-effect`,
and EWM has no window rules, so a client that never asks gets no blur. A
translucent Emacs frame -- one made see-through with `alpha-background` so a
wallpaper shows behind it -- therefore showed the wallpaper sharp.

`blur.focused` (`ewm-blur-focused` in Lisp) blurs the whole area of the
focused window view whether or not the client asked; unfocused views, layer
surfaces (panels, the lock screen) and popups keep the requested-only
behaviour. An earlier commit, `a8d77e5`, blurred every view; the focused-only
scope is what the translucent pane wanted: the active window frosted, the
rest showing the wallpaper through.

**Exit condition.** Upstream grows a rule or a config option that does the
same.

`83968c7` scopes it to the focused frame's selected pane: a Neomacs frame is
one Wayland surface, so blurring the frame's whole view frosted every Emacs
window in it alike. `focused_pane_region` reads the frame's
`selected_entry_id` and its entry rect, and the background effect is rendered
on that rectangle only.

**Verified 2026-12-27.** `blur_focused_parses_and_reaches_the_config` and
`blur_focused_is_off_by_default` in `compositor/tests/background_effect_integration.rs`.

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
