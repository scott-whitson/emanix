# The EWM patches

`modules/ewm.nix` applies three patches to `ewm-core`'s own source, inside the
derivation that builds it, and one to the elisp package beside it. One is an
upstream bug; two carry the headless backend emanix develops its own EWM
integration against; the fourth teaches EWM that Neomacs is a window system it
can manage. Each has its own exit condition, and each is dropped the moment
that condition is met.

## 1. `patches/ewm-keysym-hex.patch` — a key name reported only by number

EWM cannot bind a key Emacs reports only by number: the media/vendor keysyms in
the XF86 `0x1008xxxx` block, which is how this ThinkPad's dictation key arrives.
The elisp side cannot work around it.

`ewm--event-key-spec` sends a non-symbol `:key` as an INTEGER, and the
compositor's `keysym_from_value` reads an integer as a UNICODE CODEPOINT
(`xkb::utf32_to_keysym`). `0x10081247` is 268964423, far above Unicode's
`0x10FFFF`, so it resolves to NoSymbol however it is spelled.

Sending it as the string `"0x10081247"` instead reaches
`resolve_keysym_from_name`, which tries the name as-is, hyphens-as-underscores,
an XF86 prefix and a lossy-name table — but never parses hex.

**Exit condition.** Upstream gains a hex parse in `resolve_keysym_from_name`.

## 2. `patches/ewm-headless-backend.patch` — `ewm-start` without a VT

`run_drm` cannot start without libseat, DRM master and a free VT, so the only way
to bring the compositor up was to take a VT over — which makes the module handoff
untestable on a machine whose session is already using one. That is every
workstation emanix runs.

`headless_host::run_headless` is `run_drm`'s startup path minus the hardware:
same event loop, Wayland socket, `WAYLAND_DISPLAY` injection,
`Event::Environment`, `Event::Ready` and run loop; no libseat session, DRM nodes
or libinput; `Backend::Headless` in place of `Backend::Drm`, plus one virtual
output so the Lisp side receives `output_detected` and creates a frame. Selected
with `EWM_BACKEND=headless`.

**What it bought, measured 2026-12-09 on rafik.** The compositor comes up as a
thread inside Neomacs with no VT, no DRM master and nothing on the screen. It
creates its socket, adds `HEADLESS-1` at 1920x1080, reports ready, and accepts
clients: `wayland-info` enumerated `xdg_wm_base`, `wl_seat` (seat0, pointer and
keyboard), `zwlr_layer_shell_v1`, `zxdg_output_manager_v1` and the rest. EWM's
Lisp API is live underneath it — `(ewm-get-active-outputs)` returns
`("HEADLESS-1")` — and Neomacs's own render thread then connected as a client
(`comm=neomacs`). Every phase-2 question that used to need a spare VT can now be
asked on the machine you are sitting at.

**Ceiling, and it is the reason patch 2 is not the last word.**
`HeadlessBackend::render` transitions the output straight to `Idle` and returns
`Submitted`; it never touches the client's buffers, and `post_render` for
headless is `// No post-render work for headless`. So a Vulkan client never has
its `wl_buffer`s released, its swapchain starves, and wgpu reports
`get_physical_device_surface_capabilities: ERROR_SURFACE_LOST_KHR` before
falling back to llvmpipe. This backend proves the handoff, not the picture.

**Exit condition.** Upstream gains a backend selection, or a headless backend
that presents.

## 3. `patches/ewm-socket-name.patch` — a socket name not derived from the VT

The socket name was always `format!("wayland-ewm{}", vt_suffix())`. A backend
that is not on a VT picks whatever `vt_suffix()` returns and collides with a live
session's socket — `Compositor error: Requested socket name is already in use` —
with no way to ask for a different one. `EWM_SOCKET_NAME` overrides it.

Patch 2 exposed this and cannot be used without it; the two are separable only in
that this one is a plain fix and would go upstream on its own.

**Exit condition.** Upstream accepts a socket-name override, or patch 2's backend
stops deriving a name from the VT.

## 4. `patches/ewm-managed-window-systems.patch` — Neomacs as a managed window system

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
cd <ewm>/compositor && patch -p2 --dry-run < patches/ewm-keysym-hex.patch
```

All three were checked that way against the pinned revision on 2026-12-09.
