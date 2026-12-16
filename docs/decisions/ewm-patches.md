# The EWM patches

`modules/ewm.nix` applies one patch to `ewm-core`'s own source, inside the
derivation that builds it, and one to the elisp package beside it. The first is
an upstream bug. The second teaches EWM that Neomacs is a window system it can
manage. Each has its own exit condition, and each is dropped the moment that
condition is met.

## The input is the owner's fork

`flake.nix` takes EWM from `codeberg.org/scott-whitson/ewm`, branch
`nested-backend`, not from upstream. That branch is upstream plus the nested
backend: EWM runs as a window inside another Wayland compositor when one
already serves the process, which is the only way a host without a DRM device
runs it, and the only safe way inside a running desktop. It takes Smithay from
`github.com/scott-whitson/smithay`, branch `ewm-any-thread`, which can start
the winit event loop off the main thread. Neither change is being offered
upstream. The patches below still apply on top of the fork branch.

## 1. `patches/ewm-vendor-keysym.patch` — a key name reported only by number

EWM cannot bind a key Emacs reports only by number: the media/vendor keysyms in
the XF86 `0x1008xxxx` block, which is how this ThinkPad's dictation key arrives.
The elisp side cannot work around it.

`ewm--event-key-spec` sends a non-symbol `:key` as an INTEGER. `KeyName`
deserializes an integer as `Code`, and `KeyName::keysym` reads that through
`xkb::utf32_to_keysym`. `0x10081247` is 268964423, far above Unicode's
`0x10FFFF`, so it answers NoSymbol and the key is dropped.

Above `0x10FFFF` the number is already the keysym, which is what it means on
the Emacs side: `event-basic-type` of a key Emacs has no name for is the
keysym itself. The patch reads it as one, and leaves anything inside Unicode a
codepoint.

**The earlier patch fixed the wrong function.** It parsed hex in
`resolve_keysym_from_name`, which handles the STRING form. A key reported by
number never reaches it — the integer path is `KeyName::Code` — so the patch
could not affect the symptom it named. It was also redundant where it sat:
libxkbcommon already accepts `"0x10081247"`. Measured 2026-12-13: with that
patch reverted, a test of the string form still passed.

**Exit condition.** Upstream gains a value-above-Unicode case in
`KeyName::keysym`. PR open at
https://codeberg.org/ezemtsov/ewm/compare/master...scott-whitson:fix/vendor-keysym-above-unicode

## 2. `patches/ewm-placeholder-output.patch` — an Output built once a second

The fallback frame-callback timer fires every second and hands `send_frame` a
zero-sized placeholder output, because `send_frame` takes a reference it never
matches on there. The pass constructed that placeholder itself, so the
compositor allocated an `Output` per second for the life of the session. Each
one is logged by smithay as `Creating new Output` and dropped unused; measured
on a running session, one line per second indefinitely.

The patch keeps the first in a `OnceLock` and reuses it.

**Exit condition.** Upstream builds the placeholder once.

## 3. `patches/ewm-managed-window-systems.patch` — Neomacs as a managed window system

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

## 4. `patches/ewm-nested-ready.patch` — the nested backend never says it is ready

`ewm--start-compositor` waits up to 30 seconds for the compositor's `Ready`
event. Only `backend/drm.rs` sends it, so a nested EWM brings up its socket,
output and the first Emacs frame, and then the Lisp side times out with
"Compositor failed to become ready" and the daemon exits. This was measured on
whistle on 2026-12-16: every start inside WSLg died this way, and `ec` had no
server to reach. The patch sends `Ready` from `run_nested` right after the
`Environment` event, when the socket is already up, the same point the DRM
backend chooses.

**Exit condition:** the `nested-backend` branch of the fork sends `Ready`
itself. The patch belongs in that branch.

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
`patch -p2 --dry-run` from inside the compositor subtree (see the last section)
before the lock is moved.

## Why the patches are applied inside the derivation

`pkgs.applyPatches` returns a DERIVATION. The first version of the keysym patch
applied it to a copy of the whole tree and then imported upstream's
`nix/default.nix` from that copy — and reading a file out of a derivation is
import-from-derivation, so evaluating any host required a build.

That is not a cost CI can absorb. `nix flake check --no-build` is the gate that
runs on every pull request, precisely so the expensive Emacs builds stay in the
other job, and it cannot evaluate a flake whose evaluation builds something:

```console
error: path '...-ewm-patched.drv' is not valid
```

The message is about validating a reference, not about anything being wrong with
the patch: with building disallowed, that reference cannot be satisfied. A
three-line flake whose check is `import (derivation { ... } + "/v")` reproduces
it exactly, and passes the moment `--no-build` is dropped. Measured 2026-10-27,
where the static CI job had been red on `main` for that reason alone while the
building job (`nix flake check`, no flag) stayed green. It was first read here as
a garbage-collection artefact of one machine, because the same message appears
locally on a machine whose store lacks the derivation; the reproduction above is
what corrected that reading.

So the patches are applied to `ewm-core`'s source inside its own derivation,
which keeps evaluation pure and needs no build to understand the flake.
Upstream's `nix/default.nix` returns the ELISP package and reaches the compositor
only through `packageRequires`, so the patches are threaded through that list,
and the elisp package is re-pointed at the patched build. Overriding only the
Rust side would compile the patches and then load the old library:
`emacsWithPackages` assembles the load path by walking `packageRequires`, and
ewm-core's own output is where `libewm_core.so` is symlinked.

One consequence matters when editing any of them. Each is written the way a
maintainer generates one — `git diff` from the repository root, so
`a/compositor/src/module.rs` — while `ewm-core`'s source is rooted at
`compositor/`, because `nix/default.nix` filters it out of the tree. The
derivation therefore strips one component more than the default, through
`patchFlags = [ "-p2" ]`.

The elisp patch takes the same flag for the same reason: its source is rooted
at `lisp/`, so `a/lisp/ewm-frame.el` also loses one component more than `-p1`
would take. It is applied to the elisp package rather than to `ewm-core`,
because that is the derivation whose source contains the file. Check a
candidate patch the same way:

```console
cd <ewm>/compositor && patch -p2 --dry-run < patches/ewm-vendor-keysym.patch
```

All three were checked that way against the pinned revision on 2026-12-09.
The three `ewm-core` patches were checked again on 2026-12-16.
